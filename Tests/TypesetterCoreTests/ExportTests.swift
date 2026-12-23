import XCTest
@testable import TypesetterCore

final class ExportTests: XCTestCase {
    typealias World = SyncEngineTests.World
    typealias Mac = SyncEngineTests.Mac

    var world: World!
    var a: Mac!
    var out: URL!

    override func setUpWithError() throws {
        world = try World()
        a = try Mac("MacBook", in: world)
        out = world.root.appendingPathComponent("Export/Aeonik")
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: world.root)
    }

    private func names(_ result: ExportResult) -> [String] { result.files.map(\.lastPathComponent).sorted() }

    func testExportCopiesOriginalFilesWithTheirNames() throws {
        try a.add("Aeonik-Bold.otf", TestFont.make("Aeonik-Bold", family: "Aeonik"))
        try a.add("Aeonik-Regular.otf", TestFont.make("Aeonik-Regular", family: "Aeonik"))
        let result = try a.engine.export(["Aeonik-Bold", "Aeonik-Regular", "Aeonik-Bold"], to: out)
        XCTAssertEqual(names(result), ["Aeonik-Bold.otf", "Aeonik-Regular.otf"])
        XCTAssertEqual(result.missing, [])
        XCTAssertEqual(try Data(contentsOf: out.appendingPathComponent("Aeonik-Bold.otf")), a.data("Aeonik-Bold.otf"))
        // De originelen blijven gewoon staan.
        XCTAssertEqual(a.files(), ["Aeonik-Bold.otf", "Aeonik-Regular.otf"])
    }

    func testExistingNamesGetANumber() throws {
        try a.add("Aeonik-Bold.otf", TestFont.make("Aeonik-Bold", family: "Aeonik"))
        _ = try a.engine.export(["Aeonik-Bold"], to: out)
        let second = try a.engine.export(["Aeonik-Bold"], to: out)
        XCTAssertEqual(names(second), ["Aeonik-Bold 2.otf"])
    }

    func testUnknownFontIsReportedMissing() throws {
        let result = try a.engine.export(["Bestaat-Niet"], to: out)
        XCTAssertEqual(result.files, [])
        XCTAssertEqual(result.missing, ["Bestaat-Niet"])
    }

    func testExcludedTeamFontIsExportedFromTheTeamLibrary() throws {
        let teamFolder = world.root.appendingPathComponent("Gedeeld/Studio")
        try FileManager.default.createDirectory(at: teamFolder, withIntermediateDirectories: true)
        let teamID = try a.engine.joinTeam(folder: teamFolder, createWithName: "Studio").teamID
        try a.add("Brand-Sans.otf", TestFont.make("Brand-Sans", family: "Brand"))
        try a.sync()
        try a.engine.share(["Brand-Sans"], withTeam: teamID)
        try a.sync()
        try a.remove("Brand-Sans.otf")
        try a.engine.setExcluded(["Brand-Sans"], true)
        let result = try a.engine.export(["Brand-Sans"], to: out)
        XCTAssertEqual(names(result), ["Brand-Sans.otf"])
    }

    func testCollectionMembersAreMatched() {
        func font(_ key: String, _ family: String, _ name: String) -> FontSummary {
            FontSummary(key: key, displayName: name, family: family, versionString: "", fileName: "\(key).otf", excluded: false)
        }
        let fonts = [font("Aeonik-Regular", "Aeonik", "Aeonik Regular"), font("Aeonik-Bold", "Aeonik", "Aeonik Bold"),
                     font("Inter-Bold", "Inter", "Inter Bold"), font("Duo-A+Duo-B", "Duo", "Duo A")]
        let match = CollectionMatcher.match(["family:Aeonik", "name:Inter-Bold", "name:Duo-B", "face:Inter\tBold",
                                             "family:Futura"], in: fonts)
        XCTAssertEqual(match.keys, ["Aeonik-Regular", "Aeonik-Bold", "Inter-Bold", "Duo-A+Duo-B"])
        XCTAssertEqual(match.unmatched, ["family:Futura"])
        XCTAssertEqual(CollectionMatcher.displayName(of: "face:Inter\tBold"), "Inter Bold")
    }

    func testReportListsSyncedCollections() throws {
        a.collections.items["Huisstijl"] = ["family:Aeonik"]
        let report = try a.sync()
        XCTAssertEqual(report.collections, ["Huisstijl": ["family:Aeonik"]])
    }
}
