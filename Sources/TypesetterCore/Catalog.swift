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
    /// Staat aan op deze Mac (`false`: uitgezet door Typesetter, alleen hier te zien).
    public var active: Bool
    /// De sleutel waarmee Typesetter het font beheert (`nil`: Typesetter beheert het niet).
    public var managedKey: String?

    public init(postScriptName: String, displayName: String, family: String, style: String, path: String,
                source: FontSource, kind: FontKind, weight: Double = 0, italic: Bool = false, variable: Bool = false,
                teamIDs: [String] = [], client: String? = nil, active: Bool = true, managedKey: String? = nil) {
        self.active = active
        self.managedKey = managedKey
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

    /// Sleutels van de stijlen die Typesetter beheert (die je aan en uit kunt zetten).
    public var managedKeys: [String] {
        fonts.compactMap(\.managedKey).reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
    }

    /// Minstens één stijl staat aan.
    public var isActive: Bool { fonts.contains(where: \.active) }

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
        /// Het overzicht met problemen: geen lijst met fonts.
        case problems
        /// Fonts die op deze Mac uit staan.
        case disabled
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
        case .problems: return false
        case .disabled: guard !font.active else { return false }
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

/// Fonts die je naast elkaar zet om te vergelijken (op volgorde van toevoegen, maximaal 8).
public struct CompareList: Equatable, Sendable {
    public static let limit = 8
    public private(set) var ids: [String] = []

    public init(_ ids: [String] = []) {
        for id in ids where !self.ids.contains(id) && self.ids.count < Self.limit { self.ids.append(id) }
    }

    public var isFull: Bool { ids.count >= Self.limit }
    public func contains(_ id: String) -> Bool { ids.contains(id) }

    /// Zet een font erbij of haalt het weg. - Returns: `false` als de lijst vol is.
    @discardableResult
    public mutating func toggle(_ id: String) -> Bool {
        if let index = ids.firstIndex(of: id) {
            ids.remove(at: index)
            return true
        }
        guard !isFull else { return false }
        ids.append(id)
        return true
    }

    public mutating func remove(_ id: String) { ids.removeAll { $0 == id } }
    public mutating func removeAll() { ids.removeAll() }
}

/// Groep in het tekenoverzicht.
public enum CharacterGroup: Int, CaseIterable, Sendable {
    case uppercase, lowercase, otherLetters, digits, punctuation, symbols, marks, other
}

public struct CharacterSection: Identifiable, Equatable, Sendable {
    public var id: Int { group.rawValue }
    public var group: CharacterGroup
    public var scalars: [Unicode.Scalar]
}

/// Deelt de tekens van een font in: hoofdletters, kleine letters, cijfers, leestekens enzovoort.
public enum CharacterSections {
    public static func group(_ scalars: [Unicode.Scalar]) -> [CharacterSection] {
        var buckets: [CharacterGroup: [Unicode.Scalar]] = [:]
        for scalar in scalars {
            guard let group = classify(scalar) else { continue }
            buckets[group, default: []].append(scalar)
        }
        return CharacterGroup.allCases.compactMap { group in
            buckets[group].map { CharacterSection(group: group, scalars: $0.sorted { $0.value < $1.value }) }
        }
    }

    /// `nil` voor spaties en onzichtbare tekens: die tonen we niet.
    public static func classify(_ scalar: Unicode.Scalar) -> CharacterGroup? {
        switch scalar.properties.generalCategory {
        case .uppercaseLetter, .titlecaseLetter: return .uppercase
        case .lowercaseLetter: return .lowercase
        case .modifierLetter, .otherLetter: return .otherLetters
        case .decimalNumber, .letterNumber, .otherNumber: return .digits
        case .connectorPunctuation, .dashPunctuation, .openPunctuation, .closePunctuation,
             .initialPunctuation, .finalPunctuation, .otherPunctuation: return .punctuation
        case .mathSymbol, .currencySymbol, .modifierSymbol, .otherSymbol: return .symbols
        case .nonspacingMark, .spacingMark, .enclosingMark: return .marks
        case .spaceSeparator, .lineSeparator, .paragraphSeparator, .control, .format, .surrogate, .unassigned: return nil
        case .privateUse: return .other
        @unknown default: return .other
        }
    }

    /// "U+00E9"
    public static func code(_ scalar: Unicode.Scalar) -> String {
        let hex = String(scalar.value, radix: 16, uppercase: true)
        return "U+" + String(repeating: "0", count: max(0, 4 - hex.count)) + hex
    }

    /// "Latin small letter e with acute"
    public static func name(_ scalar: Unicode.Scalar) -> String {
        let raw = scalar.properties.name ?? scalar.properties.nameAlias ?? ""
        guard let first = raw.first else { return "" }
        return String(first) + raw.dropFirst().lowercased()
    }
}

// MARK: - Problemen

/// Eén bestand waarin een font staat.
public struct FontFileCopy: Hashable, Sendable {
    public var postScriptName: String
    public var displayName: String
    public var family: String
    public var path: String
    public var source: FontSource
    public var version: String
    /// macOS gebruikt dit bestand als je het font kiest.
    public var active: Bool
    /// Een extra exemplaar in je Fonts-map dat zonder gevolgen weg kan (de sync gebruikt een ander).
    public var removable: Bool
    /// Ouderwets PostScript Type 1-font.
    public var type1: Bool

    public init(postScriptName: String, displayName: String, family: String, path: String, source: FontSource,
                version: String = "", active: Bool = false, removable: Bool = false, type1: Bool = false) {
        self.postScriptName = postScriptName
        self.displayName = displayName
        self.family = family
        self.path = path
        self.source = source
        self.version = version
        self.active = active
        self.removable = removable
        self.type1 = type1
    }

    public var fileName: String { (path as NSString).lastPathComponent }
}

public enum FontIssueKind: Int, CaseIterable, Sendable {
    /// Twee bestanden van hetzelfde font in je eigen Fonts-map.
    case duplicate
    /// Je eigen (of een los) exemplaar van een font dat macOS zelf al heeft.
    case shadowsSystem
    /// Zowel via Adobe Fonts als los geïnstalleerd.
    case alsoAdobe
    /// Op twee plekken geïnstalleerd, bijvoorbeeld in je Fonts-map en in /Library/Fonts.
    case installedTwice
    /// PostScript Type 1: werkt niet meer in Adobe-apps.
    case type1
    /// Kapot of geen geldig font.
    case unreadable
}

/// Eén probleem, per familie.
public struct FontIssue: Identifiable, Equatable, Sendable {
    public var id: String { "\(kind.rawValue)|\(family)" }
    public var kind: FontIssueKind
    public var family: String
    public var copies: [FontFileCopy]

    public init(kind: FontIssueKind, family: String, copies: [FontFileCopy]) {
        self.kind = kind
        self.family = family
        self.copies = copies
    }

    /// Bestanden die met één klik weg kunnen.
    public var removablePaths: [String] { copies.filter(\.removable).map(\.path) }
    /// Aantal fonts (stijlen) waar het om gaat.
    public var fontCount: Int { Set(copies.map(\.postScriptName)).count }
}

public enum FontIssueFinder {
    /// - Parameters:
    ///   - copies: alle fontbestanden die meedoen; een font dat dubbel staat komt hier meerdere keren in voor.
    ///   - duplicateFiles: extra bestanden volgens de sync (worden `removable`).
    ///   - fontsFolder: je Fonts-map (~/Library/Fonts).
    ///   - unreadable: bestandsnamen in je Fonts-map die niet te lezen zijn.
    public static func find(copies: [FontFileCopy], duplicateFiles: [DuplicateFile], fontsFolder: String,
                            unreadable: [String] = []) -> [FontIssue] {
        let folder = fontsFolder.hasSuffix("/") ? fontsFolder : fontsFolder + "/"
        let removable = Set(duplicateFiles.map { folder + $0.relativePath })
        var unique: [String: FontFileCopy] = [:]
        for var copy in copies {
            if removable.contains(copy.path) { copy.removable = true }
            let id = copy.postScriptName + "|" + copy.path
            if let existing = unique[id] { copy.active = copy.active || existing.active }
            unique[id] = copy
        }

        var issues: [String: FontIssue] = [:]
        func add(_ kind: FontIssueKind, _ family: String, _ copies: [FontFileCopy]) {
            let id = "\(kind.rawValue)|\(family)"
            issues[id, default: FontIssue(kind: kind, family: family, copies: [])].copies += copies
        }

        for (_, group) in Dictionary(grouping: unique.values, by: \.postScriptName) {
            let family = group[0].family
            let type1 = group.filter { $0.type1 && $0.source != .system }
            if !type1.isEmpty { add(.type1, family, type1) }
            guard Set(group.map(\.path)).count > 1 else { continue }
            let sources = Set(group.map(\.source))
            if sources == [.system] || sources == [.adobe] { continue }
            let kind: FontIssueKind
            if sources.contains(.system) { kind = .shadowsSystem }
            else if sources.contains(.adobe) { kind = .alsoAdobe }
            else if sources == [.mine] { kind = .duplicate }
            else { kind = .installedTwice }
            add(kind, family, group)
        }
        if !unreadable.isEmpty {
            add(.unreadable, "", unreadable.sorted().map {
                FontFileCopy(postScriptName: $0, displayName: $0, family: "", path: folder + $0, source: .mine)
            })
        }

        return issues.values.map { issue in
            var issue = issue
            issue.copies.sort { a, b in
                if a.postScriptName != b.postScriptName {
                    return a.postScriptName.localizedStandardCompare(b.postScriptName) == .orderedAscending
                }
                if a.active != b.active { return a.active }
                return a.path < b.path
            }
            return issue
        }
        .sorted { a, b in
            a.kind != b.kind ? a.kind.rawValue < b.kind.rawValue
                : a.family.localizedStandardCompare(b.family) == .orderedAscending
        }
    }
}
