import Foundation

/// Tijdstip in hele milliseconden sinds 1970. Precies en zonder afrondingsfouten in JSON,
/// zodat we kunnen zien of er echt iets veranderd is.
public struct Timestamp: Codable, Comparable, Hashable, Sendable {
    public var milliseconds: Int64

    public init(milliseconds: Int64) { self.milliseconds = milliseconds }
    public init(_ date: Date) { milliseconds = Int64((date.timeIntervalSince1970 * 1000).rounded()) }

    public static func now() -> Timestamp { Timestamp(Date()) }
    public var date: Date { Date(timeIntervalSince1970: Double(milliseconds) / 1000) }

    public func adding(seconds: TimeInterval) -> Timestamp {
        Timestamp(milliseconds: milliseconds + Int64(seconds * 1000))
    }

    public static func < (a: Timestamp, b: Timestamp) -> Bool { a.milliseconds < b.milliseconds }

    public init(from decoder: Decoder) throws {
        milliseconds = try decoder.singleValueContainer().decode(Int64.self)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        try c.encode(milliseconds)
    }
}

/// Wat één Mac weet over één font in de bibliotheek.
public struct LibraryRecord: Codable, Equatable, Sendable {
    /// PostScript-naam (of namen, bij een collectiebestand).
    public var key: String
    /// `true`: hoort geïnstalleerd te zijn. `false`: is verwijderd (tombstone).
    public var present: Bool
    public var sha256: String
    /// Oorspronkelijke bestandsnaam, gebruikt bij installeren.
    public var fileName: String
    public var version: Double
    public var versionString: String
    public var family: String
    public var displayName: String
    public var changedAt: Timestamp
    /// Naam van de Mac die deze wijziging deed.
    public var changedBy: String
    /// Klant waar dit font bij hoort (alleen in teams). Ontbreekt bij oudere versies.
    public var client: String?

    /// Naam van het bestand in de iCloud-map: inhoud-hash plus bestandsnaam.
    public var storedName: String { LibraryRecord.storedName(sha256: sha256, fileName: fileName) }

    public static func storedName(sha256: String, fileName: String) -> String {
        "\(sha256.prefix(16))-\(fileName)"
    }
}

public struct TrashEntry: Codable, Equatable, Identifiable, Sendable {
    public enum Reason: String, Codable, Sendable {
        /// Font is verwijderd.
        case deleted
        /// Font is vervangen door een nieuwere versie.
        case replaced
    }

    public var id: String { storedName }
    public var key: String
    public var storedName: String
    public var sha256: String
    public var fileName: String
    public var displayName: String
    public var family: String
    public var version: Double
    public var versionString: String
    public var reason: Reason
    public var removedAt: Timestamp
    public var removedBy: String
    /// ID van het team waar het font uit gehaald is; `nil` voor je persoonlijke bibliotheek.
    public var library: String?

    init(record: LibraryRecord, reason: Reason, at time: Timestamp, by device: String, library: String? = nil) {
        key = record.key
        storedName = record.storedName
        sha256 = record.sha256
        fileName = record.fileName
        displayName = record.displayName
        family = record.family
        version = record.version
        versionString = record.versionString
        self.reason = reason
        removedAt = time
        removedBy = device
        self.library = library
    }
}

/// Het bestand dat elke Mac in `Devices/` zet. Elke Mac schrijft alleen zijn eigen bestand,
/// zodat iCloud nooit twee schrijvers op hetzelfde bestand heeft.
public struct DeviceManifest: Codable, Equatable, Sendable {
    public static let currentFormat = 1

    public var format: Int
    public var deviceID: String
    public var deviceName: String
    public var updatedAt: Timestamp
    public var records: [String: LibraryRecord]
    public var trash: [TrashEntry]
    /// Font Book-collecties (alleen in de persoonlijke bibliotheek). Ontbreekt bij oudere versies.
    public var collections: [String: CollectionRecord]?
    /// De sync-modus zoals deze Mac hem kent. Ontbreekt bij oudere versies.
    public var mode: SyncMode?

    /// Gelijk aan een ander manifest, afgezien van het moment van wegschrijven.
    func hasSameContent(as other: DeviceManifest) -> Bool {
        format == other.format && deviceID == other.deviceID && deviceName == other.deviceName
            && records == other.records && trash == other.trash
            && (collections ?? [:]) == (other.collections ?? [:]) && mode == other.mode
    }
}

/// Een Font Book-collectie zoals een Mac hem kent.
public struct CollectionRecord: Codable, Equatable, Sendable {
    public var name: String
    /// Leden, gesorteerd: "name:<PostScript-naam>" voor één font, "family:<familie>" voor een hele familie,
    /// "face:<familie>\t<stijl>" voor één stijl uit een familie.
    public var members: [String]
    public var present: Bool
    public var changedAt: Timestamp
    public var changedBy: String

    public init(name: String, members: [String], present: Bool, changedAt: Timestamp, changedBy: String) {
        self.name = name
        self.members = members.sorted()
        self.present = present
        self.changedAt = changedAt
        self.changedBy = changedBy
    }
}

/// Samenvoegen (alles overal) of één hoofd-Mac die de rest volgt.
public struct SyncMode: Codable, Equatable, Sendable {
    public enum Kind: String, Codable, Sendable {
        case merge
        case primary
    }

    public var kind: Kind
    /// De hoofd-Mac, bij `primary`.
    public var primaryDeviceID: String?
    public var primaryName: String?
    public var changedAt: Timestamp
    public var changedBy: String

    public init(kind: Kind, primaryDeviceID: String? = nil, primaryName: String? = nil, changedAt: Timestamp, changedBy: String) {
        self.kind = kind
        self.primaryDeviceID = primaryDeviceID
        self.primaryName = primaryName
        self.changedAt = changedAt
        self.changedBy = changedBy
    }
}

/// Een team waar deze Mac lid van is.
public struct TeamMembership: Codable, Equatable, Sendable {
    public var teamID: String
    public var name: String
    /// Pad naar de gedeelde map (in iCloud Drive).
    public var path: String

    public var url: URL { URL(fileURLWithPath: path, isDirectory: true) }
}

/// `team.json` in de gedeelde map: maakt een gewone map tot teambibliotheek.
public struct TeamDescriptor: Codable, Equatable, Sendable {
    public static let fileName = "team.json"
    public var format: Int
    public var teamID: String
    public var name: String
    public var createdAt: Timestamp
    public var createdBy: String
}

/// Wat deze Mac lokaal bewaart (in Application Support).
public struct LocalState: Codable, Equatable, Sendable {
    /// Wat deze Mac over elk font heeft afgesproken met de persoonlijke bibliotheek.
    public var records: [String: LibraryRecord] = [:]
    /// Pad van elk font, relatief aan de Fonts-map.
    public var localPaths: [String: String] = [:]
    /// Fonts met "Niet syncen" op deze Mac.
    public var excluded: Set<String> = []
    /// Prullenbak-items die deze Mac heeft aangemaakt.
    public var trash: [TrashEntry] = []
    public var completedFirstSync = false
    /// Teams waar deze Mac lid van is.
    public var teams: [TeamMembership] = []
    /// Per team: welke fonts (sleutel → hash) dat team levert, zoals laatst gezien.
    /// Zo worden teamfonts nooit per ongeluk persoonlijke fonts, ook niet als de teammap even weg is.
    public var teamKeys: [String: [String: String]] = [:]
    /// Font Book-collecties zoals deze Mac ze laatst heeft afgesproken.
    public var collections: [String: CollectionRecord] = [:]
    /// De sync-modus zoals deze Mac hem laatst kende (`nil`: samenvoegen).
    public var mode: SyncMode?
    /// Fonts die op deze Mac uit staan: sleutel → bestanden in de map met uitgezette fonts.
    public var disabled: [String: [String]] = [:]

    public init() {}

    private enum CodingKeys: String, CodingKey {
        case records, localPaths, excluded, trash, completedFirstSync, teams, teamKeys, collections, mode, disabled
    }

    // Oudere versies van dit bestand missen velden; die krijgen dan hun standaardwaarde.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        records = try c.decodeIfPresent([String: LibraryRecord].self, forKey: .records) ?? [:]
        localPaths = try c.decodeIfPresent([String: String].self, forKey: .localPaths) ?? [:]
        excluded = try c.decodeIfPresent(Set<String>.self, forKey: .excluded) ?? []
        trash = try c.decodeIfPresent([TrashEntry].self, forKey: .trash) ?? []
        completedFirstSync = try c.decodeIfPresent(Bool.self, forKey: .completedFirstSync) ?? false
        teams = try c.decodeIfPresent([TeamMembership].self, forKey: .teams) ?? []
        teamKeys = try c.decodeIfPresent([String: [String: String]].self, forKey: .teamKeys) ?? [:]
        collections = try c.decodeIfPresent([String: CollectionRecord].self, forKey: .collections) ?? [:]
        mode = try c.decodeIfPresent(SyncMode.self, forKey: .mode)
        disabled = try c.decodeIfPresent([String: [String]].self, forKey: .disabled) ?? [:]
    }
}

/// Een font op deze Mac, voor de lijst in de app.
public struct FontSummary: Identifiable, Equatable, Sendable {
    public var id: String { key }
    public var key: String
    public var displayName: String
    public var family: String
    public var versionString: String
    public var fileName: String
    public var excluded: Bool
    /// Teams die dit font leveren.
    public var teamIDs: [String]
    /// Staat in je persoonlijke bibliotheek.
    public var inPersonal: Bool
    /// Alleen op deze Mac: in de modus hoofd-Mac, een font dat de hoofd-Mac niet heeft.
    public var localOnly: Bool
    /// In de lijst van een team: de klant waar het font bij hoort.
    public var client: String?
    /// Staat op deze Mac uit (niet in de Fonts-map, dus niet in je apps).
    public var disabled: Bool
    /// Alleen bij uitgezette fonts: waar het bestand nu staat.
    public var path: String?

    public init(key: String, displayName: String, family: String, versionString: String, fileName: String,
                excluded: Bool, teamIDs: [String] = [], inPersonal: Bool = true, localOnly: Bool = false,
                client: String? = nil, disabled: Bool = false, path: String? = nil) {
        self.client = client
        self.disabled = disabled
        self.path = path
        self.key = key
        self.displayName = displayName
        self.family = family
        self.versionString = versionString
        self.fileName = fileName
        self.excluded = excluded
        self.teamIDs = teamIDs
        self.inPersonal = inPersonal
        self.localOnly = localOnly
    }
}

/// Fonts van één klant in een team, voor de lijst met klantmappen.
public struct ClientGroup: Identifiable, Equatable, Sendable {
    public var id: String { name ?? "" }
    /// `nil`: fonts zonder klant.
    public var name: String?
    public var fonts: [FontSummary]

    public init(name: String?, fonts: [FontSummary]) {
        self.name = name
        self.fonts = fonts
    }

    /// Klanten op naam, fonts zonder klant achteraan.
    public static func group(_ fonts: [FontSummary]) -> [ClientGroup] {
        var byClient: [String: [FontSummary]] = [:]
        var loose: [FontSummary] = []
        for font in fonts {
            if let client = font.client { byClient[client, default: []].append(font) } else { loose.append(font) }
        }
        var groups = byClient.keys
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
            .map { ClientGroup(name: $0, fonts: byClient[$0] ?? []) }
        if !loose.isEmpty { groups.append(ClientGroup(name: nil, fonts: loose)) }
        return groups
    }

    /// Zoeken: past de klantnaam, dan de hele klant; anders alleen de fonts waarvan naam of familie past.
    public static func filter(_ groups: [ClientGroup], search: String) -> [ClientGroup] {
        let query = search.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return groups }
        func matches(_ text: String) -> Bool { text.localizedCaseInsensitiveContains(query) }
        return groups.compactMap { group in
            if let name = group.name, matches(name) { return group }
            let fonts = group.fonts.filter { matches($0.displayName) || matches($0.family) }
            return fonts.isEmpty ? nil : ClientGroup(name: group.name, fonts: fonts)
        }
    }
}

/// Fonts van één familie, voor de gegroepeerde lijst.
public struct FontFamilyGroup: Identifiable, Equatable, Sendable {
    public var id: String { name }
    public var name: String
    public var fonts: [FontSummary]

    public var syncedCount: Int { fonts.filter { !$0.excluded }.count }

    /// Groepeert per familie, families op naam en stijlen in de volgorde zoals aangeleverd.
    public static func group(_ fonts: [FontSummary]) -> [FontFamilyGroup] {
        var order: [String] = []
        var byFamily: [String: [FontSummary]] = [:]
        for font in fonts {
            if byFamily[font.family] == nil { order.append(font.family) }
            byFamily[font.family, default: []].append(font)
        }
        return order
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
            .map { FontFamilyGroup(name: $0, fonts: byFamily[$0] ?? []) }
    }
}

/// Een team, voor de app.
public struct TeamSummary: Identifiable, Equatable, Sendable {
    public var id: String { teamID }
    public var teamID: String
    public var name: String
    public var path: String
    /// De gedeelde map is bereikbaar.
    public var available: Bool
    /// Deze Mac mag fonts toevoegen en weghalen.
    public var canWrite: Bool
    public var fonts: [FontSummary]
    /// Namen van de Macs in het team.
    public var memberNames: [String]

    public init(teamID: String, name: String, path: String, available: Bool, canWrite: Bool,
                fonts: [FontSummary], memberNames: [String]) {
        self.teamID = teamID
        self.name = name
        self.path = path
        self.available = available
        self.canWrite = canWrite
        self.fonts = fonts
        self.memberNames = memberNames
    }
}

public enum SyncProblem: Equatable, Sendable {
    /// In de modus hoofd-Mac zijn de gegevens van de hoofd-Mac (nog) niet binnen.
    case primaryUnavailable(name: String)
    /// De map van een team is niet bereikbaar (niet meer gedeeld, of nog niet binnen).
    case teamUnavailable(name: String)
    /// Een bestand in de Fonts-map kon niet gelezen worden als font.
    case unreadableFont(fileName: String)
    /// Een andere Mac gebruikt een nieuwere versie van Typesetter; zijn gegevens kunnen we niet lezen.
    case unreadableDevice(fileName: String)
    /// Een font uit de bibliotheek is gedownload maar klopt niet (nog niet volledig binnen).
    case checksumMismatch(name: String)
    /// Een bestandsfout (schijf vol, geen rechten, ...).
    case fileError(name: String, message: String)
}

public struct SyncReport: Equatable, Sendable {
    public var isFirstSync = false
    public var dryRun = false
    /// Fonts van deze Mac die naar de bibliotheek zijn gezet.
    public var uploaded: [String] = []
    /// Nieuwe fonts die op deze Mac zijn geïnstalleerd.
    public var installed: [String] = []
    /// Fonts die op deze Mac door een nieuwere versie zijn vervangen.
    public var replaced: [String] = []
    /// Fonts die van deze Mac zijn gehaald (naar de prullenbak).
    public var removed: [String] = []
    /// Fonts die nog uit iCloud moeten binnenkomen.
    public var waiting: [String] = []
    public var problems: [SyncProblem] = []

    public var localFonts: [FontSummary] = []
    /// Extra bestanden van hetzelfde font in je Fonts-map (een lagere versie of een ouder exemplaar).
    public var duplicateFiles: [DuplicateFile] = []
    public var trash: [TrashEntry] = []
    /// Aantal fonts in de bibliotheek.
    public var libraryCount = 0
    /// Namen van de Macs die meedoen.
    public var deviceNames: [String] = []
    /// Teams waar deze Mac lid van is.
    public var teams: [TeamSummary] = []
    /// Collecties die op deze Mac zijn aangemaakt, bijgewerkt of weggehaald.
    public var collectionsChanged: [String] = []
    /// Aantal gesyncte collecties.
    public var collectionCount = 0
    /// De gesyncte collecties op deze Mac: naam → leden.
    public var collections: [String: [String]] = [:]
    /// De sync-modus (`nil`: samenvoegen).
    public var mode: SyncMode?
    /// Deze Mac is de hoofd-Mac.
    public var isPrimary = false
    /// Fonts die alleen op deze Mac staan (modus hoofd-Mac, op een volgende Mac).
    public var localOnly: [String] = []

    public var changedThisMac: Bool { !(installed.isEmpty && replaced.isEmpty && removed.isEmpty) }
    /// Deze Mac volgt een hoofd-Mac.
    public var isFollower: Bool { mode?.kind == .primary && !isPrimary }

    public init() {}
}

/// Een extra bestand van een font dat ook al in een ander bestand in je Fonts-map staat.
/// De sync gebruikt het andere bestand (`keptPath`); dit kan zonder gevolgen weg.
public struct DuplicateFile: Equatable, Hashable, Sendable {
    public var key: String
    /// Pad relatief aan de Fonts-map.
    public var relativePath: String
    public var versionString: String
    public var keptPath: String
    public var keptVersionString: String

    public init(key: String, relativePath: String, versionString: String, keptPath: String, keptVersionString: String) {
        self.key = key
        self.relativePath = relativePath
        self.versionString = versionString
        self.keptPath = keptPath
        self.keptVersionString = keptVersionString
    }
}
