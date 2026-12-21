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

    init(record: LibraryRecord, reason: Reason, at time: Timestamp, by device: String) {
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

    /// Gelijk aan een ander manifest, afgezien van het moment van wegschrijven.
    func hasSameContent(as other: DeviceManifest) -> Bool {
        format == other.format && deviceID == other.deviceID && deviceName == other.deviceName
            && records == other.records && trash == other.trash
    }
}

/// Wat deze Mac lokaal bewaart (in Application Support).
public struct LocalState: Codable, Equatable, Sendable {
    /// Wat deze Mac over elk font heeft afgesproken met de bibliotheek.
    public var records: [String: LibraryRecord] = [:]
    /// Pad van elk font, relatief aan de Fonts-map.
    public var localPaths: [String: String] = [:]
    /// Fonts met "Niet syncen" op deze Mac.
    public var excluded: Set<String> = []
    /// Prullenbak-items die deze Mac heeft aangemaakt.
    public var trash: [TrashEntry] = []
    public var completedFirstSync = false

    public init() {}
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

    public init(key: String, displayName: String, family: String, versionString: String, fileName: String, excluded: Bool) {
        self.key = key
        self.displayName = displayName
        self.family = family
        self.versionString = versionString
        self.fileName = fileName
        self.excluded = excluded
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

public enum SyncProblem: Equatable, Sendable {
    /// Een bestand in de Fonts-map kon niet gelezen worden als font.
    case unreadableFont(fileName: String)
    /// Het bestand van een andere Mac kon niet gelezen worden (vaak: nog niet gedownload).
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
    public var trash: [TrashEntry] = []
    /// Aantal fonts in de bibliotheek.
    public var libraryCount = 0
    /// Namen van de Macs die meedoen.
    public var deviceNames: [String] = []

    public var changedThisMac: Bool { !(installed.isEmpty && replaced.isEmpty && removed.isEmpty) }

    public init() {}
}
