import XCTest
@testable import TypesetterCore

final class GoogleFontsTests: XCTestCase {
    private let json = """
    {"generated":"2026-12-26T00:00:00Z","base":"https://fonts.gstatic.com/s/","families":[
      {"n":"Inter","c":"sans-serif","v":"v18","p":1,"d":40,"l":"OFL","m":"inter/v18/menu.ttf","a":["opsz","wght"],
       "s":[{"k":"700italic","u":"inter/v18/bi.ttf"},{"k":"regular","u":"inter/v18/r.ttf"},{"k":"italic","u":"inter/v18/i.ttf"},{"k":"100","u":"inter/v18/t.ttf"}]},
      {"n":"Roboto","c":"sans-serif","p":0,"d":90,"s":[{"k":"regular","u":"https://example.com/roboto.ttf"}]},
      {"n":"Playfair Display","c":"serif","p":5,"d":3,"s":[{"k":"900","u":"pf/black.ttf"}]},
      {"n":"Caveat","c":"handwriting","s":[]}
    ]}
    """

    func testDecodesShortKeysAndDefaults() throws {
        let catalog = try GoogleFontsCatalog.decode(Data(json.utf8))
        XCTAssertEqual(catalog.families.count, 4)
        let inter = catalog.families[0]
        XCTAssertEqual(inter.name, "Inter")
        XCTAssertEqual(inter.kind, .sansSerif)
        XCTAssertEqual(inter.license, "OFL")
        XCTAssertEqual(inter.axes, ["opsz", "wght"])
        XCTAssertEqual(catalog.url(inter.menu!)?.absoluteString, "https://fonts.gstatic.com/s/inter/v18/menu.ttf")
        XCTAssertEqual(catalog.url("https://example.com/roboto.ttf")?.absoluteString, "https://example.com/roboto.ttf")
        let caveat = catalog.families[3]
        XCTAssertEqual(caveat.popularity, Int.max)
        XCTAssertNil(caveat.previewStyle)
    }

    func testStyleNamesAndFiles() throws {
        let inter = try GoogleFontsCatalog.decode(Data(json.utf8)).families[0]
        XCTAssertEqual(inter.sortedStyles.map(\.styleName), ["Thin", "Regular", "Italic", "Bold Italic"])
        XCTAssertEqual(inter.previewStyle?.variant, "regular")
        XCTAssertEqual(GoogleStyle(variant: "700italic", path: "x/y.ttf").fileName(family: "Playfair Display"),
                       "PlayfairDisplay-BoldItalic.ttf")
        XCTAssertEqual(GoogleStyle(variant: "regular", path: "x/y.ttf?v=2").fileName(family: "Inter"), "Inter-Regular.ttf")
    }

    func testQuerySearchCategoryAndSort() throws {
        let families = try GoogleFontsCatalog.decode(Data(json.utf8)).families
        XCTAssertEqual(GoogleFontsQuery().apply(families).map(\.name), ["Roboto", "Inter", "Playfair Display", "Caveat"])
        XCTAssertEqual(GoogleFontsQuery(sort: .newest).apply(families).map(\.name), ["Playfair Display", "Inter", "Roboto", "Caveat"])
        XCTAssertEqual(GoogleFontsQuery(sort: .name).apply(families).map(\.name), ["Caveat", "Inter", "Playfair Display", "Roboto"])
        XCTAssertEqual(GoogleFontsQuery(category: .serif).apply(families).map(\.name), ["Playfair Display"])
        XCTAssertEqual(GoogleFontsQuery(search: "play DISP").apply(families).map(\.name), ["Playfair Display"])
        XCTAssertEqual(GoogleFontsQuery(search: "zzz").apply(families), [])
    }
}
