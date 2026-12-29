import Foundation
import Observation
import UserNotifications
import AppKit

@MainActor @Observable
final class Store {
    var projects: [Project] = []
    var looseEnds: [LooseEnd] = []
    var picks: [Pick] = []
    var accounts: [String] = []
    var githubError: String?
    var loading = false
    var lastRefresh: Date?

    private let defaults = UserDefaults.standard
    /// Your Settings choices, by project name.
    var overrides: [String: Override] {
        get {
            guard let d = defaults.data(forKey: "overrides"), let o = try? JSONDecoder().decode([String: Override].self, from: d) else { return [:] }
            return o
        }
        set { defaults.set(try? JSONEncoder().encode(newValue), forKey: "overrides"); apply() }
    }
    /// Categories the island shows. Empty means all of them.
    var isolated: Set<Category> {
        get { Set((defaults.stringArray(forKey: "isolated") ?? []).compactMap(Category.init)) }
        set { defaults.set(newValue.map(\.rawValue), forKey: "isolated"); apply() }
    }
    var roots: [URL] { rootPaths.map { URL(fileURLWithPath: NSString(string: $0).expandingTildeInPath) } }

    // MARK: Sources (where SWARM looks). Stored as "~/..." paths; changing one rescans.
    private var sourcesTick = 0
    /// Folders whose subfolders are git repos.
    var rootPaths: [String] {
        get { _ = sourcesTick; return defaults.stringArray(forKey: "roots") ?? ["~/Documents/GitHub"] }
        set { defaults.set(newValue, forKey: "roots"); sourcesChanged() }
    }
    /// Single project folders outside the roots.
    var extraFolders: [String] {
        get { _ = sourcesTick; return defaults.stringArray(forKey: "extraFolders") ?? [] }
        set { defaults.set(newValue, forKey: "extraFolders"); sourcesChanged() }
    }
    /// A folder whose subfolders are media projects (no git needed).
    var mediaRoot: String? {
        get { _ = sourcesTick; return defaults.string(forKey: "mediaRoot") }
        set { defaults.set(newValue, forKey: "mediaRoot"); sourcesChanged() }
    }
    /// A GitHub token for people who don't use the GitHub CLI. Kept in the Keychain.
    var githubToken: String? {
        get { _ = sourcesTick; return Keychain.get("githubToken") }
        set { Keychain.set(newValue, for: "githubToken"); sourcesChanged() }
    }
    var claudeFound: Bool { FileManager.default.fileExists(atPath: LocalScanner.home.appending(path: ".claude/projects").path) }

    private func sourcesChanged() {
        sourcesTick += 1
        Task { await refresh() }
    }
    var coldAfterDays: Int {
        get { defaults.object(forKey: "coldAfterDays") as? Int ?? 7 }
        set { defaults.set(newValue, forKey: "coldAfterDays") }
    }

    private var raw: [Project] = []
    private(set) var live: Set<String> = []

    /// Cheap pulse (every few seconds): which projects have a Claude session writing right now.
    /// Returns one-line events for the island to announce.
    private var lastSeen: [String: Date] = [:]

    /// Which projects have a Claude session working in them. A project goes live on the first write and stays
    /// live until its sessions have been quiet for 5 minutes, so a pause between messages doesn't flicker it.
    func liveTick() {
        let now = Date()
        let cwds = LocalScanner.liveCwds(within: 60)
        for p in raw {
            guard let path = p.localPath?.path else { continue }
            if cwds.contains(where: { $0 == path || $0.hasPrefix(path + "/") }) { lastSeen[p.name] = now }
        }
        let nowLive = Set(lastSeen.filter { now.timeIntervalSince($0.value) < 300 }.keys)
        guard nowLive != live else { return }
        for n in nowLive.subtracting(live) {
            if let i = raw.firstIndex(where: { $0.name == n }) { raw[i].activity.append(now) }
        }
        live = nowLive
        apply()
    }

    /// The island's list: live first, then main, side, background; most recent first inside each.
    var islandList: [Project] {
        func rank(_ t: Tier) -> Int { t == .core ? 0 : t == .side ? 1 : 2 }
        return squad.sorted { a, b in
            if a.isLive != b.isLive { return a.isLive }
            if rank(a.tier) != rank(b.tier) { return rank(a.tier) < rank(b.tier) }
            return (a.lastActive ?? .distantPast) > (b.lastActive ?? .distantPast)
        }
    }

    /// The board: everything touched in the last 21 days, plus pinned projects, minus hidden ones.
    var board: [Project] { projects.filter { ($0.heat < .ash || $0.pinned || $0.tier == .core) && !$0.muted } }
    /// What the island shows: the isolated categories only, and background projects only while they're doing something.
    var squad: [Project] {
        let iso = isolated
        let ends = Set(looseEnds.map(\.project))
        return board.filter { p in
            (iso.isEmpty || iso.contains(p.category)) && (p.tier != .background || p.isLive || ends.contains(p.name))
        }
    }
    var goingCold: [Project] { board.filter { $0.tier == .core && $0.idleDays >= coldAfterDays } }
    /// Days in a row (ending today or yesterday) with any activity anywhere.
    var streak: Int {
        let cal = Calendar.current
        let days = Set(projects.flatMap(\.workDays).map { cal.startOfDay(for: $0) })
        var d = cal.startOfDay(for: .now)
        if !days.contains(d) { d = cal.date(byAdding: .day, value: -1, to: d)! }
        var n = 0
        while days.contains(d) { n += 1; d = cal.date(byAdding: .day, value: -1, to: d)! }
        return n
    }
    var menuBarCount: Int { goingCold.count + looseEnds.filter { $0.kind == .reviewRequested }.count }

    func refresh() async {
        guard !loading else { return }
        loading = true
        defer { loading = false }
        let roots = self.roots
        // Optional extra project folders outside the roots, and a folder whose subfolders are media projects
        // (dated by their newest file, no git needed). Both are set in UserDefaults; empty by default.
        let extras = (defaults.stringArray(forKey: "extraFolders") ?? []).map { URL(fileURLWithPath: NSString(string: $0).expandingTildeInPath) }
        let mediaRoot = defaults.string(forKey: "mediaRoot").map { URL(fileURLWithPath: NSString(string: $0).expandingTildeInPath) }
        async let local = Task.detached(priority: .userInitiated) { () -> ([LocalRepo], [Project]) in
            let repos = await withTaskGroup(of: LocalRepo?.self) { g in
                for dir in LocalScanner.candidates(roots: roots) { g.addTask { LocalScanner.scan(dir) } }
                for extra in extras {
                    g.addTask { LocalScanner.scan(extra) }
                }
                var out: [LocalRepo] = []
                for await r in g { if let r { out.append(r) } }
                return out
            }
            var reels = mediaRoot.map { LocalScanner.reels(root: $0) } ?? []
            // Credit each project with the days you actually worked in it, wherever the session started.
            let index = LocalScanner.sessionDays()
            var repos2 = repos
            for i in repos2.indices { if let path = repos2[i].project.localPath {
                let d = LocalScanner.days(in: path, from: index)
                repos2[i].project.workDays += d; repos2[i].project.activity += d
            } }
            for i in reels.indices { if let path = reels[i].localPath {
                let d = LocalScanner.days(in: path, from: index)
                reels[i].workDays += d; reels[i].activity += d
            } }
            return (repos2, reels)
        }.value
        async let gh = GitHub.fetchAll()
        let ((repos, reels), snap) = await (local, gh)
        merge(repos: repos, reels: reels, github: snap)
        lastRefresh = .now
        notifyGoingCold()
    }

    private func merge(repos: [LocalRepo], reels: [Project], github: GitHub.Snapshot) {
        var byName: [String: Project] = [:]
        var bySlug: [String: String] = [:]
        var ends: [LooseEnd] = []
        for r in repos {
            byName[r.project.name] = r.project
            if let s = r.project.githubRepo?.lowercased() { bySlug[s] = r.project.name }
            // Only flag unsafe work in projects that are still alive; year-old dirt in dead repos is noise.
            if r.project.idleDays <= 45 { ends += r.looseEnds }
        }
        for p in reels { byName[p.name] = p }
        for repo in github.repos {
            let activity = repo.commits + (repo.pushed.map { [$0] } ?? [])
            if let local = bySlug[repo.slug.lowercased()] {
                byName[local]?.activity += activity
                byName[local]?.githubURL = repo.url
            } else if byName[repo.name] == nil {
                var p = Project(name: repo.name)
                p.githubRepo = repo.slug
                p.githubURL = repo.url
                p.activity = activity
                byName[repo.name] = p
            }
        }
        // GitHub loose ends use the repo's short name; map them onto local project names when they differ.
        for e in github.looseEnds {
            ends.append(e)
        }
        raw = Array(byName.values)
        looseEnds = ends.sorted { ($0.since ?? .distantFuture) < ($1.since ?? .distantFuture) }
        accounts = github.accounts
        githubError = github.error
        apply()
    }

    /// Re-applies registry notes, mutes and ranking without rescanning.
    func apply() {
        let reg = Registry.load()
        let overrides = self.overrides
        // One-time move of the old "muted" list into Hidden.
        if let old = defaults.stringArray(forKey: "muted"), !old.isEmpty {
            var o = overrides
            for n in old { o[n, default: Override()].tier = .hidden }
            defaults.removeObject(forKey: "muted")
            defaults.set(try? JSONEncoder().encode(o), forKey: "overrides")
            return apply()
        }
        projects = raw.map { p in
            var p = p
            if let e = reg[p.name] {
                p.status = e.status
                p.next = e.next
                p.pinned = e.pinned ?? false
                p.icon = e.icon
                if let w = e.worked, let d = ISO8601DateFormatter.lenient(w) { p.activity.append(d); p.workDays.append(d) }
            }
            p.isLive = live.contains(p.name)
            let o = overrides[p.name]
            p.tier = o?.tier ?? (p.pinned ? .core : Suggest.tier(p))
            p.tierSuggested = o?.tier == nil
            p.category = o?.category ?? Suggest.category(p)
            p.categorySuggested = o?.category == nil
            return p
        }
        .sorted { a, b in
            if a.pinned != b.pinned { return a.pinned }
            if (a.tier == .core) != (b.tier == .core) { return a.tier == .core }
            if a.idleDays != b.idleDays { return a.idleDays < b.idleDays }
            return a.activity.count > b.activity.count
        }
        let iso = isolated
        picks = Self.dailyPicks(projects.filter {
            ($0.tier == .core || $0.tier == .side) && (iso.isEmpty || iso.contains($0.category))
        }, ends: looseEnds)
    }

    /// 1–3 projects worth moving today: real loose ends first, then the ones you care about that are cooling.
    static func dailyPicks(_ projects: [Project], ends: [LooseEnd]) -> [Pick] {
        var picks: [Pick] = []
        func add(_ p: Project, _ why: String) {
            if picks.count < 3, !picks.contains(where: { $0.project.name == p.name }) { picks.append(Pick(project: p, reason: why)) }
        }
        let byName = Dictionary(projects.map { ($0.name, $0) }, uniquingKeysWith: { a, _ in a })
        // 1. Someone is waiting on you.
        for e in ends where e.kind == .reviewRequested {
            if let p = byName[e.project] { add(p, "Someone's waiting on your review: \(e.title)") }
        }
        // 2. Work that isn't safe yet.
        for e in ends where e.kind == .unpushed || e.kind == .uncommitted {
            if let p = byName[e.project], (2...30).contains(p.idleDays) { add(p, "\(e.title) sitting for \(p.idleDays) days") }
        }
        // 3. Projects you were into recently that are now cooling.
        let cared = projects.filter { !$0.isReel && $0.activity.count >= 3 && (4...21).contains($0.idleDays) }
            .sorted { a, b in
                if (a.tier == .core) != (b.tier == .core) { return a.tier == .core }
                return a.activity.count > b.activity.count
            }
        for p in cared { add(p, "You worked on this \(p.activity.count) times recently — \(p.idleText) since the last") }
        // 4. Your own open PRs that have aged.
        for e in ends where e.kind == .openPR {
            if let p = byName[e.project], let s = e.since, Date().timeIntervalSince(s) > 3 * 86_400 {
                add(p, "Open PR waiting \(Int(Date().timeIntervalSince(s) / 86_400)) days: \(e.title)")
            }
        }
        return picks
    }

    // MARK: Alerts

    func requestNotifications() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    private func notifyGoingCold() {
        var told = Set(defaults.stringArray(forKey: "toldCold") ?? [])
        let cold = goingCold.filter { $0.activity.count >= 2 }
        let names = Set(cold.map(\.name))
        told.formIntersection(projects.filter { $0.idleDays >= coldAfterDays }.map(\.name)) // re-arm once revived
        for p in cold where !told.contains(p.name) {
            let c = UNMutableNotificationContent()
            c.title = "\(p.displayName) is going cold"
            c.body = p.next.map { "Next step: \($0)" } ?? "Last touched \(p.idleText). Revive it, or hide it in SWARM settings."
            UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "cold-\(p.name)", content: c, trigger: nil))
            told.insert(p.name)
        }
        _ = names
        defaults.set(Array(told), forKey: "toldCold")
    }

    // MARK: Actions

    /// "Open in Rex" needs the optional `proj` helper (see README); without it, Open shows the folder.
    static var projPath: String? {
        ["~/.local/bin/proj"].map { NSString(string: $0).expandingTildeInPath }.first(where: FileManager.default.isExecutableFile)
    }

    func open(_ p: Project) {
        if let proj = Self.projPath, p.localPath != nil {
            Task.detached {
                let out = sh(proj, [p.name], timeout: 30)
                let failed = out.contains("Traceback") || out.contains("failed")
                await MainActor.run {
                    Self.bringRexForward(failure: failed ? out : nil, project: p.displayName)
                    // Rex only switches sessions on request with Remote Control on; say so instead of failing silently.
                    if !failed && out.contains("didn't switch") {
                        let c = UNMutableNotificationContent()
                        c.title = "\(p.displayName) is open in Rex's session list"
                        c.body = "To jump straight to it, turn on Rex → Settings → General → Remote Control."
                        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "rex-switch", content: c, trigger: nil))
                    }
                }
            }
        } else if let path = p.localPath {
            NSWorkspace.shared.open(path)
        } else if let url = p.githubURL {
            NSWorkspace.shared.open(url)
        }
    }

    /// proj opens (or reuses) the project's Rex session; this brings Rex to the front so you land in it.
    static func bringRexForward(failure: String?, project: String) {
        if let failure {
            let c = UNMutableNotificationContent()
            c.title = "Couldn't open \(project) in Rex"
            c.body = String(failure.split(separator: "\n").last ?? "")
            UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "rex-fail", content: c, trigger: nil))
            return
        }
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.superlogical.rex")
            ?? URL(string: "file:///Applications/Rex.app") {
            let cfg = NSWorkspace.OpenConfiguration()
            cfg.activates = true
            NSWorkspace.shared.openApplication(at: url, configuration: cfg)
        }
    }

    func toggleMute(_ p: Project) { setTier(p.muted ? nil : .hidden, for: p.name) }

    /// nil puts it back to the suggestion.
    func setTier(_ t: Tier?, for name: String) {
        var o = overrides
        o[name, default: Override()].tier = t
        if o[name] == Override() { o[name] = nil }
        overrides = o
    }

    func setCategory(_ c: Category?, for name: String) {
        var o = overrides
        o[name, default: Override()].category = c
        if o[name] == Override() { o[name] = nil }
        overrides = o
    }

    func resetAll() { overrides = [:]; isolated = [] }

    /// Switch semantics for Settings: an empty set means every category is shown.
    func setShown(_ c: Category, _ on: Bool) {
        var s = isolated.isEmpty ? Set(Category.allCases) : isolated
        if on { s.insert(c) } else { s.remove(c) }
        isolated = s.count == Category.allCases.count ? [] : s
    }

    func shows(_ c: Category) -> Bool { isolated.isEmpty || isolated.contains(c) }

    func toggleIsolate(_ c: Category) {
        var s = isolated
        if s.contains(c) { s.remove(c) } else { s.insert(c) }
        isolated = s.count == Category.allCases.count ? [] : s
    }
}

extension ISO8601DateFormatter {
    /// Parses "2026-12-27T16:54" (no seconds or zone) as well as full ISO dates.
    static func lenient(_ s: String) -> Date? {
        if let d = ISO8601DateFormatter().date(from: s) { return d }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        for fmt in ["yyyy-MM-dd'T'HH:mm", "yyyy-MM-dd'T'HH:mm:ss", "yyyy-MM-dd"] {
            f.dateFormat = fmt
            if let d = f.date(from: s) { return d }
        }
        return nil
    }
}
