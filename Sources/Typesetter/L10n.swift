#if os(macOS)
import Foundation
import TypesetterCore

/// Teksten in het Nederlands of Engels, afhankelijk van de taal van macOS.
enum L10n {
    static let isDutch: Bool = {
        let first = Locale.preferredLanguages.first ?? "en"
        return first.hasPrefix("nl")
    }()

    static func t(_ nl: String, _ en: String) -> String { isDutch ? nl : en }

    static func fonts(_ n: Int) -> String { n == 1 ? "1 font" : "\(n) fonts" }

    static func relative(_ date: Date) -> String {
        let f = RelativeDateTimeFormatter()
        f.locale = Locale(identifier: isDutch ? "nl_NL" : "en_US")
        f.unitsStyle = .full
        return f.localizedString(for: date, relativeTo: Date())
    }

    static func shortDate(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: isDutch ? "nl_NL" : "en_US")
        f.dateStyle = .medium
        f.timeStyle = .short
        return f.string(from: date)
    }

    static func describe(_ problem: SyncProblem) -> String {
        switch problem {
        case .unreadableFont(let name):
            return t("Kan \(name) niet lezen als font", "Can't read \(name) as a font")
        case .unreadableDevice(let name):
            return t("Gegevens van een andere Mac (\(name)) zijn nog niet binnen", "Data from another Mac (\(name)) hasn't arrived yet")
        case .checksumMismatch(let name):
            return t("\(name) komt nog binnen uit iCloud", "\(name) is still arriving from iCloud")
        case .fileError(let name, let message):
            return t("Probleem met \(name): \(message)", "Problem with \(name): \(message)")
        }
    }

    static func describe(_ error: Error) -> String {
        if let e = error as? SyncError, e == .fontsFolderLooksEmpty {
            return t("Je Fonts-map lijkt ineens leeg. Uit voorzorg is er niets gesynct.",
                     "Your Fonts folder suddenly looks empty. To be safe, nothing was synced.")
        }
        return error.localizedDescription
    }

    /// Korte samenvatting voor een melding, of nil als er op deze Mac niets veranderde.
    static func summary(_ r: SyncReport) -> String? {
        var parts: [String] = []
        if !r.installed.isEmpty { parts.append(t("\(fonts(r.installed.count)) geïnstalleerd", "\(fonts(r.installed.count)) installed")) }
        if !r.replaced.isEmpty { parts.append(t("\(fonts(r.replaced.count)) bijgewerkt", "\(fonts(r.replaced.count)) updated")) }
        if !r.removed.isEmpty { parts.append(t("\(fonts(r.removed.count)) verwijderd", "\(fonts(r.removed.count)) removed")) }
        guard !parts.isEmpty else { return nil }
        let joined = parts.joined(separator: ", ")
        return joined.prefix(1).uppercased() + joined.dropFirst()
    }

    static func names(_ list: [String], limit: Int = 3) -> String {
        guard list.count > limit else { return list.joined(separator: ", ") }
        return list.prefix(limit).joined(separator: ", ") + t(" en \(list.count - limit) meer", " and \(list.count - limit) more")
    }
}
#endif
