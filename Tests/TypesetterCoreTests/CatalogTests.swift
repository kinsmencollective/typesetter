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

final class FontIssueTests: XCTestCase {
    let folder = "/Users/bas/Library/Fonts"

    private func copy(_ ps: String, _ path: String, _ source: FontSource, family: String = "Aeonik",
                      active: Bool = false, type1: Bool = false) -> FontFileCopy {
        FontFileCopy(postScriptName: ps, displayName: ps, family: family, path: path, source: source,
                     version: "1.0", active: active, type1: type1)
    }

    func testFindsAndClassifiesProblems() {
        let copies = [
            // Twee keer in je eigen map: de extra is op te ruimen.
            copy("Aeonik-Regular", "\(folder)/Aeonik-Regular.otf", .mine, active: true),
            copy("Aeonik-Regular", "\(folder)/Aeonik-Regular 2.otf", .mine),
            copy("Aeonik-Bold", "\(folder)/Aeonik-Bold.otf", .mine, active: true),
            copy("Aeonik-Bold", "\(folder)/old/Aeonik-Bold.otf", .mine),
            // Een eigen Helvetica naast die van Apple.
            copy("Helvetica", "/System/Library/Fonts/Helvetica.ttc", .system, family: "Helvetica", active: true),
            copy("Helvetica", "\(folder)/Helvetica.ttf", .mine, family: "Helvetica"),
            // Adobe en los.
            copy("Acumin-Regular", "/Users/bas/Library/Application Support/Adobe/CoreSync/plugins/livetype/.r/.1.otf", .adobe, family: "Acumin"),
            copy("Acumin-Regular", "\(folder)/Acumin-Regular.otf", .mine, family: "Acumin", active: true),
            // In je map en in /Library/Fonts.
            copy("Brand-Bold", "\(folder)/Brand-Bold.otf", .mine, family: "Brand"),
            copy("Brand-Bold", "/Library/Fonts/Brand-Bold.otf", .other, family: "Brand", active: true),
            // Apple zelf dubbel: daar kun je niets aan doen, geen probleem.
            copy("Osaka", "/System/Library/Fonts/Osaka.ttf", .system, family: "Osaka"),
            copy("Osaka", "/System/Library/AssetsV2/x/Osaka.ttf", .system, family: "Osaka"),
            // Type 1.
            copy("OldFace-Roman", "\(folder)/OldFace", .mine, family: "Old Face", type1: true),
            // Hetzelfde bestand twee keer gemeld is geen dubbel.
            copy("Solo-Regular", "\(folder)/Solo.otf", .mine, family: "Solo"),
            copy("Solo-Regular", "\(folder)/Solo.otf", .mine, family: "Solo", active: true),
        ]
        let duplicates = [
            DuplicateFile(key: "Aeonik-Regular", relativePath: "Aeonik-Regular 2.otf", versionString: "1", keptPath: "Aeonik-Regular.otf", keptVersionString: "2"),
            DuplicateFile(key: "Aeonik-Bold", relativePath: "old/Aeonik-Bold.otf", versionString: "1", keptPath: "Aeonik-Bold.otf", keptVersionString: "2"),
        ]
        let issues = FontIssueFinder.find(copies: copies, duplicateFiles: duplicates, fontsFolder: folder + "/", unreadable: ["kapot.ttf"])
        XCTAssertEqual(issues.map(\.kind), [.duplicate, .shadowsSystem, .alsoAdobe, .installedTwice, .type1, .unreadable])
        XCTAssertEqual(issues.map(\.family), ["Aeonik", "Helvetica", "Acumin", "Brand", "Old Face", ""])

        let aeonik = issues[0]
        XCTAssertEqual(aeonik.fontCount, 2)
        XCTAssertEqual(aeonik.removablePaths, ["\(folder)/old/Aeonik-Bold.otf", "\(folder)/Aeonik-Regular 2.otf"])
        XCTAssertEqual(aeonik.copies.first?.active, true, "het gebruikte exemplaar staat bovenaan")
        XCTAssertTrue(issues[1].removablePaths.isEmpty, "een eigen font dat ook bij Apple staat ruimen we niet zomaar op")
        XCTAssertEqual(issues[5].copies.map(\.fileName), ["kapot.ttf"])
    }

    func testNoProblems() {
        let issues = FontIssueFinder.find(copies: [copy("A", "\(folder)/A.otf", .mine)], duplicateFiles: [], fontsFolder: folder)
        XCTAssertTrue(issues.isEmpty)
        XCTAssertFalse(CatalogFilter(scope: .problems).matches(copyFont()))
    }

    private func copyFont() -> CatalogFont {
        CatalogFont(postScriptName: "A", displayName: "A", family: "A", style: "Regular", path: "\(folder)/A.otf", source: .mine, kind: .sans)
    }
}

final class DisabledCatalogTests: XCTestCase {
    func testDisabledScopeAndManagedKeys() {
        let fonts = [
            CatalogFont(postScriptName: "A-Regular", displayName: "A Regular", family: "A", style: "Regular", path: "/x/A.otf",
                        source: .mine, kind: .sans, active: false, managedKey: "A-Regular"),
            CatalogFont(postScriptName: "A-Bold", displayName: "A Bold", family: "A", style: "Bold", path: "/x/A-Bold.otf",
                        source: .mine, kind: .sans, weight: 0.4, managedKey: "A-Bold"),
            CatalogFont(postScriptName: "Helvetica", displayName: "Helvetica", family: "Helvetica", style: "Regular",
                        path: "/System/Library/Fonts/Helvetica.ttc", source: .system, kind: .sans),
        ]
        XCTAssertEqual(CatalogFilter(scope: .disabled).apply(fonts).map(\.name), ["A"])
        XCTAssertEqual(CatalogFilter(scope: .disabled).apply(fonts).first?.fonts.count, 1)
        let family = CatalogFamily.group(fonts)[0]
        XCTAssertEqual(family.managedKeys, ["A-Regular", "A-Bold"])
        XCTAssertTrue(family.isActive)
        XCTAssertTrue(CatalogFamily.group(fonts)[1].managedKeys.isEmpty, "systeemfonts beheert Typesetter niet")
    }
}
