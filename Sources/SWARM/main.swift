import AppKit
import SwiftUI

// Headless QA: `SWARM --snapshot out.png` renders the window with real data to a PNG and quits.
// It never creates a window or takes focus.
let args = CommandLine.arguments
if args.contains("--island-preview") {
    // QA: shows the open island for 5 s in the bottom-left corner (glass needs a real window), prints its id.
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    Task { @MainActor in
        let store = Store()
        await store.refresh(); store.liveTick()
        let m = IslandModel()
        if let sc = NSScreen.screens.first(where: { $0.safeAreaInsets.top > 0 }) { m.notch = NotchMetrics.of(sc) }
        m.expanded = true
        m.order = store.islandList.map(\.name)
        let size = NSSize(width: m.expandedSize.width + 60, height: m.expandedSize.height + 40)
        let origin = NSScreen.main.map { NSPoint(x: $0.visibleFrame.minX + 10, y: $0.visibleFrame.minY + 10) } ?? .zero
        let w = IslandPanel(contentRect: NSRect(origin: origin, size: size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        w.isOpaque = false; w.backgroundColor = .clear; w.hasShadow = false; w.level = .floating
        if args.contains("light") { w.appearance = NSAppearance(named: .aqua) }
        w.contentView = NSHostingView(rootView: IslandView(still: true).environment(store).environment(m))
        w.orderFrontRegardless()
        print(w.windowNumber); fflush(stdout)
        try? await Task.sleep(for: .seconds(5))
        exit(0)
    }
    app.run()
} else if let i = args.firstIndex(of: "--settings-window") {
    // QA: `SWARM --settings-window dark|light` parks the real Settings window off-screen, prints its id, waits 8 s.
    let dark = i + 1 < args.count ? args[i + 1] != "light" : true
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    Task { @MainActor in
        let store = Store()
        await store.refresh()
        print(SettingsWindow.showOffscreen(store, dark: dark)); fflush(stdout)
        try? await Task.sleep(for: .seconds(8))
        exit(0)
    }
    app.run()
} else if let i = args.firstIndex(of: "--snapshot"), i + 1 < args.count {
    let path = args[i + 1]
    let app = NSApplication.shared
    app.setActivationPolicy(.prohibited)
    Task { @MainActor in
        let store = Store()
        await store.refresh(); store.liveTick()
        @MainActor func save<V: View>(_ v: V, _ to: String) {
            let r = ImageRenderer(content: v)
            r.scale = 2
            if let img = r.nsImage, let tiff = img.tiffRepresentation,
               let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
                try? png.write(to: URL(fileURLWithPath: to))
            }
        }
        save(HearthView(still: true).environment(store).frame(width: 1240, height: 860), path)
        // Settings uses real AppKit controls (switches, pop-ups, segmented), which ImageRenderer can't draw,
        // so it renders through an offscreen window that is never shown.
        for (name, look) in [("-settings.png", NSAppearance.Name.darkAqua), ("-settings-light.png", .aqua),
                             ("-welcome.png", .darkAqua), ("-welcome-light.png", .aqua)] {
            let root: AnyView = name.contains("welcome")
                ? AnyView(WelcomeView(done: {}, still: true).environment(store))
                : AnyView(SettingsView(still: true).environment(store).frame(width: 860))
            let host = NSHostingView(rootView: root)
            let size = host.fittingSize
            host.frame = CGRect(origin: .zero, size: size)
            let w = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
            w.appearance = NSAppearance(named: look)
            w.contentView = host
            host.layoutSubtreeIfNeeded()
            try? await Task.sleep(for: .milliseconds(400))
            if let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
                host.cacheDisplay(in: host.bounds, to: rep)
                try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path.replacingOccurrences(of: ".png", with: name)))
            }
        }
        // The island, collapsed and expanded, on a fake menu bar strip.
        for (i, expanded) in [false, true, false, false].enumerated() where i != 2 {
            let m = IslandModel()
            if let s = NSScreen.screens.first(where: { $0.safeAreaInsets.top > 0 }) { m.notch = NotchMetrics.of(s) }
            m.expanded = expanded
            if i == 3 { m.notch = NotchMetrics(width: 120, height: 25, hasNotch: false) }
            let v = ZStack(alignment: .top) {
                LinearGradient(colors: [Color(red: 0.2, green: 0.3, blue: 0.5), Color(red: 0.5, green: 0.35, blue: 0.5)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                Rectangle().fill(.ultraThinMaterial).frame(height: i == 3 ? 25 : m.notch.height)
                IslandView(still: true).environment(store).environment(m)
            }.frame(width: 1000, height: 430)
            save(v, path.replacingOccurrences(of: ".png", with: i == 3 ? "-island-external.png" : i == 2 ? "-island-peek.png" : expanded ? "-island-open.png" : "-island.png"))
        }
        exit(0)
    }
    app.run()
} else {
    SwarmApp.main()
}
