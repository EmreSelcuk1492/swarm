import SwiftUI
import AppKit
import ServiceManagement

struct SwarmApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        Window("SWARM", id: "hearth") {
            HearthView()
                .environment(delegate.store)
                .frame(minWidth: 900, minHeight: 600)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1240, height: 820)
        .defaultLaunchBehavior(.suppressed)   // the island is the app; the full window opens on demand

        MenuBarExtra {
            MenuBarPanel().environment(delegate.store)
        } label: {
            let n = delegate.store.menuBarCount
            Image(systemName: n > 0 ? "ant" : "ant.fill")
            if n > 0 { Text("\(n)") }
        }
        .menuBarExtraStyle(.window)
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let store = Store()
    private var islands: IslandHub?

    func applicationDidFinishLaunching(_ note: Notification) {
        NSApp.setActivationPolicy(.accessory)   // no Dock icon: it lives on the notch and in the menu bar
        islands = IslandHub(store: store)
        // Always visible: start at login (once; the user can remove it in System Settings → Login Items).
        if !UserDefaults.standard.bool(forKey: "loginItemOffered"), Bundle.main.bundlePath.hasPrefix("/Applications") {
            try? SMAppService.mainApp.register()
            UserDefaults.standard.set(true, forKey: "loginItemOffered")
        }
        WelcomeWindow.showIfFirstRun(store)
        store.requestNotifications()
        Task {
            await store.refresh()
            // Rescan every 10 minutes; local scans are cheap and GitHub is one GraphQL call per account.
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(600))
                await store.refresh()
            }
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}
