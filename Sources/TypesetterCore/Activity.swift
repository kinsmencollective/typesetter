import Foundation

/// Eén gebeurtenis in de Activiteit-kolom: fonts toegevoegd, gesynct, gedeeld, uit- of aangezet.
public struct ActivityEntry: Codable, Equatable, Identifiable, Sendable {
    public enum Kind: String, Codable, Sendable {
        /// Fonts toegevoegd op deze Mac (Fonts toevoegen…).
        case added
        /// Een familie van Google Fonts toegevoegd.
        case google
        /// Fonts van je andere Mac binnengekomen.
        case received
        /// Fonts naar je andere Mac gestuurd.
        case sent
        /// Fonts van deze Mac gehaald (omdat ze op je andere Mac weg zijn).
        case removed
        /// Fonts gedeeld met een team.
        case shared
        /// Fonts uit een team gehaald.
        case unshared
        case turnedOff
        case turnedOn
    }

    public var id: UUID
    public var date: Date
    public var kind: Kind
    /// Korte titel, al vertaald ("Google Sans toegevoegd").
    public var title: String
    /// Tweede regel, al vertaald ("van Google Fonts").
    public var detail: String
    /// Aantal fonts (voor het bolletje); 0 = geen bolletje.
    public var count: Int

    public init(id: UUID = UUID(), date: Date = Date(), kind: Kind, title: String, detail: String = "", count: Int = 0) {
        self.id = id
        self.date = date
        self.kind = kind
        self.title = title
        self.detail = detail
        self.count = count
    }

    /// Iets dat erbij kwam (een groen bolletje in de kolom).
    public var isAddition: Bool { [.added, .google, .received, .shared].contains(kind) }
}

/// Het logboek op deze Mac, nieuwste eerst. Bewaard als JSON; hoogstens `limit` regels.
public struct ActivityLog: Codable, Equatable, Sendable {
    public private(set) var entries: [ActivityEntry] = []
    public static let limit = 200

    public init(entries: [ActivityEntry] = []) {
        self.entries = Array(entries.sorted { $0.date > $1.date }.prefix(Self.limit))
    }

    /// Zet een gebeurtenis bovenaan. Dezelfde soort met dezelfde titel binnen `merge` seconden telt op bij de vorige
    /// (zo wordt een reeks syncs van een paar fonts één regel).
    public mutating func add(_ entry: ActivityEntry, merge: TimeInterval = 120) {
        if let first = entries.first, first.kind == entry.kind, first.title == entry.title,
           entry.date.timeIntervalSince(first.date) < merge {
            entries[0].date = entry.date
            entries[0].count += entry.count
            entries[0].detail = entry.detail
            return
        }
        entries.insert(entry, at: 0)
        if entries.count > Self.limit { entries.removeLast(entries.count - Self.limit) }
    }

    public static func load(from url: URL) -> ActivityLog {
        guard let data = try? Data(contentsOf: url) else { return ActivityLog() }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return (try? decoder.decode(ActivityLog.self, from: data)) ?? ActivityLog()
    }

    public func save(to url: URL) throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try encoder.encode(self).write(to: url, options: .atomic)
    }
}
