import Foundation

/// Waar een font op deze Mac vandaan komt.
public enum FontSource: String, CaseIterable, Sendable {
    /// In je eigen Fonts-map (~/Library/Fonts): die beheert Typesetter.
    case mine
    /// Van Apple, met macOS meegeleverd of later door macOS gedownload.
    case system
    /// Geactiveerd via Adobe Creative Cloud.
    case adobe
    /// Alles daarbuiten, bijvoorbeeld /Library/Fonts of fonts van andere programma's.
    case other
}

/// Soort letter, voor het filter.
public enum FontKind: String, CaseIterable, Sendable {
    case serif, sans, mono, script, display, symbol, unknown
}

/// Eén font zoals het in het overzicht staat: elk actief font op deze Mac.
public struct CatalogFont: Identifiable, Hashable, Sendable {
    public var id: String { postScriptName + "|" + path }
    public var postScriptName: String
    public var displayName: String
    public var family: String
    public var style: String
    public var path: String
    public var source: FontSource
    public var kind: FontKind
    /// Gewicht volgens macOS (-1 … 1), om stijlen op volgorde te zetten.
    public var weight: Double
    public var italic: Bool
    public var variable: Bool
    /// Teams die dit font leveren, en de klant in dat team.
    public var teamIDs: [String]
    public var client: String?

    public init(postScriptName: String, displayName: String, family: String, style: String, path: String,
                source: FontSource, kind: FontKind, weight: Double = 0, italic: Bool = false, variable: Bool = false,
                teamIDs: [String] = [], client: String? = nil) {
        self.postScriptName = postScriptName
        self.displayName = displayName
        self.family = family
        self.style = style
        self.path = path
        self.source = source
        self.kind = kind
        self.weight = weight
        self.italic = italic
        self.variable = variable
        self.teamIDs = teamIDs
        self.client = client
    }
}

/// Een familie in het overzicht.
public struct CatalogFamily: Identifiable, Hashable, Sendable {
    public var id: String { name }
    public var name: String
    /// Stijlen van licht naar zwaar, recht vóór cursief.
    public var fonts: [CatalogFont]

    /// De stijl die de familie het best laat zien: Regular, anders het eerste rechte, anders het eerste.
    public var representative: CatalogFont {
        func style(_ f: CatalogFont) -> String { f.style.lowercased() }
        return fonts.first { ["regular", "roman", "book", "normal", "plain"].contains(style($0)) }
            ?? fonts.first { !$0.italic && abs($0.weight) < 0.1 }
            ?? fonts.first { !$0.italic }
            ?? fonts[0]
    }

    /// Bronnen in deze familie (meestal één).
    public var sources: [FontSource] {
        FontSource.allCases.filter { source in fonts.contains { $0.source == source } }
    }

    public static func group(_ fonts: [CatalogFont]) -> [CatalogFamily] {
        Dictionary(grouping: fonts, by: \.family)
            .map { name, fonts in
                CatalogFamily(name: name, fonts: fonts.sorted { a, b in
                    if a.italic != b.italic { return !a.italic }
                    if a.weight != b.weight { return a.weight < b.weight }
                    return a.style.localizedStandardCompare(b.style) == .orderedAscending
                })
            }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
}

/// Wat er in het overzicht getoond wordt.
public struct CatalogFilter: Equatable, Sendable {
    public enum Scope: Hashable, Sendable {
        case all
        case source(FontSource)
        /// Fonts uit een team (`nil`: uit welk team dan ook).
        case team(String?)
        /// Fonts van een klant in een team.
        case client(String)
        /// Leden van een Font Book-collectie (zoals Typesetter ze opslaat: "family:…", "name:…", "face:…").
        case collection(name: String, members: [String])
    }

    public var scope: Scope = .all
    public var kind: FontKind?
    public var search = ""

    public init(scope: Scope = .all, kind: FontKind? = nil, search: String = "") {
        self.scope = scope
        self.kind = kind
        self.search = search
    }

    public func matches(_ font: CatalogFont) -> Bool {
        switch scope {
        case .all: break
        case .source(let source): guard font.source == source else { return false }
        case .team(let id): guard id.map(font.teamIDs.contains) ?? !font.teamIDs.isEmpty else { return false }
        case .client(let name): guard font.client == name else { return false }
        case .collection(_, let members): guard Self.isMember(font, of: members) else { return false }
        }
        if let kind, font.kind != kind { return false }
        let query = search.trimmingCharacters(in: .whitespaces)
        if !query.isEmpty {
            let haystack = [font.displayName, font.family, font.postScriptName, font.client ?? ""]
            guard haystack.contains(where: { $0.localizedCaseInsensitiveContains(query) }) else { return false }
        }
        return true
    }

    public func apply(_ fonts: [CatalogFont]) -> [CatalogFamily] {
        CatalogFamily.group(fonts.filter(matches))
    }

    static func isMember(_ font: CatalogFont, of members: [String]) -> Bool {
        members.contains { member in
            if member.hasPrefix("name:") { return font.postScriptName == member.dropFirst(5) }
            if member.hasPrefix("family:") {
                return font.family.caseInsensitiveCompare(String(member.dropFirst(7))) == .orderedSame
            }
            if member.hasPrefix("face:") {
                let parts = member.dropFirst(5).split(separator: "\t", maxSplits: 1).map(String.init)
                return parts.count == 2
                    && font.family.caseInsensitiveCompare(parts[0]) == .orderedSame
                    && font.style.caseInsensitiveCompare(parts[1]) == .orderedSame
            }
            return false
        }
    }
}

/// Herkent bron en soort van een font.
public enum CatalogClassifier {
    /// Bron aan de hand van waar het bestand staat.
    public static func source(path: String, home: String) -> FontSource {
        let home = home.hasSuffix("/") ? String(home.dropLast()) : home
        if path.hasPrefix(home + "/Library/Fonts/") { return .mine }
        if path.contains("/Adobe/CoreSync/") || path.contains("/livetype/") || path.contains("/Adobe/UXP/") { return .adobe }
        if path.hasPrefix("/System/Library/Fonts/") || path.hasPrefix("/System/Library/AssetsV2/")
            || path.hasPrefix("/System/Library/Assets/") || path.hasPrefix("/Library/Apple/") {
            return .system
        }
        return .other
    }

    /// Soort aan de hand van de stijlklasse die macOS uit het font leest (bovenste 4 bits van de
    /// symbolische eigenschappen), of anders de naam.
    public static func kind(symbolicTraits: UInt32, name: String) -> FontKind {
        let monospace: UInt32 = 1 << 10
        if symbolicTraits & monospace != 0 { return .mono }
        switch symbolicTraits >> 28 {
        case 1, 2, 3, 4, 5, 7: return .serif
        case 8: return .sans
        case 9: return .display
        case 10: return .script
        case 12: return .symbol
        default: break
        }
        let n = name.lowercased()
        if ["mono", "code", "courier", "menlo", "consol"].contains(where: n.contains) { return .mono }
        if ["emoji", "symbol", "dings", "icons", "pi "].contains(where: n.contains) { return .symbol }
        if ["script", "hand", "brush"].contains(where: n.contains) { return .script }
        if n.contains("sans") || n.contains("grotesk") || n.contains("grotesque") || n.contains("gothic") { return .sans }
        if n.contains("serif") || n.contains("antiqua") || n.contains("garamond") || n.contains("caslon") { return .serif }
        if n.contains("display") || n.contains("poster") { return .display }
        return .unknown
    }
}
