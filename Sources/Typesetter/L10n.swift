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

    /// "A", "A en B", "A, B en C".
    static func list(_ items: [String]) -> String {
        guard let last = items.last else { return "" }
        guard items.count > 1 else { return last }
        return items.dropLast().joined(separator: ", ") + t(" en ", " and ") + last
    }

    static func fonts(_ n: Int) -> String { n == 1 ? "1 font" : "\(n) fonts" }

    static func relative(_ date: Date) -> String {
        if abs(date.timeIntervalSinceNow) < 60 { return t("zojuist", "just now") }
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
        case .primaryUnavailable(let name):
            return t("De gegevens van hoofd-Mac \(name) zijn nog niet binnen; je fonts blijven zoals ze zijn",
                     "Data from main Mac \(name) hasn't arrived yet; your fonts stay as they are")
        case .teamUnavailable(let name):
            return t("De map van team \(name) is niet bereikbaar", "Team \(name)'s folder can't be reached")
        case .unreadableFont(let name):
            return t("Kan \(name) niet lezen als font", "Can't read \(name) as a font")
        case .unreadableDevice:
            return t("Een andere Mac heeft een nieuwere Typesetter. Werk deze Mac bij in Instellingen.",
                     "Another Mac has a newer Typesetter. Update this Mac in Settings.")
        case .checksumMismatch(let name):
            return t("\(name) komt nog binnen uit iCloud", "\(name) is still arriving from iCloud")
        case .fileError(let name, let message):
            return t("Probleem met \(name): \(message)", "Problem with \(name): \(message)")
        }
    }

    static func describe(_ error: Error) -> String {
        if let e = error as? SyncError {
            switch e {
            case .fontsFolderLooksEmpty:
                return t("Je Fonts-map lijkt ineens leeg. Uit voorzorg is er niets gesynct.",
                         "Your Fonts folder suddenly looks empty. To be safe, nothing was synced.")
            case .primaryUnavailable(let name):
                return t("De gegevens van hoofd-Mac \(name) zijn nog niet op deze Mac. Probeer het zo nog eens.",
                         "Data from main Mac \(name) isn't on this Mac yet. Try again shortly.")
            }
        }
        if let e = error as? TeamError {
            switch e {
            case .notATeamFolder:
                return t("Deze map is geen teambibliotheek.", "This folder isn't a team library.")
            case .isPersonalLibrary:
                return t("Deze map kan geen teammap zijn. Kies een nieuwe map, bijvoorbeeld Typesetter/Studio, maar niet de Typesetter-map zelf of de mappen Fonts en Devices daarin.",
                         "This folder can't be a team folder. Choose a new folder, for example Typesetter/Studio, but not the Typesetter folder itself or the Fonts and Devices folders inside it.")
            case .alreadyMember(let name):
                return t("Je bent al lid van \(name).", "You're already a member of \(name).")
            case .differentTeam(let name):
                return t("Deze map hoort bij een ander team (\(name)). Kies de map van dit team.",
                         "This folder belongs to another team (\(name)). Choose this team's folder.")
            case .unknownTeam:
                return t("Dit team bestaat niet meer op deze Mac.", "This team no longer exists on this Mac.")
            case .unavailable(let name):
                return t("De map van \(name) is niet bereikbaar. Is hij nog met je gedeeld?",
                         "\(name)'s folder can't be reached. Is it still shared with you?")
            case .readOnly(let name):
                return t("Je mag in \(name) alleen kijken, niet wijzigen. Vraag de eigenaar van de map om schrijfrechten.",
                         "You can only view \(name), not change it. Ask the folder's owner for write access.")
            case .fileNotAvailable(let name):
                return t("\(name) staat nog niet op deze Mac; iCloud is hem nog aan het ophalen. Probeer het zo nog eens.",
                         "\(name) isn't on this Mac yet; iCloud is still fetching it. Try again shortly.")
            }
        }
        return error.localizedDescription
    }

    /// Korte samenvatting voor een melding, of nil als er op deze Mac niets veranderde.
    static func summary(_ r: SyncReport) -> String? {
        var parts: [String] = []
        if !r.installed.isEmpty { parts.append(t("\(fonts(r.installed.count)) geïnstalleerd", "\(fonts(r.installed.count)) installed")) }
        if !r.replaced.isEmpty { parts.append(t("\(fonts(r.replaced.count)) bijgewerkt", "\(fonts(r.replaced.count)) updated")) }
        if !r.removed.isEmpty { parts.append(t("\(fonts(r.removed.count)) verwijderd", "\(fonts(r.removed.count)) removed")) }
        if !r.collectionsChanged.isEmpty {
            parts.append(r.collectionsChanged.count == 1
                         ? t("collectie \(r.collectionsChanged[0]) bijgewerkt", "collection \(r.collectionsChanged[0]) updated")
                         : t("\(r.collectionsChanged.count) collecties bijgewerkt", "\(r.collectionsChanged.count) collections updated"))
        }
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
