import XCTest
@testable import TypesetterCore

/// Versie 3: de hoofd-Mac-modus en het syncen van Font Book-collecties.
final class ModeAndCollectionTests: XCTestCase {
    typealias World = SyncEngineTests.World
    typealias Mac = SyncEngineTests.Mac

    var world: World!
    var a: Mac!
    var b: Mac!

    override func setUpWithError() throws {
        world = try World()
        a = try Mac("MacBook", in: world)
        b = try Mac("Mac mini", in: world)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: world.root)
    }

    // MARK: Hoofd-Mac

    /// Beide Macs hebben iets, daarna wordt A de hoofd-Mac.
    private func setUpPrimary() throws {
        try a.add("Shared.otf", TestFont.make("Shared"))
        try a.sync()
        try b.sync()
        try a.engine.makePrimary()
        try a.sync()
        try b.sync()
    }

    func testFollowerGetsWhatPrimaryHasButKeepsItsOwnExtras() throws {
        try setUpPrimary()
        try b.add("OnlyB.otf", TestFont.make("OnlyB"))
        let rb = try b.sync()
        XCTAssertTrue(rb.isFollower)
        XCTAssertEqual(rb.mode?.primaryName, "MacBook")
        XCTAssertEqual(rb.localOnly, ["Test Family OnlyB"])
        XCTAssertEqual(rb.localFonts.first { $0.key == "OnlyB" }?.localOnly, true)
        XCTAssertEqual(rb.localFonts.first { $0.key == "Shared" }?.localOnly, false)

        // A krijgt het extra font van B niet.
        let ra = try a.sync()
        XCTAssertTrue(ra.isPrimary)
        XCTAssertFalse(ra.isFollower)
        XCTAssertEqual(a.files(), ["Shared.otf"])

        // Nieuw font op A komt wel op B.
        try a.add("New.otf", TestFont.make("New"))
        try a.sync()
        try b.sync()
        XCTAssertEqual(b.files(), ["New.otf", "OnlyB.otf", "Shared.otf"])
    }

    func testFollowerDeletionComesBackAndPrimaryDeletionSpreads() throws {
        try setUpPrimary()
        // Op de volgende Mac weggooien: de hoofd-Mac beslist, dus hij komt terug.
        try b.remove("Shared.otf")
        let rb = try b.sync()
        XCTAssertEqual(rb.installed, ["Test Family Shared"])
        XCTAssertEqual(b.files(), ["Shared.otf"])
        try a.sync()
        XCTAssertEqual(a.files(), ["Shared.otf"])

        // Op de hoofd-Mac weggooien: verdwijnt overal.
        try a.remove("Shared.otf")
        try a.sync()
        let rb2 = try b.sync()
        XCTAssertEqual(rb2.removed, ["Test Family Shared"])
        XCTAssertEqual(b.files(), [])
    }

    func testCleaningUpRemovesOnlyLocalOnlyFonts() throws {
        try setUpPrimary()
        try b.add("OnlyB.otf", TestFont.make("OnlyB"))
        let rb = try b.sync()
        // Ook als de app per ongeluk een font van de hoofd-Mac meestuurt, blijft dat staan.
        let removed = try b.engine.removeLocalOnlyFonts(["OnlyB", "Shared"])
        XCTAssertEqual(removed, ["Test Family OnlyB"])
        XCTAssertEqual(b.files(), ["Shared.otf"])
        XCTAssertEqual(rb.localOnly.count, 1)
        XCTAssertEqual(try b.sync().localOnly, [])
    }

    func testCleaningUpDoesNothingInMergeMode() throws {
        try a.add("Shared.otf", TestFont.make("Shared"))
        try a.sync()
        XCTAssertEqual(try a.engine.removeLocalOnlyFonts(["Shared"]), [])
        XCTAssertEqual(a.files(), ["Shared.otf"])
    }

    func testBackToMergeSharesFollowerExtras() throws {
        try setUpPrimary()
        try b.add("OnlyB.otf", TestFont.make("OnlyB"))
        try b.sync()
        world.tick()
        try b.engine.useMergeMode()
        let rb = try b.sync()
        XCTAssertEqual(rb.mode?.kind, .merge)
        XCTAssertEqual(rb.uploaded, ["Test Family OnlyB"])
        let ra = try a.sync()
        XCTAssertFalse(ra.isPrimary)
        XCTAssertEqual(ra.installed, ["Test Family OnlyB"])
    }

    func testFollowerWithoutPrimaryDataChangesNothing() throws {
        // B heeft al fonts; A wordt hoofd-Mac maar zijn gegevens zijn er (nog) niet.
        try b.add("OnlyB.otf", TestFont.make("OnlyB"))
        try b.sync()
        try a.engine.makePrimary()
        try a.sync()
        let manifest = world.library.appendingPathComponent("Devices/id-MacBook.json")
        let saved = try Data(contentsOf: manifest)
        var decoded = try JSONDecoder().decode(DeviceManifest.self, from: saved)
        decoded.records = [:]
        // Simuleer: alleen de modus is bekend via B's eigen state, het manifest van A ontbreekt.
        try FileManager.default.removeItem(at: manifest)
        var state = b.engine.loadState()
        state.mode = decoded.mode
        try b.engine.save(state)

        let rb = try b.sync()
        XCTAssertTrue(rb.problems.contains(.primaryUnavailable(name: "MacBook")))
        XCTAssertEqual(rb.removed, [])
        XCTAssertEqual(b.files(), ["OnlyB.otf"])
        XCTAssertThrowsError(try b.engine.removeLocalOnlyFonts(["OnlyB"]))
        XCTAssertEqual(b.files(), ["OnlyB.otf"])
    }

    func testFirstSyncOfNewMacFollowsPrimary() throws {
        try a.add("Shared.otf", TestFont.make("Shared"))
        try a.engine.makePrimary()
        try a.sync()
        let c = try Mac("iMac", in: world)
        try c.add("Old.otf", TestFont.make("Old"))
        let preview = try c.sync(dryRun: true)
        XCTAssertTrue(preview.isFirstSync)
        XCTAssertEqual(preview.installed, ["Test Family Shared"])
        XCTAssertEqual(preview.removed, [])
        XCTAssertEqual(preview.localOnly, ["Test Family Old"])
        try c.sync()
        XCTAssertEqual(c.files(), ["Old.otf", "Shared.otf"])
        try a.sync()
        XCTAssertEqual(a.files(), ["Shared.otf"])
    }

    // MARK: Collecties

    func testCollectionReachesOtherMac() throws {
        a.collections.items["Huisstijl"] = ["family:Aeonik", "name:Inter-Bold"]
        let ra = try a.sync()
        XCTAssertEqual(ra.collectionCount, 1)
        let rb = try b.sync()
        XCTAssertEqual(rb.collectionsChanged, ["Huisstijl"])
        XCTAssertEqual(b.collections.items["Huisstijl"], ["family:Aeonik", "name:Inter-Bold"])
        XCTAssertEqual(try b.sync().collectionsChanged, [])
    }

    func testCollectionChangesAndDeletionSpread() throws {
        a.collections.items["Huisstijl"] = ["family:Aeonik"]
        try a.sync()
        try b.sync()
        b.collections.items["Huisstijl"] = ["family:Aeonik", "family:Inter"]
        try b.sync()
        try a.sync()
        XCTAssertEqual(a.collections.items["Huisstijl"], ["family:Aeonik", "family:Inter"])

        a.collections.items["Huisstijl"] = nil
        try a.sync()
        let rb = try b.sync()
        XCTAssertEqual(rb.collectionsChanged, ["Huisstijl"])
        XCTAssertNil(b.collections.items["Huisstijl"])
        // En hij komt niet terug.
        try a.sync()
        XCTAssertNil(a.collections.items["Huisstijl"])
    }

    func testSameNamedCollectionsAreMergedOnFirstSync() throws {
        a.collections.items["Favorieten"] = ["family:Aeonik"]
        try a.sync()
        b.collections.items["Favorieten"] = ["family:Inter"]
        try b.sync()
        try a.sync()
        XCTAssertEqual(a.collections.items["Favorieten"], ["family:Aeonik", "family:Inter"])
        XCTAssertEqual(b.collections.items["Favorieten"], ["family:Aeonik", "family:Inter"])
    }

    func testUnreadableCollectionsAreNotSeenAsDeleted() throws {
        a.collections.items["Huisstijl"] = ["family:Aeonik"]
        try a.sync()
        try b.sync()
        a.collections.readable = false
        try a.sync()
        try b.sync()
        XCTAssertEqual(b.collections.items["Huisstijl"], ["family:Aeonik"])
    }

    func testDryRunDoesNotWriteCollections() throws {
        a.collections.items["Huisstijl"] = ["family:Aeonik"]
        try a.sync()
        let preview = try b.sync(dryRun: true)
        XCTAssertEqual(preview.collectionsChanged, ["Huisstijl"])
        XCTAssertNil(b.collections.items["Huisstijl"])
    }

    func testFollowerTakesPrimaryCollectionsAndKeepsItsOwn() throws {
        a.collections.items["Huisstijl"] = ["family:Aeonik"]
        b.collections.items["Eigen"] = ["family:Inter"]
        try a.engine.makePrimary()
        try a.sync()
        try b.sync()
        XCTAssertEqual(b.collections.items["Huisstijl"], ["family:Aeonik"])
        XCTAssertEqual(b.collections.items["Eigen"], ["family:Inter"])
        // B wijzigt de collectie van de hoofd-Mac: de hoofd-Mac wint.
        b.collections.items["Huisstijl"] = ["family:Other"]
        try b.sync()
        XCTAssertEqual(b.collections.items["Huisstijl"], ["family:Aeonik"])
        try a.sync()
        XCTAssertNil(a.collections.items["Eigen"])
    }

    func testOldManifestWithoutModeOrCollectionsStillLoads() throws {
        let json = #"{"format":1,"deviceID":"x","deviceName":"Oud","updatedAt":1,"records":{},"trash":[]}"#
        let m = try JSONDecoder().decode(DeviceManifest.self, from: Data(json.utf8))
        XCTAssertNil(m.mode)
        XCTAssertNil(m.collections)
    }
}
