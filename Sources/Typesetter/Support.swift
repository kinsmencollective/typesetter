#if os(macOS)
import AppKit
import ServiceManagement
import UserNotifications

/// Vaste plekken op de Mac.
enum Paths {
    static let home = FileManager.default.homeDirectoryForCurrentUser

    /// Waar Font Book fonts voor deze gebruiker installeert.
    static var fonts: URL { home.appendingPathComponent("Library/Fonts", isDirectory: true) }

    static var iCloudDrive: URL {
        home.appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs", isDirectory: true)
    }

    /// De persoonlijke bibliotheek: `iCloud Drive/Typesetter`.
    static var library: URL { iCloudDrive.appendingPathComponent("Typesetter", isDirectory: true) }

    static var support: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? home.appendingPathComponent("Library/Application Support", isDirectory: true)
        return base.appendingPathComponent("Typesetter", isDirectory: true)
    }

    static var stateFile: URL { support.appendingPathComponent("state.json") }
}

/// Vaste ID van deze Mac, bewaard naast de lokale toestand.
enum DeviceIdentity {
    static func id() -> String {
        let url = Paths.support.appendingPathComponent("device-id")
        if let data = try? Data(contentsOf: url),
           let text = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
           !text.isEmpty {
            return text
        }
        let id = UUID().uuidString
        try? FileManager.default.createDirectory(at: Paths.support, withIntermediateDirectories: true)
        try? Data(id.utf8).write(to: url, options: .atomic)
        return id
    }

    static var name: String {
        Host.current().localizedName ?? ProcessInfo.processInfo.hostName
    }
}

/// Of de app als echte `.app` draait. Vanuit Xcode via het Swift-package niet; dan
/// werken meldingen en "Starten bij inloggen" niet.
enum AppBundle {
    static var isRealApp: Bool {
        Bundle.main.bundleIdentifier != nil && Bundle.main.bundleURL.pathExtension == "app"
    }
}

/// Meldingen.
enum Notifier {
    private final class Delegate: NSObject, UNUserNotificationCenterDelegate {
        // Ook meldingen tonen als Typesetter zelf actief is.
        func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                    withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
            completionHandler([.banner, .list])
        }
    }

    private static let delegate = Delegate()

    static func setUp() {
        guard AppBundle.isRealApp else { return }
        UNUserNotificationCenter.current().delegate = delegate
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    static func post(title: String, body: String) {
        guard AppBundle.isRealApp else { return }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request) { _ in }
    }
}

/// "Starten bij inloggen".
enum LoginItem {
    static var isAvailable: Bool { AppBundle.isRealApp }

    static var isEnabled: Bool {
        guard isAvailable else { return false }
        return SMAppService.mainApp.status == .enabled
    }

    static func set(_ enabled: Bool) throws {
        guard isAvailable else { return }
        if enabled {
            try SMAppService.mainApp.register()
        } else {
            try SMAppService.mainApp.unregister()
        }
    }
}

/// Houdt een map in de gaten en meldt wanneer er iets in verandert.
final class FolderWatcher {
    private let source: DispatchSourceFileSystemObject

    init?(url: URL, onChange: @escaping @Sendable () -> Void) {
        let fd = open(url.path, O_EVTONLY)
        guard fd >= 0 else { return nil }
        source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.write, .delete, .rename, .extend],
                                                           queue: DispatchQueue.global(qos: .utility))
        source.setEventHandler(handler: onChange)
        source.setCancelHandler { close(fd) }
        source.resume()
    }

    deinit { source.cancel() }
}
#endif
