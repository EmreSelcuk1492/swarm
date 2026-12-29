import SwiftUI
import AppKit
import ServiceManagement

/// A System Settings–style group: optional title, rounded box of rows, optional footnote.
struct FormSection<Rows: View>: View {
    var title: String?
    var footer: String?
    @ViewBuilder var rows: Rows

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let title { Text(title).font(.system(size: 13, weight: .semibold)).padding(.leading, 2) }
            VStack(spacing: 0) { rows }
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.fill.quaternary))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(.separator.opacity(0.6), lineWidth: 0.5))
            if let footer {
                Text(footer).font(.system(size: 11)).foregroundStyle(.secondary).padding(.horizontal, 2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// Where SWARM looks, and what it's connected to. Shown in Settings and in the welcome window.
struct SourcesSection: View {
    @Environment(Store.self) private var store
    @State private var token = ""
    @State private var loginItem = SMAppService.mainApp.status == .enabled

    enum Kind { case root, single, media
        var caption: String {
            switch self {
            case .root: "Every git repo inside"
            case .single: "One project"
            case .media: "Each subfolder is a media project"
            }
        }
        var symbol: String { self == .media ? "film.stack.fill" : self == .single ? "folder.fill" : "folder.fill.badge.gearshape" }
    }

    var folders: [(String, Kind)] {
        store.rootPaths.map { ($0, .root) } + store.extraFolders.map { ($0, .single) } + (store.mediaRoot.map { [($0, .media)] } ?? [])
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            FormSection(title: "Folders", footer: "SWARM reads git history and file dates here. Nothing leaves your Mac except GitHub requests.") {
                ForEach(Array(folders.enumerated()), id: \.offset) { i, f in
                    if i > 0 { RowDivider() }
                    HStack(spacing: 10) {
                        IconSquare(symbol: f.1.symbol, color: f.1 == .media ? Pop.pink : Pop.blue)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(f.0).lineLimit(1).truncationMode(.middle)
                            Text(f.1.caption).font(.system(size: 11)).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button { remove(f.0, f.1) } label: { Image(systemName: "minus.circle.fill").foregroundStyle(.secondary) }
                            .buttonStyle(.borderless).help("Stop watching this folder")
                    }
                    .settingsRow()
                }
                if !folders.isEmpty { RowDivider() }
                HStack(spacing: 8) {
                    Button("Add Folder of Projects…") { add(.root) }
                    Button("Add Single Project…") { add(.single) }
                    if store.mediaRoot == nil { Button("Add Media Folder…") { add(.media) } }
                    Spacer()
                }
                .controlSize(.small)
                .settingsRow()
            }
            FormSection(title: "Connections") {
                HStack(spacing: 10) {
                    IconSquare(symbol: "chevron.left.forwardslash.chevron.right", color: .gray)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("GitHub")
                        Text(githubLine).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(2)
                    }
                    Spacer()
                    status(!store.accounts.isEmpty)
                }
                .settingsRow()
                if store.accounts.isEmpty || store.githubToken != nil {
                    HStack(spacing: 8) {
                        if store.githubToken != nil {
                            Text("A token is saved in your Keychain.").foregroundStyle(.secondary)
                            Spacer()
                            Button("Remove Token") { store.githubToken = nil }.controlSize(.small)
                        } else {
                            SecureField("Personal access token (repo, read:org)", text: $token)
                                .textFieldStyle(.roundedBorder).controlSize(.small)
                            Button("Save") { store.githubToken = token.trimmingCharacters(in: .whitespaces); token = "" }
                                .controlSize(.small).disabled(token.trimmingCharacters(in: .whitespaces).isEmpty)
                        }
                    }
                    .padding(.leading, 32)
                    .settingsRow()
                }
                RowDivider()
                HStack(spacing: 10) {
                    IconSquare(symbol: "sparkle", color: Pop.orange)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Claude Code")
                        Text(store.claudeFound ? "Shows which projects Claude is working in, and improves usage guesses"
                                               : "Not found. SWARM works from git activity only.")
                            .font(.system(size: 11)).foregroundStyle(.secondary)
                    }
                    Spacer()
                    status(store.claudeFound)
                }
                .settingsRow()
                RowDivider()
                HStack(spacing: 10) {
                    IconSquare(symbol: "terminal.fill", color: .black)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Open in a terminal")
                        Text(Store.projPath != nil ? "Clicking a project runs ~/.local/bin/proj and brings Rex forward"
                                                   : "Optional. Clicking a project shows it in Finder (see README to hook up a terminal).")
                            .font(.system(size: 11)).foregroundStyle(.secondary)
                    }
                    Spacer()
                    status(Store.projPath != nil, optional: true)
                }
                .settingsRow()
                RowDivider()
                HStack(spacing: 10) {
                    IconSquare(symbol: "power", color: Pop.green)
                    Text("Open at login")
                    Spacer()
                    Toggle("Open at login", isOn: Binding(get: { loginItem }, set: { on in
                        if on { try? SMAppService.mainApp.register() } else { try? SMAppService.mainApp.unregister() }
                        loginItem = SMAppService.mainApp.status == .enabled
                    }))
                    .labelsHidden().toggleStyle(.switch).controlSize(.small)
                }
                .settingsRow()
            }
        }
    }

    var githubLine: String {
        if !store.accounts.isEmpty { return "Connected as \(store.accounts.joined(separator: ", ")). Adds PRs, reviews and issues." }
        if ghPath == nil { return "Add a token below, or install the GitHub CLI and run gh auth login." }
        return store.githubError ?? "Run gh auth login in Terminal, or add a token below."
    }

    @ViewBuilder func status(_ ok: Bool, optional: Bool = false) -> some View {
        Image(systemName: ok ? "checkmark.circle.fill" : optional ? "minus.circle" : "exclamationmark.circle.fill")
            .foregroundStyle(ok ? Pop.green : optional ? .secondary : Pop.orange)
    }

    func tilde(_ url: URL) -> String {
        let home = LocalScanner.home.path
        return url.path.hasPrefix(home) ? "~" + url.path.dropFirst(home.count) : url.path
    }

    func add(_ kind: Kind) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = kind != .media
        panel.prompt = "Watch"
        panel.message = kind.caption
        NSApp.activate()
        guard panel.runModal() == .OK else { return }
        let paths = panel.urls.map(tilde)
        switch kind {
        case .root: store.rootPaths += paths.filter { !store.rootPaths.contains($0) }
        case .single: store.extraFolders += paths.filter { !store.extraFolders.contains($0) }
        case .media: store.mediaRoot = paths.first
        }
    }

    func remove(_ path: String, _ kind: Kind) {
        switch kind {
        case .root: store.rootPaths.removeAll { $0 == path }
        case .single: store.extraFolders.removeAll { $0 == path }
        case .media: store.mediaRoot = nil
        }
    }
}

/// First launch: what SWARM is, where it looks, what it's connected to.
@MainActor
enum WelcomeWindow {
    private static var window: NSWindow?

    static func showIfFirstRun(_ store: Store) {
        guard !UserDefaults.standard.bool(forKey: "welcomed") else { return }
        show(store)
    }

    static func show(_ store: Store) {
        if window == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 640, height: 760),
                             styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: false)
            w.title = "Welcome to SWARM"
            w.titlebarAppearsTransparent = true
            w.titleVisibility = .hidden
            w.isReleasedWhenClosed = false
            w.contentView = NSHostingView(rootView: WelcomeView { close() }.environment(store))
            w.center()
            window = w
        }
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }

    static func close() {
        UserDefaults.standard.set(true, forKey: "welcomed")
        window?.close()
    }
}

struct WelcomeView: View {
    var done: () -> Void
    var still = false

    var body: some View {
        let content = VStack(alignment: .leading, spacing: 22) {
            VStack(alignment: .leading, spacing: 10) {
                IconSquare(symbol: "square.stack.3d.up.fill", color: Pop.blue, size: 56)
                Text("Welcome to SWARM").font(.system(size: 26, weight: .bold))
                Text("SWARM lives on your notch. Hover it to see every project you're working on, what's next in each, and what's slipping: uncommitted work, reviews waiting on you, projects going cold.")
                    .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            SourcesSection()
            HStack {
                Text("You can change all of this later in Settings.").font(.system(size: 11)).foregroundStyle(.secondary)
                Spacer()
                Button("Get Started", action: done).keyboardShortcut(.defaultAction).controlSize(.large)
            }
        }
        .font(.system(size: 13))
        .padding(.horizontal, 32).padding(.top, 44).padding(.bottom, 26)
        .frame(width: 640)
        .background(Color(nsColor: .windowBackgroundColor))
        if still { content } else { ScrollView { content } }
    }
}
