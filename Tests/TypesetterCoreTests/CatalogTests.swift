import XCTest
@testable import TypesetterCore

final class CatalogTests: XCTestCase {
    func testSourceFromPath() {
        let home = "/Users/bas"
        XCTAssertEqual(CatalogClassifier.source(path: "/Users/bas/Library/Fonts/Aeonik-Regular.otf", home: home), .mine)
        XCTAssertEqual(CatalogClassifier.source(path: "/Users/bas/Library/Fonts/sub/Aeonik.otf", home: home + "/"), .mine)
        XCTAssertEqual(CatalogClassifier.source(path: "/System/Library/Fonts/Helvetica.ttc", home: home), .system)
        XCTAssertEqual(CatalogClassifier.source(path: "/System/Library/Fonts/Supplemental/Didot.ttc", home: home), .system)
        XCTAssertEqual(CatalogClassifier.source(
            path: "/System/Library/AssetsV2/com_apple_MobileAsset_Font7/abc.asset/AssetData/Osaka.ttf", home: home), .system)
        XCTAssertEqual(CatalogClassifier.source(
            path: "/Users/bas/Library/Application Support/Adobe/CoreSync/plugins/livetype/.r/.12345.otf", home: home), .adobe)
        XCTAssertEqual(CatalogClassifier.source(path: "/Library/Fonts/Arial Unicode.ttf", home: home), .other)
        XCTAssertEqual(CatalogClassifier.source(path: "/Users/anna/Library/Fonts/X.otf", home: home), .other)
    }

    func testKind() {
        func kind(_ cls: UInt32, mono: Bool = false, _ name: String = "X") -> FontKind {
            CatalogClassifier.kind(symbolicTraits: (cls << 28) | (mono ? 1 << 10 : 0) | 0b11, name: name)
        }
        XCTAssertEqual(kind(1), .serif)
        XCTAssertEqual(kind(5), .serif)
        XCTAssertEqual(kind(8), .sans)
        XCTAssertEqual(kind(9), .display)
        XCTAssertEqual(kind(10), .script)
        XCTAssertEqual(kind(12), .symbol)
        XCTAssertEqual(kind(8, mono: true), .mono, "monospace gaat voor")
        // Zonder klasse: op naam.
        XCTAssertEqual(kind(0, "Adyen Mono"), .mono)
        XCTAssertEqual(kind(0, "Noto Sans"), .sans)
        XCTAssertEqual(kind(0, "Noto Serif"), .serif)
        XCTAssertEqual(kind(0, "Space Grotesk"), .sans)
        XCTAssertEqual(kind(0, "Apple Color Emoji"), .symbol)
        XCTAssertEqual(kind(0, "Aeonik"), .unknown)
    }

    private func font(_ family: String, _ style: String, source: FontSource = .system, kind: FontKind = .sans,
                      weight: Double = 0, italic: Bool = false, team: [String] = [], client: String? = nil) -> CatalogFont {
        CatalogFont(postScriptName: "\(family)-\(style)".replacingOccurrences(of: " ", with: ""), displayName: "\(family) \(style)",
                    family: family, style: style, path: "/x/\(family).otf", source: source, kind: kind,
                    weight: weight, italic: italic, teamIDs: team, client: client)
    }

    func testGroupingOrdersStylesAndPicksRegular() {
        let families = CatalogFamily.group([
            font("Zeta", "Bold", weight: 0.4), font("Zeta", "Italic", italic: true), font("Zeta", "Regular"),
            font("Zeta", "Light", weight: -0.4), font("alpha", "Regular"),
        ])
        XCTAssertEqual(families.map(\.name), ["alpha", "Zeta"])
        XCTAssertEqual(families[1].fonts.map(\.style), ["Light", "Regular", "Bold", "Italic"])
        XCTAssertEqual(families[1].representative.style, "Regular")
        let noRegular = CatalogFamily.group([font("Q", "Black", weight: 0.8), font("Q", "Black Italic", weight: 0.8, italic: true)])
        XCTAssertEqual(noRegular[0].representative.style, "Black")
    }

    func testFilters() {
        let fonts = [
            font("Helvetica", "Regular"),
            font("Didot", "Regular", kind: .serif),
            font("Aeonik", "Regular", source: .mine, team: ["t1"], client: "Bakkerij Jansen"),
            font("Brand", "Bold", source: .mine, kind: .display),
            font("Acumin", "Regular", source: .adobe),
        ]
        func names(_ filter: CatalogFilter) -> [String] { filter.apply(fonts).map(\.name) }
        XCTAssertEqual(names(CatalogFilter()).count, 5)
        XCTAssertEqual(names(CatalogFilter(scope: .source(.mine))), ["Aeonik", "Brand"])
        XCTAssertEqual(names(CatalogFilter(scope: .source(.adobe))), ["Acumin"])
        XCTAssertEqual(names(CatalogFilter(scope: .team(nil))), ["Aeonik"])
        XCTAssertEqual(names(CatalogFilter(scope: .team("t2"))), [])
        XCTAssertEqual(names(CatalogFilter(scope: .client("Bakkerij Jansen"))), ["Aeonik"])
        XCTAssertEqual(names(CatalogFilter(kind: .serif)), ["Didot"])
        XCTAssertEqual(names(CatalogFilter(search: "jansen")), ["Aeonik"], "zoeken op klant")
        XCTAssertEqual(names(CatalogFilter(scope: .source(.system), search: "did")), ["Didot"])
        XCTAssertEqual(names(CatalogFilter(scope: .collection(name: "C", members: ["family:didot", "name:Brand-Bold"]))),
                       ["Brand", "Didot"])
        XCTAssertEqual(names(CatalogFilter(scope: .collection(name: "C", members: ["face:Helvetica\tRegular"]))), ["Helvetica"])
    }
}

final class CompareAndCharacterTests: XCTestCase {
    func testCompareList() {
        var list = CompareList(["a", "b", "a"])
        XCTAssertEqual(list.ids, ["a", "b"])
        XCTAssertTrue(list.toggle("c"))
        XCTAssertTrue(list.toggle("a"))
        XCTAssertEqual(list.ids, ["b", "c"])
        for i in 0..<10 { list.toggle("x\(i)") }
        XCTAssertEqual(list.ids.count, CompareList.limit)
        XCTAssertTrue(list.isFull)
        XCTAssertFalse(list.toggle("y"), "vol: er kan niets meer bij")
        XCTAssertTrue(list.toggle("b"), "weghalen kan altijd")
        list.removeAll()
        XCTAssertTrue(list.ids.isEmpty)
    }

    func testCharacterSections() {
        let text = "Ab9!€é\u{0301} ß\u{00A0}\u{200B}あ"
        let sections = CharacterSections.group(Array(text.unicodeScalars))
        XCTAssertEqual(sections.map(\.group), [.uppercase, .lowercase, .otherLetters, .digits, .punctuation, .symbols, .marks])
        XCTAssertEqual(sections[1].scalars.map { String($0) }, ["b", "é", "ß"].map { String($0.unicodeScalars.first!) }.sorted {
            $0.unicodeScalars.first!.value < $1.unicodeScalars.first!.value })
        XCTAssertNil(CharacterSections.classify(" "), "spaties tonen we niet")
        XCTAssertEqual(CharacterSections.code("A"), "U+0041")
        XCTAssertEqual(CharacterSections.code("\u{1F600}"), "U+1F600")
        XCTAssertEqual(CharacterSections.name("é"), "Latin small letter e with acute")
    }
}
