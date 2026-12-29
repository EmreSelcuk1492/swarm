import SwiftUI

// MARK: Palette

enum Hearth {
    // Neutral macOS dark greys.
    static let bg = LinearGradient(colors: [Color(white: 0.12), Color(white: 0.10)], startPoint: .top, endPoint: .bottom)
    static let card = Color.white.opacity(0.06)
    static let line = Color.white.opacity(0.08)
    static let text = Color.white
    static let dim = Color(white: 0.6)
    static let next = Pop.green
}

struct Spark: View {
    let counts: [Int]
    let color: Color
    var body: some View {
        let top = max(counts.max() ?? 1, 1)
        HStack(alignment: .bottom, spacing: 2) {
            ForEach(Array(counts.enumerated()), id: \.offset) { _, n in
                Capsule()
                    .fill(n == 0 ? Color.primary.opacity(0.1) : color.opacity(0.35 + 0.65 * Double(n) / Double(top)))
                    .frame(width: 3, height: n == 0 ? 2 : 3 + 13 * CGFloat(n) / CGFloat(top))
            }
        }
        .frame(height: 16, alignment: .bottom)
        .accessibilityLabel("Activity over the last 14 days")
    }
}

// MARK: Cards

struct ProjectCard: View {
    let project: Project
    var reason: String? = nil
    var big = false
    var still = false
    @Environment(Store.self) private var store
    @State private var hover = false

    var body: some View {
        Button { store.open(project) } label: {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .center, spacing: 10) {
                    HeatDot(heat: project.heat, live: project.isLive, size: 10)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            if let icon = project.icon { Text(icon) }
                            Text(project.displayName)
                                .font(.system(size: big ? 17 : 14, weight: .semibold))
                                .foregroundStyle(Hearth.text)
                                .lineLimit(1)
                            if project.pinned { Image(systemName: "pin.fill").font(.caption2).foregroundStyle(.orange) }
                        }
                        Text("\(project.heat.title) · \(project.idleText)")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(project.heat.core.opacity(project.heat == .ash ? 0.7 : 1))
                    }
                    Spacer(minLength: 4)
                    Spark(counts: project.spark(), color: project.heat.core)
                }
                if let reason {
                    Text(reason).font(.system(size: 12.5)).foregroundStyle(Hearth.text.opacity(0.9))
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let status = project.status ?? project.lastCommitMessage.nilIfEmpty.map({ "Last: \($0)" }) {
                    Text(status).font(.system(size: 12)).foregroundStyle(Hearth.dim).lineLimit(2)
                }
                if let next = project.next {
                    Label(next, systemImage: "arrow.forward")
                        .font(.system(size: 12, weight: .medium)).foregroundStyle(Hearth.next).lineLimit(2)
                }
            }
            .padding(big ? 16 : 13)
            .frame(maxWidth: .infinity, minHeight: big ? 150 : 0, alignment: .topLeading)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Hearth.card)
                    .overlay(alignment: .topLeading) {
                        RadialGradient(colors: [project.heat.core.opacity(0.16 * project.heat.glow), .clear],
                                       center: .topLeading, startRadius: 0, endRadius: big ? 260 : 180)
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
            )
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(hover ? project.heat.core.opacity(0.5) : Hearth.line, lineWidth: 1))
            .scaleEffect(hover ? 1.01 : 1)
            .animation(.spring(duration: 0.25), value: hover)
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .contextMenu {
            if let path = project.localPath { Button("Show in Finder") { NSWorkspace.shared.open(path) } }
            if let url = project.githubURL { Button("Open on GitHub") { NSWorkspace.shared.open(url) } }
            Divider()
            Menu("Tier") {
                ForEach(Tier.allCases) { t in Button(t.title) { store.setTier(t, for: project.name) } }
                Divider()
                Button("Use SWARM's guess") { store.setTier(nil, for: project.name) }
            }
            Menu("Category") {
                ForEach(Category.allCases) { c in Button { store.setCategory(c, for: project.name) } label: { Label(c.title, systemImage: c.symbol) } }
            }
        }
    }
}

struct LooseEndRow: View {
    let end: LooseEnd
    var body: some View {
        Button { if let u = end.url { NSWorkspace.shared.open(u) } } label: {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: end.kind.symbol)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(color)
                    .frame(width: 18)
                VStack(alignment: .leading, spacing: 2) {
                    Text(end.title).font(.system(size: 12.5, weight: .medium)).foregroundStyle(Hearth.text).lineLimit(2)
                    Text("\(end.project) · \(end.detail)\(age)").font(.system(size: 11)).foregroundStyle(Hearth.dim).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(.vertical, 7)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    var age: String {
        guard let s = end.since else { return "" }
        let d = Int(Date().timeIntervalSince(s) / 86_400)
        return d <= 0 ? " · today" : " · \(d)d"
    }

    var color: Color {
        switch end.kind {
        case .reviewRequested: .orange
        case .uncommitted, .unpushed, .noRemote: Color(red: 1, green: 0.78, blue: 0.4)
        case .openPR: Color(red: 0.6, green: 0.8, blue: 1)
        case .issue: Color(red: 0.75, green: 0.7, blue: 1)
        }
    }
}

// MARK: Window

struct HearthView: View {
    @Environment(Store.self) private var store
    var still = false
    private let grid = [GridItem(.adaptive(minimum: 250, maximum: 400), spacing: 12)]

    var body: some View {
        HStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                    header
                    if !store.picks.isEmpty {
                        section("Today's pick", "Move one of these and nothing slips") {
                            HStack(alignment: .top, spacing: 12) {
                                ForEach(store.picks) { ProjectCard(project: $0.project, reason: $0.reason, big: true, still: still) }
                            }
                        }
                    }
                    let fire = store.board.filter { $0.heat <= .warm }
                    let cooling = store.board.filter { $0.heat > .warm }
                    if !fire.isEmpty {
                        section("On the fire", "Touched in the last 4 days") {
                            LazyVGrid(columns: grid, spacing: 12) { ForEach(fire) { ProjectCard(project: $0, still: still) } }
                        }
                    }
                    if !cooling.isEmpty {
                        section("Cooling off", "Revive it or park it — right-click to stop watching") {
                            LazyVGrid(columns: grid, spacing: 12) { ForEach(cooling) { ProjectCard(project: $0, still: still) } }
                        }
                    }
                }
                .padding(28)
            }
            Rectangle().fill(Hearth.line).frame(width: 1)
            looseEnds.frame(width: 330)
        }
        .background(Hearth.bg)
        .preferredColorScheme(.dark)
    }

    var header: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 4) {
                Text("SWARM").font(.system(size: 26, weight: .bold)).foregroundStyle(Hearth.text)
                Text(summary).font(.system(size: 13)).foregroundStyle(Hearth.dim)
            }
            Spacer()
            if store.loading { ProgressView().controlSize(.small) }
            Button { Task { await store.refresh() } } label: { Image(systemName: "arrow.clockwise") }
                .buttonStyle(.borderless).foregroundStyle(Hearth.dim).help("Refresh")
            Button { SettingsWindow.show(store) } label: { Image(systemName: "gearshape") }
                .buttonStyle(.borderless).foregroundStyle(Hearth.dim).help("Settings")
        }
    }

    var summary: String {
        let hot = store.board.filter { $0.heat == .blazing }.count
        let cold = store.goingCold.count
        var parts = ["\(store.board.count) projects alive", "\(hot) blazing"]
        if cold > 0 { parts.append("\(cold) going cold") }
        if !store.accounts.isEmpty { parts.append("GitHub: \(store.accounts.joined(separator: ", "))") }
        return parts.joined(separator: "  ·  ")
    }

    var looseEnds: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("Loose ends").font(.system(size: 15, weight: .semibold)).foregroundStyle(Hearth.text)
                    Spacer()
                    Text("\(store.looseEnds.count)").font(.system(size: 12, weight: .semibold).monospacedDigit())
                        .foregroundStyle(Hearth.dim)
                }
                Text("Unfinished work across every repo").font(.system(size: 11.5)).foregroundStyle(Hearth.dim)
                    .padding(.bottom, 8)
                if let err = store.githubError {
                    Text(err).font(.system(size: 11.5)).foregroundStyle(.orange).padding(.bottom, 8)
                }
                ForEach(groups, id: \.0) { title, items in
                    Text(title).font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Hearth.dim.opacity(0.8)).padding(.top, 10)
                    ForEach(items) { LooseEndRow(end: $0) }
                }
            }
            .padding(20)
        }
        .background(Color.black.opacity(0.18))
    }

    var groups: [(String, [LooseEnd])] {
        let order: [(String, Set<LooseEndKind>)] = [
            ("Waiting on you", [.reviewRequested]),
            ("Not safe yet", [.uncommitted, .unpushed, .noRemote]),
            ("Your open PRs", [.openPR]),
            ("Assigned issues", [.issue]),
        ]
        return order.compactMap { title, kinds in
            let items = store.looseEnds.filter { kinds.contains($0.kind) }
            return items.isEmpty ? nil : (title, items)
        }
    }

    func section<C: View>(_ title: String, _ sub: String, @ViewBuilder content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(title).font(.system(size: 17, weight: .semibold)).foregroundStyle(Hearth.text)
                Text(sub).font(.system(size: 12)).foregroundStyle(Hearth.dim)
            }
            content()
        }
    }
}

// MARK: Menu bar

struct MenuBarPanel: View {
    @Environment(Store.self) private var store
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("SWARM").font(.system(size: 13, weight: .semibold))
                Spacer()
                Text("\(store.board.count) alive").font(.caption).foregroundStyle(Hearth.dim)
            }
            if !store.picks.isEmpty {
                Text("Today's pick").font(.system(size: 11, weight: .semibold)).foregroundStyle(Hearth.dim)
                ForEach(store.picks) { pick in
                    Button { store.open(pick.project) } label: {
                        HStack(spacing: 8) {
                            HeatDot(heat: pick.project.heat, live: pick.project.isLive)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(pick.project.displayName).font(.system(size: 13, weight: .semibold))
                                Text(pick.reason).font(.system(size: 11)).foregroundStyle(Hearth.dim).lineLimit(2)
                            }
                            Spacer(minLength: 0)
                        }.contentShape(Rectangle())
                    }.buttonStyle(.plain)
                }
            }
            if !store.goingCold.isEmpty {
                Text("Going cold").font(.system(size: 11, weight: .semibold)).foregroundStyle(Hearth.dim).padding(.top, 4)
                ForEach(store.goingCold.prefix(5)) { p in
                    Button { store.open(p) } label: {
                        HStack { HeatDot(heat: p.heat, live: p.isLive); Text(p.displayName).font(.system(size: 12.5)); Spacer(); Text(p.idleText).font(.caption).foregroundStyle(Hearth.dim) }
                            .contentShape(Rectangle())
                    }.buttonStyle(.plain)
                }
            }
            Divider()
            HStack {
                Button("Open SWARM") { openWindow(id: "hearth"); NSApp.activate() }
                Button("Settings…") { SettingsWindow.show(store) }
                Button("Quit") { NSApp.terminate(nil) }
                Spacer()
                Text("\(store.looseEnds.count) loose ends").font(.caption).foregroundStyle(Hearth.dim)
            }
        }
        .padding(14)
        .frame(width: 320)
        .preferredColorScheme(.dark)
    }
}
