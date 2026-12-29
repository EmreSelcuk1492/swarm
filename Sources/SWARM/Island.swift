import AppKit
import SwiftUI

// MARK: Geometry of the real notch

struct NotchMetrics {
    var width: CGFloat
    var height: CGFloat
    var hasNotch: Bool

    @MainActor static func of(_ screen: NSScreen) -> NotchMetrics {
        let top = screen.safeAreaInsets.top
        if top > 0, let l = screen.auxiliaryTopLeftArea, let r = screen.auxiliaryTopRightArea {
            return NotchMetrics(width: screen.frame.width - l.width - r.width, height: top, hasNotch: true)
        }
        // External display (or lid closed): no camera to wrap, so a slimmer gap, sized to this screen's menu bar.
        let menuBar = screen.frame.maxY - screen.visibleFrame.maxY
        return NotchMetrics(width: 120, height: menuBar > 0 ? max(24, menuBar) : 28, hasNotch: false)
    }
}

@MainActor @Observable
final class IslandModel {
    var expanded = false
    var selected: String?
    var order: [String] = []     // list order, frozen while open
    var notch = NotchMetrics(width: 200, height: 32, hasNotch: true)
    let wing: CGFloat = 86
    let expandedSize = CGSize(width: 760, height: 404)

    var collapsedSize: CGSize { CGSize(width: notch.width + wing * 2, height: notch.height) }
    var size: CGSize {
        expanded ? expandedSize : collapsedSize
    }
}

// MARK: Shape — flat top that melts into the bezel, rounded bottom, concave shoulders like the real notch

struct IslandShape: Shape {
    var bottomRadius: CGFloat
    var shoulder: CGFloat = 8

    var animatableData: CGFloat {
        get { bottomRadius }
        set { bottomRadius = newValue }
    }

    func path(in r: CGRect) -> Path {
        var p = Path()
        let s = shoulder, b = min(bottomRadius, r.height / 2, r.width / 4)
        p.move(to: CGPoint(x: r.minX, y: r.minY))
        p.addQuadCurve(to: CGPoint(x: r.minX + s, y: r.minY + s), control: CGPoint(x: r.minX + s, y: r.minY))
        p.addLine(to: CGPoint(x: r.minX + s, y: r.maxY - b))
        p.addQuadCurve(to: CGPoint(x: r.minX + s + b, y: r.maxY), control: CGPoint(x: r.minX + s, y: r.maxY))
        p.addLine(to: CGPoint(x: r.maxX - s - b, y: r.maxY))
        p.addQuadCurve(to: CGPoint(x: r.maxX - s, y: r.maxY - b), control: CGPoint(x: r.maxX - s, y: r.maxY))
        p.addLine(to: CGPoint(x: r.maxX - s, y: r.minY + s))
        p.addQuadCurve(to: CGPoint(x: r.maxX, y: r.minY), control: CGPoint(x: r.maxX - s, y: r.minY))
        p.closeSubpath()
        return p
    }
}

// MARK: The island — a list of your projects, Dynamic Island style

struct IslandView: View {
    @Environment(Store.self) private var store
    @Environment(IslandModel.self) private var model
    var still = false

    static let maxRows = 7

    /// Order is frozen while the island is open, so rows never move under the pointer.
    var list: [Project] {
        let live = store.islandList
        guard !model.order.isEmpty else { return live }
        let byName = Dictionary(live.map { ($0.name, $0) }, uniquingKeysWith: { a, _ in a })
        return model.order.compactMap { byName[$0] } + live.filter { !model.order.contains($0.name) }
    }

    var selected: Project? {
        if let s = model.selected, let p = list.first(where: { $0.name == s }) { return p }
        return list.first
    }

    var liveCount: Int { store.squad.filter(\.isLive).count }

    /// The glass panel hangs just under the black pill.
    var panelSize: CGSize {
        CGSize(width: model.expandedSize.width, height: model.expandedSize.height - model.notch.height - 8)
    }

    var body: some View {
        ZStack(alignment: .top) {
            if model.expanded {
                expanded
                    .padding(18)
                    .frame(width: panelSize.width, height: panelSize.height, alignment: .topLeading)
                    .glassPanel(cornerRadius: 28)
                    .shadow(color: .black.opacity(0.18), radius: 20, y: 8)
                    .padding(.top, model.notch.height + 8)
                    .transition(.asymmetric(
                        insertion: .scale(scale: 0.92, anchor: .top).combined(with: .opacity),
                        removal: .scale(scale: 0.96, anchor: .top).combined(with: .opacity)))
            }
            // The pill always stays: black so it melts into the notch.
            collapsed
                .frame(width: model.collapsedSize.width, height: model.notch.height)
                .background(IslandShape(bottomRadius: 12).fill(.black))
                .environment(\.colorScheme, .dark)
        }
        .frame(width: model.expandedSize.width, height: model.expandedSize.height, alignment: .top)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .animation(.spring(response: 0.34, dampingFraction: 0.9), value: model.expanded)
    }

    // Collapsed: live sessions on the left of the camera, main projects going cold on the right.
    var collapsed: some View {
        HStack(spacing: 0) {
            HStack(spacing: 5) {
                if liveCount > 0 {
                    LiveDot(still: still)
                    Text("\(liveCount) live").foregroundStyle(Pop.green)
                } else {
                    Image(systemName: "square.stack.fill").foregroundStyle(Pop.dim)
                    Text("\(list.count)").foregroundStyle(Pop.dim)
                }
            }
            .frame(width: model.wing)
            if !model.notch.hasNotch, let pick = store.picks.first {
                // No camera here, so the middle shows today's mission.
                Label(pick.project.displayName, systemImage: "star.fill")
                    .labelStyle(MissionLabelStyle()).foregroundStyle(.white)
                    .lineLimit(1).frame(width: model.notch.width)
            } else {
                Spacer(minLength: model.notch.width)
            }
            HStack(spacing: 4) {
                let cold = store.goingCold.count
                Image(systemName: cold > 0 ? "exclamationmark.circle.fill" : "checkmark.circle.fill")
                    .foregroundStyle(cold > 0 ? Pop.orange : Pop.dim)
                if cold > 0 { Text("\(cold)").foregroundStyle(Pop.orange) }
            }
            .frame(width: model.wing)
            .help("Main projects going cold")
        }
        .font(.system(size: 12, weight: .semibold).monospacedDigit())
        .frame(height: model.notch.height)
        .padding(.horizontal, 8)
    }

    var expanded: some View {
        VStack(alignment: .leading, spacing: 12) {
            topBar
            HStack(alignment: .top, spacing: 16) {
                rows.frame(maxWidth: .infinity, alignment: .topLeading)
                Rectangle().fill(.separator).frame(width: 0.5).padding(.vertical, 4)
                if let p = selected {
                    DetailPane(project: p, pick: store.picks.first { $0.project.name == p.name })
                        .frame(width: 268)
                }
            }
        }
    }

    /// Category filter (same setting as in Settings), a one-line summary and the Settings button.
    var topBar: some View {
        HStack(spacing: 5) {
            ForEach(Category.allCases.filter { c in store.board.contains { $0.category == c } }) { c in
                let on = store.shows(c)
                Button { store.toggleIsolate(c) } label: {
                    Image(systemName: c.symbol)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(on ? AnyShapeStyle(c.color) : AnyShapeStyle(.tertiary))
                        .frame(width: 28, height: 22)
                        .background(Capsule().fill(.primary.opacity(on ? 0.1 : 0)))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain).help(c.title + (on ? " is shown" : " is hidden"))
            }
            Spacer(minLength: 8)
            Text(summary).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
            Button { SettingsWindow.show(store) } label: {
                Image(systemName: "gearshape").font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary)
                    .frame(width: 24, height: 24).contentShape(Circle())
            }
            .buttonStyle(.plain).help("Settings")
        }
    }

    var summary: String {
        var parts = ["\(store.streak)-day streak"]
        if liveCount > 0 { parts.append("\(liveCount) live") }
        if !store.goingCold.isEmpty { parts.append("\(store.goingCold.count) going cold") }
        parts.append("\(store.looseEnds.count) loose ends")
        return parts.joined(separator: " · ")
    }

    var rows: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(list.prefix(Self.maxRows)) { ProjectRow(project: $0, selected: $0.name == selected?.name) }
            if list.count > Self.maxRows {
                Button { SettingsWindow.show(store) } label: {
                    Text("\(list.count - Self.maxRows) more in Settings").font(.system(size: 11)).foregroundStyle(.secondary)
                }
                .buttonStyle(.plain).padding(.leading, 10).padding(.top, 4)
            }
            if list.isEmpty {
                Text("Nothing in the categories you picked.").font(.system(size: 12)).foregroundStyle(.secondary).padding(10)
            }
        }
    }
}

extension View {
    /// Liquid Glass on macOS 26, the closest material before it.
    @ViewBuilder func glassPanel(cornerRadius: CGFloat) -> some View {
        if #available(macOS 26, *) {
            glassEffect(.regular, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        } else {
            background(.regularMaterial, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        }
    }

    /// Glass capsule buttons. Drawn by hand: native glass buttons render as "inactive" (grey) in the island,
    /// because the island never becomes the key window.
    @ViewBuilder func glassButton(prominent: Bool = false) -> some View {
        let label = buttonStyle(GlassCapsuleStyle(prominent: prominent))
        if prominent {
            // Glass tints wash out in a window that isn't key, so the main action keeps a solid fill.
            label.background(Capsule().fill(Pop.blue.gradient))
                .overlay(Capsule().strokeBorder(.white.opacity(0.18), lineWidth: 0.5))
        } else if #available(macOS 26, *) {
            label.glassEffect(.regular.interactive(), in: Capsule())
        } else {
            label.background(.regularMaterial, in: Capsule())
        }
    }
}

struct GlassCapsuleStyle: ButtonStyle {
    var prominent: Bool
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(prominent ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
            .padding(.horizontal, 14).frame(height: 34)
            .contentShape(Capsule())
            .opacity(configuration.isPressed ? 0.75 : 1)
    }
}

/// Star in yellow, title in white: how Apple marks a featured item.
struct MissionLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 4) { configuration.icon.foregroundStyle(Pop.yellow).imageScale(.small); configuration.title }
    }
}

/// A steady green dot, like macOS's own recording indicators. (A pulsing one made SwiftUI relayout every frame.)
struct LiveDot: View {
    var still = false
    var body: some View {
        Circle().fill(Pop.green).frame(width: 6, height: 6)
            .accessibilityLabel("Claude is working")
    }
}

/// One project: hover to see its details, click to open it in Rex.
struct ProjectRow: View {
    let project: Project
    let selected: Bool
    @Environment(Store.self) private var store
    @Environment(IslandModel.self) private var model

    var subtitle: String {
        if let n = project.next { return n }
        if let s = project.status ?? project.lastCommitMessage.nilIfEmpty { return s }
        return "\(project.tier.title) · \(project.category.title)"
    }

    var body: some View {
        Button { store.open(project) } label: {
            HStack(spacing: 10) {
                Image(systemName: project.category.symbol)
                    .font(.system(size: 11, weight: .medium)).foregroundStyle(project.category.color)
                    .frame(width: 16)
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 4) {
                        Text(project.displayName).font(.system(size: 13, weight: .medium)).foregroundStyle(.primary)
                        if store.picks.contains(where: { $0.project.name == project.name }) {
                            Image(systemName: "star.fill").font(.system(size: 9)).foregroundStyle(Pop.yellow)
                                .help("Today's mission")
                        }
                    }
                    Text(subtitle).font(.system(size: 11)).foregroundStyle(.secondary)
                }
                .lineLimit(1)
                Spacer(minLength: 6)
                if project.isLive {
                    HStack(spacing: 4) { LiveDot(still: true); Text("Live") }
                        .font(.system(size: 11, weight: .semibold)).foregroundStyle(Pop.green)
                } else {
                    Text(project.idleShort).font(.system(size: 11).monospacedDigit())
                        .foregroundStyle(project.heat >= .cold && project.tier == .core ? AnyShapeStyle(Pop.orange) : AnyShapeStyle(.secondary))
                }
            }
            .padding(.horizontal, 10)
            .frame(height: 34)
            .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(.primary.opacity(selected ? 0.08 : 0)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(project.localPath != nil ? "Open \(project.displayName) in Rex" : "Open \(project.displayName) on GitHub")
        .onHover { if $0 { model.selected = project.name } }
    }
}

/// The selected project: what it is, where it stands, what's next, and the ways to open it.
struct DetailPane: View {
    let project: Project
    let pick: Pick?
    @Environment(Store.self) private var store

    var body: some View {
        let ends = store.looseEnds.filter { $0.project == project.name }
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(project.displayName).font(.system(size: 17, weight: .semibold)).lineLimit(1)
                HStack(spacing: 5) {
                    Image(systemName: project.category.symbol).foregroundStyle(project.category.color)
                    Text("\(project.category.title) · \(project.tier.title)")
                }
                .font(.system(size: 11)).foregroundStyle(.secondary)
            }
            if let pick {
                Label(pick.reason, systemImage: "star.fill").labelStyle(MissionLabelStyle())
                    .font(.system(size: 12)).lineLimit(2)
            }
            VStack(alignment: .leading, spacing: 6) {
                if project.isLive { fact("bolt.fill", "Claude is working in here now", color: Pop.green) }
                if let n = project.next { fact("arrow.forward.circle.fill", n, color: Pop.blue, strong: true) }
                if let s = project.status ?? project.lastCommitMessage.nilIfEmpty { fact("text.bubble.fill", s) }
                fact("clock.fill", "Last worked \(project.idleText)")
                ForEach(ends.prefix(2)) { fact($0.kind.symbol, $0.title, color: Pop.yellow) }
                if ends.count > 2 { fact("ellipsis.circle.fill", "\(ends.count - 2) more loose ends", color: Pop.yellow) }
            }
            Spacer(minLength: 0)
            HStack(spacing: 8) {
                Button { store.open(project) } label: {
                    Label(project.localPath == nil ? "Open on GitHub" : Store.projPath != nil ? "Open in Rex" : "Show in Finder",
                          systemImage: project.localPath == nil ? "arrow.up.right.square.fill" : Store.projPath != nil ? "terminal.fill" : "folder.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .frame(maxWidth: .infinity)
                }
                .glassButton(prominent: true)
                .help(project.localPath != nil ? "A Rex terminal in this project, with its Claude session resumed" : "No local copy, so this opens GitHub")
                if let path = project.localPath, Store.projPath != nil {
                    Button { NSWorkspace.shared.open(path) } label: { Image(systemName: "folder.fill") }
                        .glassButton()
                        .help("Show in Finder")
                }
                if project.localPath != nil, let url = project.githubURL {
                    Button { NSWorkspace.shared.open(url) } label: { Image(systemName: "arrow.up.right.square.fill") }
                        .glassButton()
                        .help("Open on GitHub")
                }
            }
        }
        .padding(.vertical, 4)
        .frame(maxHeight: .infinity, alignment: .topLeading)
    }

    /// One line of detail: a tinted symbol, then plain text (primary for what matters, secondary for the rest).
    func fact(_ icon: String, _ text: String, color: Color? = nil, strong: Bool = false) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 7) {
            Image(systemName: icon).font(.system(size: 11))
                .foregroundStyle(color.map { AnyShapeStyle($0) } ?? AnyShapeStyle(.secondary)).frame(width: 14)
            Text(text).font(.system(size: 12))
                .foregroundStyle(strong || color != nil ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary)).lineLimit(2)
        }
    }
}

// MARK: Window that sits on the notch

final class IslandPanel: NSPanel {
    // macOS pushes windows below the menu bar; the island has to sit on top of it, around the notch.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

extension NSScreen {
    var displayID: CGDirectDisplayID {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
    }
}

/// One island per display: the built-in screen wraps the real notch, external monitors get a matching
/// pill at the top-center of their menu bar. Rebuilt whenever displays are plugged, unplugged or the lid closes.
@MainActor
final class IslandHub {
    private let store: Store
    private var islands: [CGDirectDisplayID: IslandController] = [:]
    private var tokens: [NSObjectProtocol] = []

    init(store: Store) {
        self.store = store
        sync()
        tokens.append(NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                                             object: nil, queue: .main) { [weak self] _ in
            // Displays settle over a moment after a plug or lid change.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { MainActor.assumeIsolated { self?.sync() } }
        })
        for name in [NSWorkspace.activeSpaceDidChangeNotification, NSWorkspace.didActivateApplicationNotification] {
            tokens.append(NSWorkspace.shared.notificationCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.islands.values.forEach { $0.bringToFront() } }
            })
        }
        // Which projects have Claude working in them; shown quietly in the collapsed island, never as a pop-out.
        Timer.scheduledTimer(withTimeInterval: 10, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.store.liveTick() }
        }
    }

    func sync() {
        let screens = Dictionary(NSScreen.screens.map { ($0.displayID, $0) }, uniquingKeysWith: { a, _ in a })
        for (id, island) in islands where screens[id] == nil {
            island.close()
            islands[id] = nil
        }
        for (id, screen) in screens {
            if let island = islands[id] { island.layout(on: screen) } else { islands[id] = IslandController(store: store, screen: screen) }
        }
    }
}

@MainActor
final class IslandController {
    let model = IslandModel()
    private let panel: IslandPanel
    private var timer: Timer?
    private var collapseWork: DispatchWorkItem?
    private let store: Store
    private var frame: NSRect = .zero        // this display's frame

    init(store: Store, screen: NSScreen) {
        self.store = store
        panel = IslandPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.mainMenuWindow)) + 3)
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        panel.isMovable = false
        panel.hidesOnDeactivate = false          // stay visible while other apps are in front
        panel.isFloatingPanel = true
        panel.ignoresMouseEvents = true
        let host = NSHostingView(rootView: IslandView().environment(store).environment(model))
        host.sizingOptions = []   // the panel has a fixed size; don't re-measure the window every animation frame
        host.layer?.backgroundColor = .clear
        panel.contentView = host
        layout(on: screen)
        panel.orderFrontRegardless()
        // Poll the pointer (no Accessibility permission needed) and expand while it's over this island.
        timer = Timer.scheduledTimer(withTimeInterval: 1 / 30, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.track() }
        }
    }

    func bringToFront() { panel.orderFrontRegardless() }

    func close() {
        timer?.invalidate()
        collapseWork?.cancel()
        panel.orderOut(nil)
    }

    // MARK: Layout

    /// The panel is always the expanded size; only the drawn island changes, so the animation never clips.
    func layout(on screen: NSScreen) {
        frame = screen.frame
        model.notch = NotchMetrics.of(screen)
        let w = min(model.expandedSize.width + 60, frame.width), h = model.expandedSize.height + 40
        panel.setFrame(NSRect(x: frame.midX - w / 2, y: frame.maxY - h, width: w, height: h), display: true)
    }

    /// The live island rect in screen coordinates.
    private var hotRect: NSRect {
        let s = model.size
        return NSRect(x: frame.midX - s.width / 2, y: frame.maxY - s.height, width: s.width, height: s.height)
    }

    private var hoverSince: Date?

    /// Opens after the pointer rests on the island for a moment (passing through to the menu bar doesn't count),
    /// closes shortly after it leaves.
    private func track() {
        let p = NSEvent.mouseLocation
        let inside = hotRect.insetBy(dx: -4, dy: -4).contains(p)
        panel.ignoresMouseEvents = !inside
        if inside {
            collapseWork?.cancel(); collapseWork = nil
            guard !model.expanded else { return }
            let since = hoverSince ?? Date()
            hoverSince = since
            if Date().timeIntervalSince(since) > 0.22 {
                model.order = store.islandList.map(\.name)
                model.selected = nil
                model.expanded = true
            }
        } else {
            hoverSince = nil
            guard model.expanded, collapseWork == nil else { return }
            let work = DispatchWorkItem { [weak self] in
                MainActor.assumeIsolated {
                    self?.model.expanded = false
                    self?.collapseWork = nil
                }
            }
            collapseWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: work)
        }
    }
}
