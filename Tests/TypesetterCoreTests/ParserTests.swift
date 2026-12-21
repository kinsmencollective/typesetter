import XCTest
@testable import TypesetterCore

final class HashingTests: XCTestCase {
    func testKnownVectors() {
        XCTAssertEqual(Hashing.hex(SoftSHA256.hash(Data())),
                       "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855")
        XCTAssertEqual(Hashing.hex(SoftSHA256.hash(Data("abc".utf8))),
                       "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
        let long = Data(String(repeating: "a", count: 1000).utf8)
        XCTAssertEqual(Hashing.hex(SoftSHA256.hash(long)), Hashing.sha256Hex(long))
        XCTAssertEqual(Hashing.hex(SoftSHA256.hash(long)),
                       "41edece42d63e8d9bf515a9ba6932e1c20cbc9f5a5d134645adb5db1b9737ea3")
    }
}

final class ParserTests: XCTestCase {
    func testParsesSingleFont() throws {
        let info = try FontParser.parse(TestFont.make("Aeonik-Bold", family: "Aeonik", version: "Version 2.003;hotconv 1.0", revision: 2.003))
        XCTAssertEqual(info.postScriptNames, ["Aeonik-Bold"])
        XCTAssertEqual(info.familyName, "Aeonik")
        XCTAssertEqual(info.fullName, "Aeonik Aeonik-Bold")
        XCTAssertEqual(info.version, 2.003)
        XCTAssertEqual(info.versionString, "Version 2.003;hotconv 1.0")
        XCTAssertEqual(info.key, "Aeonik-Bold")
    }

    func testFallsBackToHeadRevision() throws {
        let info = try FontParser.parse(TestFont.make("X", version: "", revision: 1.5))
        XCTAssertEqual(info.version, 1.5)
    }

    func testParsesCollection() throws {
        let data = TestFont.collection([
            .init(postScript: "Family-Regular", version: "Version 1.0"),
            .init(postScript: "Family-Bold", version: "Version 1.2"),
        ])
        let info = try FontParser.parse(data)
        XCTAssertEqual(info.postScriptNames, ["Family-Regular", "Family-Bold"])
        XCTAssertEqual(info.key, "Family-Regular+Family-Bold")
        XCTAssertEqual(info.version, 1.2)
    }

    func testRejectsNonFonts() {
        XCTAssertThrowsError(try FontParser.parse(Data("hello world, not a font".utf8))) {
            XCTAssertEqual($0 as? FontParseError, .unsupportedFormat)
        }
        XCTAssertThrowsError(try FontParser.parse(Data([0, 1, 0, 0, 0, 9]))) {
            XCTAssertEqual($0 as? FontParseError, .truncated)
        }
        var truncated = TestFont.make("X")
        truncated.removeLast(10)
        XCTAssertThrowsError(try FontParser.parse(truncated))
    }

    func testVersionNumberParsing() {
        XCTAssertEqual(FontParser.parseVersionNumber("Version 2.003;hotconv 1.0.116"), 2.003)
        XCTAssertEqual(FontParser.parseVersionNumber("1.10"), 1.1)
        XCTAssertEqual(FontParser.parseVersionNumber("Version 3"), 3)
        XCTAssertNil(FontParser.parseVersionNumber("Versie onbekend"))
    }

    func testSupportedExtensions() {
        XCTAssertTrue(FontParser.isSupported(URL(fileURLWithPath: "/a/B.OTF")))
        XCTAssertTrue(FontParser.isSupported(URL(fileURLWithPath: "/a/B.ttc")))
        XCTAssertFalse(FontParser.isSupported(URL(fileURLWithPath: "/a/B.dfont")))
        XCTAssertFalse(FontParser.isSupported(URL(fileURLWithPath: "/a/B.woff2")))
    }

    /// Echte fonts van het systeem, als die er zijn.
    func testParsesRealFontsWhenAvailable() throws {
        let dirs = ["/usr/share/fonts", "/System/Library/Fonts"]
        var parsed = 0
        for dir in dirs {
            guard let e = FileManager.default.enumerator(atPath: dir) else { continue }
            for case let path as String in e {
                let url = URL(fileURLWithPath: dir).appendingPathComponent(path)
                guard FontParser.isSupported(url), let data = try? Data(contentsOf: url) else { continue }
                let info = try FontParser.parse(data)
                XCTAssertFalse(info.postScriptNames.isEmpty, path)
                XCTAssertFalse(info.postScriptNames.contains(where: \.isEmpty), path)
                parsed += 1
                if parsed >= 200 { return }
            }
        }
        if parsed == 0 { throw XCTSkip("Geen systeemfonts gevonden") }
    }
}

final class ResolverTests: XCTestCase {
    private func record(_ present: Bool, version: Double = 1, at ms: Int64, sha: String = "a") -> LibraryRecord {
        LibraryRecord(key: "K", present: present, sha256: sha, fileName: "K.otf", version: version,
                      versionString: "", family: "", displayName: "K", changedAt: Timestamp(milliseconds: ms), changedBy: "")
    }

    func testHighestVersionWins() {
        let w = Resolver.winner(of: [record(true, version: 2, at: 1, sha: "new"), record(true, version: 1, at: 5, sha: "old")])
        XCTAssertEqual(w?.sha256, "new")
    }

    func testDeletionBeatsOlderInstalls() {
        let w = Resolver.winner(of: [record(true, version: 2, at: 1), record(false, at: 3)])
        XCTAssertEqual(w?.present, false)
    }

    func testReinstallAfterDeletionWins() {
        let w = Resolver.winner(of: [record(false, at: 3), record(true, version: 1, at: 4, sha: "re")])
        XCTAssertEqual(w?.sha256, "re")
    }

    /// Een Mac die nog niet van de verwijdering weet, mag de oude versie niet terugbrengen.
    func testStaleInstallIsIgnoredAfterDeletion() {
        let w = Resolver.winner(of: [record(true, version: 2, at: 1, sha: "stale"),
                                     record(false, at: 3),
                                     record(true, version: 1, at: 4, sha: "re")])
        XCTAssertEqual(w?.sha256, "re")
    }

    func testTieBreakIsDeterministic() {
        let a = record(true, version: 1, at: 1, sha: "a")
        let b = record(true, version: 1, at: 1, sha: "b")
        XCTAssertEqual(Resolver.winner(of: [a, b])?.sha256, "b")
        XCTAssertEqual(Resolver.winner(of: [b, a])?.sha256, "b")
    }
}

final class FamilyGroupTests: XCTestCase {
    private func font(_ family: String, _ name: String, excluded: Bool = false) -> FontSummary {
        FontSummary(key: name, displayName: name, family: family, versionString: "", fileName: "\(name).otf", excluded: excluded)
    }

    func testGroupsByFamilySortedByName() {
        let groups = FontFamilyGroup.group([
            font("Zeta", "Zeta Regular"),
            font("Archivo", "Archivo Bold"),
            font("archivo 2", "archivo 2 Light"),
            font("Archivo", "Archivo Regular", excluded: true),
        ])
        XCTAssertEqual(groups.map(\.name), ["Archivo", "archivo 2", "Zeta"])
        XCTAssertEqual(groups[0].fonts.map(\.displayName), ["Archivo Bold", "Archivo Regular"])
        XCTAssertEqual(groups[0].syncedCount, 1)
    }
}
