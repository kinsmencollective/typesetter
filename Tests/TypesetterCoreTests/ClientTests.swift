import XCTest
@testable import TypesetterCore

/// Klantmappen in een team: een klant is een label op de fonts, dat met het team mee reist.
final class ClientTests: XCTestCase {
    typealias World = SyncEngineTests.World
    typealias Mac = SyncEngineTests.Mac

    var world: World!
    var anna: Mac!
    var bram: Mac!
    var teamFolder: URL!
    var teamID: String!

    override func setUpWithError() throws {
        world = try World()
        anna = try Mac("Anna", in: world, library: world.root.appendingPathComponent("iCloud-anna/Typesetter"))
        bram = try Mac("Bram", in: world, library: world.root.appendingPathComponent("iCloud-bram/Typesetter"))
        teamFolder = world.root.appendingPathComponent("Gedeeld/Kinsmen")
        try FileManager.default.createDirectory(at: teamFolder, withIntermediateDirectories: true)
        teamID = try anna.engine.joinTeam(folder: teamFolder, createWithName: "Kinsmen").teamID
        try bram.engine.joinTeam(folder: teamFolder)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: world.root)
    }

    private func clients(_ mac: Mac) throws -> [String: String?] {
        let fonts = try mac.sync().teams.first?.fonts ?? []
        return Dictionary(uniqueKeysWithValues: fonts.map { ($0.key, $0.client) })
    }

    func testClientTravelsWithTheTeam() throws {
        try anna.add("Acme.otf", TestFont.make("Acme-Regular"))
        try anna.add("Loose.otf", TestFont.make("Loose"))
        try anna.sync()
        try anna.engine.share(["Acme-Regular"], withTeam: teamID, client: "  Acme ")
        try anna.engine.share(["Loose"], withTeam: teamID)

        XCTAssertEqual(try clients(bram), ["Acme-Regular": "Acme", "Loose": nil])
        XCTAssertEqual(bram.files(), ["Acme.otf", "Loose.otf"])
    }

    func testDroppedFilesGoToClient() throws {
        let folder = world.root.appendingPathComponent("Downloads/Beta")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try TestFont.make("Beta-Bold").write(to: folder.appendingPathComponent("Beta-Bold.otf"))
        try anna.engine.shareFiles([folder], withTeam: teamID, client: "Beta")
        XCTAssertEqual(try clients(bram), ["Beta-Bold": "Beta"])
    }

    func testMovingRenamingAndClearingClient() throws {
        try anna.add("A.otf", TestFont.make("A-Regular"))
        try anna.add("B.otf", TestFont.make("B-Regular"))
        try anna.sync()
        try anna.engine.share(["A-Regular", "B-Regular"], withTeam: teamID, client: "Acme")
        try bram.sync()

        world.tick()
        // Bram hernoemt de klant: alle fonts naar de nieuwe naam.
        try bram.engine.setClient("Acme BV", for: ["A-Regular", "B-Regular"], inTeam: teamID)
        XCTAssertEqual(try clients(anna), ["A-Regular": "Acme BV", "B-Regular": "Acme BV"])

        world.tick()
        // Anna haalt er één bij de klant weg; er wordt niets opnieuw geïnstalleerd.
        try anna.engine.setClient(nil, for: ["B-Regular"], inTeam: teamID)
        let rb = try bram.sync()
        XCTAssertEqual(rb.installed + rb.replaced + rb.removed, [])
        XCTAssertEqual(try clients(bram), ["A-Regular": "Acme BV", "B-Regular": nil])
    }

    func testNewVersionKeepsItsClient() throws {
        try anna.add("Acme.otf", TestFont.make("Acme-Regular", version: "Version 1.000"))
        try anna.sync()
        try anna.engine.share(["Acme-Regular"], withTeam: teamID, client: "Acme")

        world.tick()
        let update = world.root.appendingPathComponent("Downloads/Acme-Regular.otf")
        try FileManager.default.createDirectory(at: update.deletingLastPathComponent(), withIntermediateDirectories: true)
        try TestFont.make("Acme-Regular", version: "Version 2.000", revision: 2).write(to: update)
        try bram.engine.shareFiles([update], withTeam: teamID)

        let rb = try bram.sync()
        XCTAssertEqual(rb.teams.first?.fonts.first?.client, "Acme")
        XCTAssertEqual(rb.teams.first?.fonts.first?.versionString, "Version 2.000")
    }

    func testGroupingAndSearch() {
        func font(_ key: String, _ family: String, _ client: String?) -> FontSummary {
            FontSummary(key: key, displayName: key, family: family, versionString: "", fileName: key, excluded: false, client: client)
        }
        let fonts = [font("Zeta-Regular", "Zeta", nil), font("Acme-Bold", "Acme Sans", "Acme"),
                     font("Brand-Regular", "Brand", "Bakkerij Jansen"), font("Acme-Serif", "Acme Serif", "Acme")]
        let groups = ClientGroup.group(fonts)
        XCTAssertEqual(groups.map(\.name), ["Acme", "Bakkerij Jansen", nil])
        XCTAssertEqual(groups.first?.fonts.count, 2)

        // Op klantnaam: de hele klant.
        XCTAssertEqual(ClientGroup.filter(groups, search: "jansen").map(\.name), ["Bakkerij Jansen"])
        // Op fontnaam: alleen dat font, in zijn klantmap.
        let serif = ClientGroup.filter(groups, search: "serif")
        XCTAssertEqual(serif.map(\.name), ["Acme"])
        XCTAssertEqual(serif.first?.fonts.map(\.key), ["Acme-Serif"])
        XCTAssertEqual(ClientGroup.filter(groups, search: "  ").count, 3)
    }

    func testOldManifestWithoutClientStillLoads() throws {
        let json = #"{"key":"K","present":true,"sha256":"ab","fileName":"K.otf","version":1,"versionString":"","family":"F","displayName":"K","changedAt":1,"changedBy":"Oud"}"#
        let record = try JSONDecoder().decode(LibraryRecord.self, from: Data(json.utf8))
        XCTAssertNil(record.client)
    }

    // MARK: Teammap hernoemd of verplaatst

    func testRenamedTeamFolderIsFoundAutomatically() throws {
        try anna.add("Acme.otf", TestFont.make("Acme-Regular"))
        try anna.sync()
        try anna.engine.share(["Acme-Regular"], withTeam: teamID, client: "Acme")
        try bram.sync()

        let renamed = teamFolder.deletingLastPathComponent().appendingPathComponent("Kinsmen Team")
        try FileManager.default.moveItem(at: teamFolder, to: renamed)
        let rb = try bram.sync()
        XCTAssertEqual(rb.teams.first?.available, true)
        XCTAssertEqual(rb.teams.first?.fonts.first?.client, "Acme")
        XCTAssertEqual(bram.engine.loadState().teams.first?.path, renamed.standardizedFileURL.path)
        XCTAssertEqual(bram.files(), ["Acme.otf"])
    }

    func testChoosingTeamFolderAgain() throws {
        try anna.add("Acme.otf", TestFont.make("Acme-Regular"))
        try anna.sync()
        try anna.engine.share(["Acme-Regular"], withTeam: teamID)
        try bram.sync()

        // Verplaatst naar een andere plek: niet vanzelf te vinden, wel opnieuw te kiezen.
        let moved = world.root.appendingPathComponent("Elders/Kinsmen")
        try FileManager.default.createDirectory(at: moved.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.moveItem(at: teamFolder, to: moved)
        var rb = try bram.sync()
        XCTAssertEqual(rb.teams.first?.available, false)
        XCTAssertEqual(bram.files(), ["Acme.otf"], "teamfonts blijven staan")

        // Een gewone map of een ander team wordt geweigerd.
        let plain = world.root.appendingPathComponent("Gewoon")
        try FileManager.default.createDirectory(at: plain, withIntermediateDirectories: true)
        XCTAssertThrowsError(try bram.engine.relocateTeam(teamID, to: plain)) { XCTAssertEqual($0 as? TeamError, .notATeamFolder) }
        let other = world.root.appendingPathComponent("Ander")
        try FileManager.default.createDirectory(at: other, withIntermediateDirectories: true)
        let otherID = try anna.engine.joinTeam(folder: other, createWithName: "Ander").teamID
        XCTAssertNotEqual(otherID, teamID)
        XCTAssertThrowsError(try bram.engine.relocateTeam(teamID, to: other)) {
            XCTAssertEqual($0 as? TeamError, .differentTeam(name: "Ander"))
        }

        try bram.engine.relocateTeam(teamID, to: moved)
        rb = try bram.sync()
        XCTAssertEqual(rb.teams.first?.available, true)
        XCTAssertEqual(rb.teams.first?.fonts.map(\.key), ["Acme-Regular"])
        XCTAssertEqual(rb.removed, [])
    }
}
