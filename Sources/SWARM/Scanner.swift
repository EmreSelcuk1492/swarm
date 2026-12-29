import Foundation

/// Runs a command and returns stdout (empty on failure). Never throws: a broken repo shouldn't break the board.
@discardableResult
func sh(_ exe: String, _ args: [String], cwd: URL? = nil, env: [String: String] = [:], timeout: TimeInterval = 8) -> String {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: exe)
    p.arguments = args
    if let cwd { p.currentDirectoryURL = cwd }
    var e = ProcessInfo.processInfo.environment
    // Apps launched from Finder get a bare PATH; add the tools a login shell would have (rex lives inside its app).
    let rexDir = NSString(string: "~/Library/Application Support/com.superlogical.rex/RexServer/Versions/Current/Rex Server.app/Contents/MacOS").expandingTildeInPath
    e["PATH"] = "\(rexDir):" + NSString(string: "~/.local/bin").expandingTildeInPath + ":/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:" + (e["PATH"] ?? "")
    e["GIT_TERMINAL_PROMPT"] = "0"
    for (k, v) in env { e[k] = v }
    p.environment = e
    let out = Pipe()
    p.standardOutput = out
    p.standardError = out
    do { try p.run() } catch { return "" }
    let deadline = Date().addingTimeInterval(timeout)
    let data = out.fileHandleForReading.readDataToEndOfFile()
    while p.isRunning && Date() < deadline { usleep(10_000) }
    if p.isRunning { p.terminate() }
    return String(decoding: data, as: UTF8.self)
}

let gitPath = FileManager.default.fileExists(atPath: "/opt/homebrew/bin/git") ? "/opt/homebrew/bin/git" : "/usr/bin/git"
let ghPath = ["/opt/homebrew/bin/gh", "/usr/local/bin/gh"].first { FileManager.default.fileExists(atPath: $0) }

struct LocalRepo {
    var project: Project
    var looseEnds: [LooseEnd]
}

enum LocalScanner {
    static let home = FileManager.default.homeDirectoryForCurrentUser
    static var claudeProjects: URL { home.appending(path: ".claude/projects") }

    static func encode(_ url: URL) -> String {
        String(url.path.map { $0.isLetter || $0.isNumber ? $0 : "-" })
    }

    static func claudeActivity(for dir: URL) -> [Date] {
        let d = claudeProjects.appending(path: encode(dir))
        guard let files = try? FileManager.default.contentsOfDirectory(at: d, includingPropertiesForKeys: [.contentModificationDateKey]) else { return [] }
        return files.filter { $0.pathExtension == "jsonl" }.compactMap {
            try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
        }
    }

    /// Working folders of Claude sessions that wrote in the last `seconds`. Most sessions start in ~ and cd into
    /// a project, so this reads each recent transcript's last recorded cwd instead of trusting its folder name.
    static func liveCwds(within seconds: Int = 60) -> [String] {
        let mins = max(1, seconds / 60)
        let script = """
        find "$HOME/.claude/projects" -name '*.jsonl' -mmin -\(mins) 2>/dev/null | while IFS= read -r f; do
          tail -c 65536 "$f" | grep -o '"cwd":"[^"]*"' | tail -1 | cut -d'"' -f4
        done | sort -u
        """
        return sh("/bin/sh", ["-c", script], timeout: 10).split(separator: "\n").map(String.init)
    }

    /// Which folders you actually worked in, by day, from every Claude session in the last 35 days.
    /// Sessions often start in ~ and cd into a project, so the session's own folder isn't enough:
    /// each transcript line records its working directory.
    static func sessionDays() -> [String: Set<String>] {
        let script = #"""
        cd "$HOME/.claude/projects" && find . -name '*.jsonl' -mtime -35 -print0 | xargs -0 perl -ne 'next unless /"cwd":"([^"]+)"/; my $c=$1; next unless /"timestamp":"(\d{4}-\d\d-\d\d)T/; print "$1\t$c\n"' | sort -u
        """#
        var out: [String: Set<String>] = [:]
        for line in sh("/bin/sh", ["-c", script], timeout: 60).split(separator: "\n") {
            let parts = line.split(separator: "\t", maxSplits: 1)
            if parts.count == 2 { out[String(parts[1]), default: []].insert(String(parts[0])) }
        }
        return out
    }

    /// Days (UTC, as noon dates) with a session working inside `dir`.
    static func days(in dir: URL, from index: [String: Set<String>]) -> [Date] {
        let root = dir.path
        var days = Set<String>()
        for (cwd, d) in index where cwd == root || cwd.hasPrefix(root + "/") { days.formUnion(d) }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyyy-MM-dd'T'HH"
        return days.compactMap { f.date(from: $0 + "T20") }
    }

    static func candidates(roots: [URL]) -> [URL] {
        var out: [URL] = []
        let fm = FileManager.default
        for root in roots {
            guard let kids = try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles]) else { continue }
            out += kids.filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }
        }
        return out
    }

    static func scan(_ dir: URL) -> LocalRepo? {
        let isGit = FileManager.default.fileExists(atPath: dir.appending(path: ".git").path)
        let claude = claudeActivity(for: dir)
        guard isGit || !claude.isEmpty else { return nil }
        var p = Project(name: dir.lastPathComponent, localPath: dir)
        p.activity = claude
        p.workDays = claude
        var ends: [LooseEnd] = []
        guard isGit else { return LocalRepo(project: p, looseEnds: ends) }

        let fmt = ISO8601DateFormatter()
        let log = sh(gitPath, ["log", "--since=45.days", "--format=%cI\t%s"], cwd: dir)
        var rows = log.split(separator: "\n").compactMap { line -> (Date, String)? in
            let parts = line.split(separator: "\t", maxSplits: 1)
            guard parts.count == 2, let d = fmt.date(from: String(parts[0])) else { return nil }
            return (d, String(parts[1]))
        }
        if rows.isEmpty {
            let last = sh(gitPath, ["log", "-1", "--format=%cI\t%s"], cwd: dir).trimmingCharacters(in: .whitespacesAndNewlines)
            let parts = last.split(separator: "\t", maxSplits: 1)
            if parts.count == 2, let d = fmt.date(from: String(parts[0])) { rows = [(d, String(parts[1]))] }
        }
        p.activity += rows.map(\.0)
        let automated = ["auto:", "ingest:", "chore(bot)", "Merge pull request"]
        p.workDays += rows.filter { r in !automated.contains { r.1.hasPrefix($0) } }.map(\.0)
        p.lastCommitMessage = rows.first?.1 ?? ""

        if let remote = sh(gitPath, ["remote", "get-url", "origin"], cwd: dir).trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty,
           let slug = githubSlug(remote) {
            p.githubRepo = slug
            p.githubURL = URL(string: "https://github.com/\(slug)")
        } else if !rows.isEmpty {
            ends.append(LooseEnd(id: "\(p.name)-noremote", kind: .noRemote, project: p.name,
                                 title: "Not backed up anywhere", detail: "No GitHub remote — work only lives on this Mac",
                                 url: nil, since: nil))
        }

        let dirty = sh(gitPath, ["status", "--porcelain"], cwd: dir).split(separator: "\n").count
        if dirty > 0 {
            let changed = (try? FileManager.default.attributesOfItem(atPath: dir.appending(path: ".git/index").path)[.modificationDate]) as? Date
            ends.append(LooseEnd(id: "\(p.name)-dirty", kind: .uncommitted, project: p.name,
                                 title: "\(dirty) uncommitted change\(dirty == 1 ? "" : "s")",
                                 detail: "Commit or stash before it gets lost", url: nil, since: changed))
        }
        let ahead = Int(sh(gitPath, ["rev-list", "--count", "@{u}..HEAD"], cwd: dir).trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0
        if ahead > 0 {
            let branch = sh(gitPath, ["branch", "--show-current"], cwd: dir).trimmingCharacters(in: .whitespacesAndNewlines)
            ends.append(LooseEnd(id: "\(p.name)-ahead", kind: .unpushed, project: p.name,
                                 title: "\(ahead) unpushed commit\(ahead == 1 ? "" : "s") on \(branch)",
                                 detail: "Push so it's safe on GitHub", url: p.githubURL, since: rows.first?.0))
        }
        return LocalRepo(project: p, looseEnds: ends)
    }

    /// Media projects (e.g. video edits): each subfolder of `root`, dated by its newest file.
    static func reels(root: URL) -> [Project] {
        let fm = FileManager.default
        return candidates(roots: [root]).filter { !$0.lastPathComponent.hasPrefix("_") }.compactMap { dir in
            var newest: Date?
            for sub in [dir, dir.appending(path: "work"), dir.appending(path: "out")] {
                for f in (try? fm.contentsOfDirectory(at: sub, includingPropertiesForKeys: [.contentModificationDateKey])) ?? [] {
                    if let d = try? f.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate,
                       d > (newest ?? .distantPast) { newest = d }
                }
            }
            guard let newest else { return nil }
            var p = Project(name: "reels/\(dir.lastPathComponent)", localPath: dir)
            p.activity = [newest]
            p.isReel = true
            return p
        }
    }

    static func githubSlug(_ remote: String) -> String? {
        let r = remote.replacingOccurrences(of: ".git", with: "")
        for prefix in ["git@github.com:", "https://github.com/", "ssh://git@github.com/"] where r.hasPrefix(prefix) {
            return String(r.dropFirst(prefix.count))
        }
        if let range = r.range(of: "github.com/") { return String(r[range.upperBound...]) }
        return nil
    }
}

/// Notes written by Claude via `proj note` (~/.claude/os/registry.json).
enum Registry {
    struct Entry: Decodable { var status: String?; var next: String?; var pinned: Bool?; var icon: String?; var worked: String? }
    struct File: Decodable { var projects: [String: Entry] }

    static var url: URL { LocalScanner.home.appending(path: ".claude/os/registry.json") }

    static func load() -> [String: Entry] {
        guard let data = try? Data(contentsOf: url), let f = try? JSONDecoder().decode(File.self, from: data) else { return [:] }
        return f.projects
    }
}

extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
