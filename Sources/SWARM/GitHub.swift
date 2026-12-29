import Foundation
import Security

/// GitHub data: repos you push to, your open PRs, reviews waiting on you, issues assigned to you.
/// Tokens come from the GitHub CLI (every account `gh` is logged into) or a token saved in Settings (Keychain).
enum GitHub {
    struct Repo { var slug: String; var name: String; var url: URL; var pushed: Date?; var commits: [Date] }
    struct Snapshot { var repos: [Repo] = []; var looseEnds: [LooseEnd] = []; var accounts: [String] = []; var error: String? }

    static func tokens() -> [String] {
        var out: [String] = []
        if let t = Keychain.get("githubToken"), !t.isEmpty { out.append(t) }
        guard let gh = ghPath else { return out }
        let status = sh(gh, ["auth", "status"]) + sh(gh, ["auth", "status", "--hostname", "github.com"])
        let accounts = Set(status.matches(of: /account (\S+)/).map { String($0.1) })
        for a in accounts.sorted() {
            let t = sh(gh, ["auth", "token", "-u", a]).trimmingCharacters(in: .whitespacesAndNewlines)
            if !t.isEmpty, !out.contains(t) { out.append(t) }
        }
        if out.isEmpty {
            let t = sh(gh, ["auth", "token"]).trimmingCharacters(in: .whitespacesAndNewlines)
            if !t.isEmpty { out.append(t) }
        }
        return out
    }

    static func fetchAll() async -> Snapshot {
        var snap = Snapshot()
        var seenRepos = Set<String>(), seenEnds = Set<String>()
        for token in tokens() {
            do {
                let s = try await fetch(token: token)
                snap.accounts += s.accounts
                for r in s.repos where seenRepos.insert(r.slug).inserted { snap.repos.append(r) }
                for e in s.looseEnds where seenEnds.insert(e.id).inserted { snap.looseEnds.append(e) }
            } catch {
                snap.error = error.localizedDescription
            }
        }
        if snap.accounts.isEmpty && snap.error == nil {
            snap.error = "Not connected to GitHub. Run `gh auth login`, or add a token in Settings → Connections."
        }
        return snap
    }

    static func fetch(token: String) async throws -> Snapshot {
        let since = ISO8601DateFormatter().string(from: Date().addingTimeInterval(-21 * 86_400))
        let login = try await query(token, "{ viewer { login } }")["viewer"]?["login"]?.string ?? ""
        let q = """
        query {
          viewer {
            repositories(first: 100, ownerAffiliations: [OWNER, COLLABORATOR, ORGANIZATION_MEMBER],
                         orderBy: {field: PUSHED_AT, direction: DESC}, isArchived: false) {
              nodes { nameWithOwner name url pushedAt
                defaultBranchRef { target { ... on Commit { history(first: 40, since: "\(since)") { nodes { committedDate } } } } } }
            }
          }
          prs: search(query: "is:pr is:open author:\(login) archived:false", type: ISSUE, first: 50) { nodes { ...pr } }
          reviews: search(query: "is:pr is:open review-requested:\(login) archived:false", type: ISSUE, first: 30) { nodes { ...pr } }
          issues: search(query: "is:issue is:open assignee:\(login) archived:false", type: ISSUE, first: 50) {
            nodes { ... on Issue { title url number createdAt repository { nameWithOwner name } } }
          }
        }
        fragment pr on PullRequest { title url number createdAt isDraft repository { nameWithOwner name } }
        """
        let data = try await query(token, q)
        let iso = ISO8601DateFormatter()
        var snap = Snapshot(accounts: [login])
        for n in data["viewer"]?["repositories"]?["nodes"]?.array ?? [] {
            guard let slug = n["nameWithOwner"]?.string, let url = URL(string: n["url"]?.string ?? "") else { continue }
            let commits = (n["defaultBranchRef"]?["target"]?["history"]?["nodes"]?.array ?? [])
                .compactMap { $0["committedDate"]?.string.flatMap(iso.date(from:)) }
            snap.repos.append(Repo(slug: slug, name: n["name"]?.string ?? slug, url: url,
                                   pushed: n["pushedAt"]?.string.flatMap(iso.date(from:)), commits: commits))
        }
        func ends(_ key: String, _ kind: LooseEndKind, _ verb: String) {
            for n in data[key]?["nodes"]?.array ?? [] {
                guard let url = n["url"]?.string, let title = n["title"]?.string else { continue }
                let repo = n["repository"]?["name"]?.string ?? ""
                let num = n["number"]?.int ?? 0
                let draft = n["isDraft"]?.bool == true ? " · draft" : ""
                snap.looseEnds.append(LooseEnd(id: url, kind: kind, project: repo, title: title,
                                               detail: "\(verb) #\(num)\(draft)", url: URL(string: url),
                                               since: n["createdAt"]?.string.flatMap(iso.date(from:))))
            }
        }
        ends("prs", .openPR, "Your open PR")
        ends("reviews", .reviewRequested, "Review requested")
        ends("issues", .issue, "Assigned issue")
        return snap
    }

    static func query(_ token: String, _ q: String) async throws -> JSON {
        var req = URLRequest(url: URL(string: "https://api.github.com/graphql")!)
        req.httpMethod = "POST"
        req.setValue("bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("SWARM", forHTTPHeaderField: "User-Agent")
        req.httpBody = try JSONSerialization.data(withJSONObject: ["query": q])
        req.timeoutInterval = 20
        let (data, resp) = try await URLSession.shared.data(for: req)
        if let http = resp as? HTTPURLResponse, http.statusCode != 200 {
            throw NSError(domain: "GitHub", code: http.statusCode,
                          userInfo: [NSLocalizedDescriptionKey: "GitHub returned \(http.statusCode)"])
        }
        let root = JSON(try JSONSerialization.jsonObject(with: data))
        if let msg = root["errors"]?.array?.first?["message"]?.string, root["data"] == nil {
            throw NSError(domain: "GitHub", code: 1, userInfo: [NSLocalizedDescriptionKey: msg])
        }
        return root["data"] ?? JSON(NSNull())
    }
}

/// Tiny read-only JSON wrapper.
struct JSON {
    let raw: Any?
    init(_ raw: Any?) { self.raw = raw is NSNull ? nil : raw }
    subscript(key: String) -> JSON? {
        guard let v = (raw as? [String: Any])?[key], !(v is NSNull) else { return nil }
        return JSON(v)
    }
    var array: [JSON]? { (raw as? [Any])?.map(JSON.init) }
    var string: String? { raw as? String }
    var int: Int? { raw as? Int }
    var bool: Bool? { raw as? Bool }
}

/// The one secret SWARM keeps: an optional GitHub token, in the login Keychain.
enum Keychain {
    static let service = Bundle.main.bundleIdentifier ?? "swarm"

    static func get(_ account: String) -> String? {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                kSecAttrAccount as String: account, kSecReturnData as String: true]
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return nil }
        return String(data: d, encoding: .utf8)
    }

    static func set(_ value: String?, for account: String) {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                kSecAttrAccount as String: account]
        SecItemDelete(q as CFDictionary)
        guard let value, !value.isEmpty else { return }
        var add = q
        add[kSecValueData as String] = Data(value.utf8)
        SecItemAdd(add as CFDictionary, nil)
    }
}
