import Foundation

/// De lijst van alle Google Fonts, zoals GitHub die elke week klaarzet (`google-fonts.json` bij de downloads,
/// gemaakt door `scripts/google-fonts.py` uit de Google Fonts-API). Korte sleutels houden het bestand klein.
public struct GoogleFontsCatalog: Codable, Equatable, Sendable {
    /// Wanneer de lijst gemaakt is (ISO 8601).
    public var generated: String
    /// Begin van elke bestandsnaam, meestal `https://fonts.gstatic.com/s/`.
    public var base: String
    public var families: [GoogleFamily]

    public init(generated: String, base: String, families: [GoogleFamily]) {
        self.generated = generated
        self.base = base
        self.families = families
    }

    /// Volledig adres van een bestand (paden in de lijst zijn kort; een volledig adres blijft zoals het is).
    public func url(_ path: String) -> URL? {
        URL(string: path.hasPrefix("http") ? path : base + path)
    }

    public static func decode(_ data: Data) throws -> GoogleFontsCatalog {
        try JSONDecoder().decode(GoogleFontsCatalog.self, from: data)
    }
}

public enum GoogleCategory: String, CaseIterable, Codable, Sendable {
    case sansSerif = "sans-serif"
    case serif
    case display
    case handwriting
    case monospace
}

public struct GoogleFamily: Codable, Hashable, Identifiable, Sendable {
    public var name: String
    /// `sans-serif`, `serif`, `display`, `handwriting` of `monospace`.
    public var category: String
    public var version: String
    /// Plaats op populariteit (0 = populairst).
    public var popularity: Int
    /// Plaats op datum van toevoegen (0 = nieuwst).
    public var newest: Int
    /// `OFL`, `Apache` of `UFL`, als bekend.
    public var license: String?
    /// Klein bestand met alleen de tekens van de naam, voor een snel voorbeeld.
    public var menu: String?
    /// Assen als het font ook variabel bestaat (`wght`, `wdth`, …).
    public var axes: [String]
    public var styles: [GoogleStyle]

    public var id: String { name }

    public init(name: String, category: String, version: String = "", popularity: Int = 0, newest: Int = 0,
                license: String? = nil, menu: String? = nil, axes: [String] = [], styles: [GoogleStyle]) {
        self.name = name
        self.category = category
        self.version = version
        self.popularity = popularity
        self.newest = newest
        self.license = license
        self.menu = menu
        self.axes = axes
        self.styles = styles
    }

    enum CodingKeys: String, CodingKey {
        case name = "n", category = "c", version = "v", popularity = "p", newest = "d", license = "l", menu = "m"
        case axes = "a", styles = "s"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = try c.decode(String.self, forKey: .name)
        category = try c.decodeIfPresent(String.self, forKey: .category) ?? ""
        version = try c.decodeIfPresent(String.self, forKey: .version) ?? ""
        popularity = try c.decodeIfPresent(Int.self, forKey: .popularity) ?? Int.max
        newest = try c.decodeIfPresent(Int.self, forKey: .newest) ?? Int.max
        license = try c.decodeIfPresent(String.self, forKey: .license)
        menu = try c.decodeIfPresent(String.self, forKey: .menu)
        axes = try c.decodeIfPresent([String].self, forKey: .axes) ?? []
        styles = try c.decodeIfPresent([GoogleStyle].self, forKey: .styles) ?? []
    }

    public var kind: GoogleCategory? { GoogleCategory(rawValue: category) }

    /// De stijl voor een voorbeeld: Regular, anders de eerste rechte, anders de eerste.
    public var previewStyle: GoogleStyle? {
        styles.first { $0.variant == "regular" } ?? styles.first { !$0.italic } ?? styles.first
    }

    /// Stijlen op volgorde: van dun naar zwaar, recht voor cursief.
    public var sortedStyles: [GoogleStyle] {
        styles.sorted { ($0.weight, $0.italic ? 1 : 0) < ($1.weight, $1.italic ? 1 : 0) }
    }
}

public struct GoogleStyle: Codable, Hashable, Sendable {
    /// Zoals Google het noemt: `regular`, `italic`, `700`, `700italic`.
    public var variant: String
    /// Pad of adres van het TTF-bestand.
    public var path: String

    public init(variant: String, path: String) {
        self.variant = variant
        self.path = path
    }

    enum CodingKeys: String, CodingKey { case variant = "k", path = "u" }

    public var italic: Bool { variant.hasSuffix("italic") }

    public var weight: Int {
        let digits = variant.prefix { $0.isNumber }
        return Int(digits) ?? 400
    }

    /// "Regular", "Bold Italic", "Thin", …
    public var styleName: String {
        let names = [100: "Thin", 200: "ExtraLight", 300: "Light", 400: "Regular", 500: "Medium",
                     600: "SemiBold", 700: "Bold", 800: "ExtraBold", 900: "Black"]
        let base = names[weight] ?? "\(weight)"
        if italic { return weight == 400 ? "Italic" : "\(base) Italic" }
        return base
    }

    /// Bestandsnaam bij het toevoegen, bijvoorbeeld `PlayfairDisplay-BoldItalic.ttf`.
    public func fileName(family: String) -> String {
        let clean = { (text: String) in text.filter { $0.isLetter || $0.isNumber } }
        let ext = (path.split(separator: "?").first.map(String.init) ?? path).split(separator: ".").last.map(String.init) ?? "ttf"
        return "\(clean(family))-\(clean(styleName)).\(ext.count <= 5 ? ext.lowercased() : "ttf")"
    }
}

/// Zoeken, soort en volgorde op de Google Fonts-pagina.
public struct GoogleFontsQuery: Equatable, Sendable {
    public enum Sort: String, CaseIterable, Sendable { case popular, newest, name }

    public var search = ""
    public var category: GoogleCategory?
    public var sort: Sort = .popular

    public init(search: String = "", category: GoogleCategory? = nil, sort: Sort = .popular) {
        self.search = search
        self.category = category
        self.sort = sort
    }

    public func apply(_ families: [GoogleFamily]) -> [GoogleFamily] {
        let words = search.lowercased().split(whereSeparator: \.isWhitespace).map(String.init)
        let result = families.filter { family in
            if let category, family.category != category.rawValue { return false }
            let name = family.name.lowercased()
            return words.allSatisfy { name.contains($0) }
        }
        switch sort {
        case .popular: return result.sorted { ($0.popularity, $0.name) < ($1.popularity, $1.name) }
        case .newest: return result.sorted { ($0.newest, $0.name) < ($1.newest, $1.name) }
        case .name: return result.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        }
    }
}
