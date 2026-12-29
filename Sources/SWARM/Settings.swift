import SwiftUI
import AppKit

/// Settings opens from the island, the menu bar or the full window, so it's a window SWARM owns itself.
@MainActor
enum SettingsWindow {
    private static var window: NSWindow?

    /// QA only: the real window, parked behind the desktop picture (invisible) and never activated, so `screencapture -l` can grab it.
    static func showOffscreen(_ store: Store, dark: Bool) -> Int {
        let w = OffscreenWindow(contentRect: NSRect(x: -6000, y: -6000, width: 860, height: 1400),
                                styleMask: [.titled, .fullSizeContentView], backing: .buffered, defer: false)
        w.titlebarAppearsTransparent = true
        w.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        w.contentView = NSHostingView(rootView: SettingsView(still: true).environment(store))
        w.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) - 1)
        w.setFrameOrigin(NSPoint(x: 0, y: 0))
        w.orderBack(nil)
        window = w
        return w.windowNumber
    }

    static func show(_ store: Store) {
        if window == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 860, height: 720),
                             styleMask: [.titled, .closable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
            w.title = "SWARM Settings"
            w.titlebarAppearsTransparent = true
            w.titlebarSeparatorStyle = .none
            w.isReleasedWhenClosed = false
            w.contentView = NSHostingView(rootView: SettingsView().environment(store))
            w.center()
            window = w
        }
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }
}

final class OffscreenWindow: NSWindow {
    override func constrainFrameRect(_ r: NSRect, to screen: NSScreen?) -> NSRect { r }
    override var canBecomeKey: Bool { false }
}

struct SettingsView: View {
    @Environment(Store.self) private var store
    var still = false
    @State private var showAsh = false

    /// Everything SWARM knows about that you've touched in the last 60 days, plus anything you've set.
    var rows: [Project] {
        let set = store.overrides
        return store.projects.filter { showAsh || $0.idleDays <= 60 || set[$0.name] != nil }
    }

    var body: some View {
        Group {
            if still { content } else { ScrollView { content } }
        }
        .frame(minWidth: 760, minHeight: 560)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    var content: some View {
        VStack(alignment: .leading, spacing: 24) {
            header
            SourcesSection()
            section("Island", footer: store.isolated.isEmpty
                    ? "Every category shows on the island. Turn one off to keep it out of the island and today's mission."
                    : "Only \(store.isolated.map(\.title).sorted().joined(separator: ", ")) show on the island and in today's mission.") {
                ForEach(Array(Category.allCases.enumerated()), id: \.element) { i, c in
                    if i > 0 { RowDivider() }
                    HStack(spacing: 10) {
                        IconSquare(symbol: c.symbol, color: c.color)
                        Text(c.title)
                        Text("\(store.projects.filter { $0.category == c && rows.contains($0) }.count)").foregroundStyle(.secondary)
                        Spacer()
                        Toggle(c.title, isOn: Binding(get: { store.shows(c) }, set: { store.setShown(c, $0) }))
                            .labelsHidden().toggleStyle(.switch).controlSize(.small)
                    }
                    .settingsRow()
                }
                RowDivider()
                HStack(spacing: 10) {
                    IconSquare(symbol: "bell.badge.fill", color: Pop.red)
                    Text("Warn when a main project sits for")
                    Spacer()
                    Stepper("\(store.coldAfterDays) days", value: Binding(get: { store.coldAfterDays }, set: { store.coldAfterDays = $0 }), in: 2...30)
                        .monospacedDigit()
                }
                .settingsRow()
            }
            section("Tiers", footer: "SWARM guesses each project's tier from the days you worked on it in the last 30. A sparkle means it's still the guess.") {
                ForEach(Array(Tier.allCases.enumerated()), id: \.element) { i, t in
                    if i > 0 { RowDivider() }
                    HStack(spacing: 10) {
                        Circle().fill(t.color).frame(width: 9, height: 9).frame(width: 22)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(t.title)
                            Text(t.blurb).font(.system(size: 11)).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text("\(store.projects.filter { $0.tier == t && rows.contains($0) }.count)")
                            .monospacedDigit().foregroundStyle(.secondary)
                    }
                    .settingsRow()
                }
            }
            ForEach(Category.allCases) { c in
                let items = rows.filter { $0.category == c }
                if !items.isEmpty {
                    section(c.title) {
                        ForEach(Array(items.enumerated()), id: \.element.id) { i, p in
                            if i > 0 { RowDivider(inset: 38) }
                            SettingsRow(project: p, still: still)
                        }
                    }
                }
            }
            section(nil) {
                HStack {
                    Text("Show projects untouched for 60+ days")
                    Spacer()
                    Toggle("Show old projects", isOn: $showAsh).labelsHidden().toggleStyle(.switch).controlSize(.small)
                }
                .settingsRow()
            }
        }
        .font(.system(size: 13))
        .frame(maxWidth: 780)
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 28).padding(.top, 40).padding(.bottom, 28)
    }

    var header: some View {
        HStack(alignment: .center, spacing: 14) {
            IconSquare(symbol: "square.stack.3d.up.fill", color: Pop.blue, size: 40)
            VStack(alignment: .leading, spacing: 2) {
                Text("Your squad").font(.system(size: 20, weight: .semibold))
                Text("Pick which projects matter. SWARM shows the rest less.")
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 20)
            Button("Reset to Guesses") { store.resetAll() }.controlSize(.regular)
        }
    }

    func section<C: View>(_ title: String?, footer: String? = nil, @ViewBuilder rows: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if let title { Text(title).font(.system(size: 13, weight: .semibold)).padding(.leading, 2) }
            VStack(spacing: 0) { rows() }
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.fill.quaternary))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(.separator.opacity(0.6), lineWidth: 0.5))
            if let footer {
                Text(footer).font(.system(size: 11)).foregroundStyle(.secondary).padding(.horizontal, 2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// The coloured rounded square System Settings puts in front of each row.
struct IconSquare: View {
    let symbol: String
    let color: Color
    var size: CGFloat = 22
    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.5, weight: .semibold)).foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(RoundedRectangle(cornerRadius: size * 0.25, style: .continuous).fill(color.gradient))
    }
}

struct RowDivider: View {
    var inset: CGFloat = 44
    var body: some View { Divider().padding(.leading, inset) }
}

extension View {
    func settingsRow() -> some View { padding(.horizontal, 12).padding(.vertical, 8).frame(minHeight: 40) }
}

struct SettingsRow: View {
    let project: Project
    var still = false
    @Environment(Store.self) private var store

    var body: some View {
        let mine = Suggest.workDays30(project), any = Suggest.activeDays30(project)
        HStack(spacing: 10) {
            HeatDot(heat: project.heat, live: project.isLive)
                .frame(width: 16)
                .opacity(project.tier == .hidden ? 0.35 : 1)
                .help(project.isLive ? "Claude is working in it now" : project.heat.title)
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 5) {
                    if let icon = project.icon { Text(icon).font(.system(size: 12)) }
                    Text(project.displayName)
                        .foregroundStyle(project.tier == .hidden ? .secondary : .primary).lineLimit(1)
                }
                Text(usage(mine: mine, any: any))
                    .font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                    .help(usageHelp(mine: mine, any: any))
            }
            .frame(minWidth: 150, maxWidth: 220, alignment: .leading)
            Spark(counts: project.spark(days: 14), color: project.tier.color).fixedSize()
            Spacer(minLength: 8)
            Picker("Category", selection: Binding(get: { project.category }, set: { store.setCategory($0, for: project.name) })) {
                ForEach(Category.allCases) { c in Label(c.title, systemImage: c.symbol).tag(c) }
            }
            .labelsHidden().pickerStyle(.menu).controlSize(.small).fixedSize()
            Picker("Tier", selection: Binding(get: { project.tier }, set: { store.setTier($0, for: project.name) })) {
                ForEach(Tier.allCases) { t in Text(t.title).tag(t) }
            }
            .labelsHidden().pickerStyle(.segmented).controlSize(.small).fixedSize()
            guessMark.frame(width: 16)
        }
        .settingsRow()
    }

    /// Short enough to fit under the name; the full story is in the tooltip.
    func usage(mine: Int, any: Int) -> String {
        mine == 0 ? "Last worked \(project.idleText)" : "\(mine) day\(mine == 1 ? "" : "s") this month"
    }

    func usageHelp(mine: Int, any: Int) -> String {
        var s = "You worked on it \(mine) of the last 30 days"
        if any > mine { s += ", Claude on \(any - mine) more on its own" }
        return s + ". Last touched \(project.idleText)."
    }

    /// A sparkle while both tier and category are SWARM's guess; otherwise a button back to the guess.
    @ViewBuilder var guessMark: some View {
        if project.tierSuggested && project.categorySuggested {
            Image(systemName: "sparkle").font(.system(size: 10)).foregroundStyle(.tertiary)
                .help("SWARM's guess from your usage")
        } else {
            Button {
                store.setTier(nil, for: project.name); store.setCategory(nil, for: project.name)
            } label: { Image(systemName: "arrow.uturn.backward").font(.system(size: 10, weight: .medium)) }
                .buttonStyle(.borderless).foregroundStyle(.secondary)
                .help("Go back to SWARM's guess")
        }
    }
}
