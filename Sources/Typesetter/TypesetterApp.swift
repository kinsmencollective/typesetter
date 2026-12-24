#if os(macOS)
import AppKit
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let coordinator = SyncCoordinator()
    let updater = Updater()

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Alleen in de menubalk, geen icoon in het Dock.
        NSApp.setActivationPolicy(.accessory)
        if let look = ProcessInfo.processInfo.environment["TYPESETTER_APPEARANCE"], let value = AppAppearance(rawValue: look) {
            AppAppearance.apply(value, remember: false)
        } else {
            AppAppearance.apply()
        }
        if ProcessInfo.processInfo.environment["TYPESETTER_DEMO"] == "1" {
            showDemoWindow()
        } else {
            coordinator.start()
        }
        if ProcessInfo.processInfo.environment["TYPESETTER_LIBRARY"] == "1" {
            LibraryWindow.shared.show(coordinator: coordinator)
        }
    }

    /// Alleen voor de automatische test: het menu met voorbeelddata in een gewoon venster,
    /// zodat er een schermafbeelding van gemaakt kan worden.
    private var demoWindow: NSWindow?

    private func showDemoWindow() {
        coordinator.loadDemo()
        let host = NSHostingController(rootView: MenuContentView().environmentObject(coordinator).environmentObject(updater))
        host.sizingOptions = .preferredContentSize
        let window = NSWindow(contentViewController: host)
        window.title = "Typesetter"
        if ProcessInfo.processInfo.environment["TYPESETTER_DEMO_DARK"] == "1" {
            window.appearance = NSAppearance(named: .darkAqua)
        }
        window.isReleasedWhenClosed = false
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate()
        demoWindow = window
    }
}

@main
struct TypesetterApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        MenuBarExtra {
            MenuContentView()
                .environmentObject(appDelegate.coordinator)
                .environmentObject(appDelegate.updater)
        } label: {
            MenuBarIcon()
                .environmentObject(appDelegate.coordinator)
        }
        .menuBarExtraStyle(.window)
    }
}

struct MenuBarIcon: View {
    @EnvironmentObject private var coordinator: SyncCoordinator

    var body: some View {
        Image(systemName: coordinator.menuBarSymbol)
            .accessibilityLabel("Typesetter")
    }
}

/// Venster met het overzicht van de eerste sync.
@MainActor
final class FirstSyncWindow {
    private var window: NSWindow?

    func show(coordinator: SyncCoordinator) {
        if window == nil {
            let host = NSHostingController(rootView: FirstSyncView().environmentObject(coordinator))
            host.sizingOptions = .preferredContentSize
            let w = NSWindow(contentViewController: host)
            w.title = L10n.t("Typesetter – eerste sync", "Typesetter – first sync")
            w.styleMask = [.titled, .closable]
            w.isReleasedWhenClosed = false
            w.center()
            window = w
        }
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
    }

    func close() {
        window?.close()
    }
}
#endif
