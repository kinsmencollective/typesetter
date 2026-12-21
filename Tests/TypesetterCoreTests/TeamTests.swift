import XCTest
@testable import TypesetterCore

/// Drie collega's, elk met een eigen persoonlijke bibliotheek, en één gedeelde teammap.
final class TeamTests: XCTestCase {
    typealias World = SyncEngineTests.World
    typealias Mac = SyncEngineTests.Mac

    var world: World!
    var anna: Mac!
    var bram: Mac!
    var cleo: Mac!
    var teamFolder: URL!
    var teamID: String!

    override func setUpWithError() throws {
        world = try World()
        func personal(_ n: String) -> URL { world.root.appendingPathComponent("iCloud-\(n)/Typesetter") }
        anna = try Mac("Anna", in: world, library: personal("anna"))
        bram = try Mac("Bram", in: world, library: personal("bram"))
        cleo = try Mac("Cleo", in: world, library: personal("cleo"))
        teamFolder = world.root.appendingPathComponent("Gedeeld/Studio")
        try FileManager.default.createDirectory(at: teamFolder, withIntermediateDirectories: true)

        teamID = try anna.engine.joinTeam(folder: teamFolder, createWithName: "Studio").teamID
        try bram.engine.joinTeam(folder: teamFolder)
        try cleo.engine.joinTeam(folder: teamFolder)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: teamFolder.appendingPathComponent("Devices").path)
        try? FileManager.default.removeItem(at: world.root)
    }

    private func personalKeys(_ mac: Mac) throws -> Set<String> {
        Set(try mac.sync().localFonts.filter(\.inPersonal).map(\.key))
    }

    func testJoiningRequiresTeamFolderOrName() throws {
        let plain = world.root.appendingPathComponent("Gewoon")
        try FileManager.default.createDirectory(at: plain, withIntermediateDirectories: true)
        XCTAssertThrowsError(try bram.engine.joinTeam(folder: plain)) { XCTAssertEqual($0 as? TeamError, .notATeamFolder) }
        XCTAssertThrowsError(try bram.engine.joinTeam(folder: teamFolder)) {
            XCTAssertEqual($0 as? TeamError, .alreadyMember(name: "Studio"))
        }
        XCTAssertThrowsError(try bram.engine.joinTeam(folder: bram.engine.config.libraryRoot, createWithName: "X")) {
            XCTAssertEqual($0 as? TeamError, .isPersonalLibrary)
        }
    }

    func testTeamFolderInsidePersonalLibrary() throws {
        let library = anna.engine.config.libraryRoot
        try anna.sync()
        for bad in ["Fonts", "Devices", "Fonts/Studio"] {
            let url = library.appendingPathComponent(bad)
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
            XCTAssertThrowsError(try anna.engine.joinTeam(folder: url, createWithName: "X"), bad) {
                XCTAssertEqual($0 as? TeamError, .isPersonalLibrary)
            }
        }
        XCTAssertThrowsError(try anna.engine.joinTeam(folder: library.deletingLastPathComponent(), createWithName: "X")) {
            XCTAssertEqual($0 as? TeamError, .isPersonalLibrary)
        }

        // Typesetter/Kantoor mag wel, en blijft heel, ook als het opruimen van de bibliotheek loopt.
        let inside = library.appendingPathComponent("Kantoor")
        try FileManager.default.createDirectory(at: inside, withIntermediateDirectories: true)
        let id = try anna.engine.joinTeam(folder: inside, createWithName: "Kantoor").teamID
        try anna.add("Brand.otf", TestFont.make("Brand-Regular"))
        try anna.sync()
        try anna.engine.share(["Brand-Regular"], withTeam: id)
        world.tick(40 * 24 * 3600) // ruim voorbij de prullenbak- en opruimtermijn
        try anna.sync()
        XCTAssertTrue(FileManager.default.fileExists(atPath: inside.appendingPathComponent("team.json").path))
        try bram.engine.joinTeam(folder: inside)
        try bram.sync()
        XCTAssertEqual(bram.files(), ["Brand.otf"])
    }

    func testSharedFontReachesMembersButStaysOutOfTheirPersonalLibrary() throws {
        try anna.add("Brand.otf", TestFont.make("Brand-Regular", family: "Brand"))
        try anna.sync()
        try anna.engine.share(["Brand-Regular"], withTeam: teamID)

        let rb = try bram.sync()
        XCTAssertEqual(rb.installed, ["Brand Brand-Regular"])
        XCTAssertEqual(bram.files(), ["Brand.otf"])
        XCTAssertEqual(rb.teams.first?.fonts.map(\.key), ["Brand-Regular"])
        XCTAssertEqual(rb.teams.first?.memberNames, ["Anna"])
        XCTAssertEqual(rb.localFonts.first?.teamIDs, [teamID])
        XCTAssertEqual(rb.localFonts.first?.inPersonal, false)
        XCTAssertEqual(rb.libraryCount, 0, "teamfont hoort niet in Brams persoonlijke bibliotheek")

        // Ook in latere rondes niet.
        try bram.sync()
        XCTAssertEqual(try personalKeys(bram), [])
        XCTAssertEqual(try personalKeys(anna), ["Brand-Regular"])
    }

    func testSharingFilesByDragging() throws {
        let file = world.root.appendingPathComponent("Downloads/Kit")
        try FileManager.default.createDirectory(at: file, withIntermediateDirectories: true)
        try TestFont.make("Kit-Bold").write(to: file.appendingPathComponent("Kit-Bold.otf"))
        try Data("geen font".utf8).write(to: file.appendingPathComponent("LEESMIJ.txt"))
        try Data("kapot".utf8).write(to: file.appendingPathComponent("Kapot.ttf"))

        let result = try anna.engine.shareFiles([file], withTeam: teamID)
        XCTAssertEqual(result.shared, ["Test Family Kit-Bold"])
        XCTAssertEqual(result.skipped, ["Kapot.ttf"])
        try anna.sync()
        try bram.sync()
        XCTAssertEqual(anna.files(), ["Kit-Bold.otf"])
        XCTAssertEqual(bram.files(), ["Kit-Bold.otf"])
    }

    func testRemovingFromTeamKeepsPersonalCopies() throws {
        try anna.add("Brand.otf", TestFont.make("Brand-Regular"))
        try anna.sync()
        try anna.engine.share(["Brand-Regular"], withTeam: teamID)
        try cleo.add("Brand.otf", TestFont.make("Brand-Regular")) // Cleo heeft hem ook zelf
        try cleo.sync()
        try bram.sync()
        XCTAssertEqual(bram.files(), ["Brand.otf"])

        try bram.engine.remove(["Brand-Regular"], fromTeam: teamID)
        let rb = try bram.sync()
        XCTAssertEqual(rb.removed, ["Test Family Brand-Regular"])
        XCTAssertEqual(bram.files(), [])
        XCTAssertEqual(rb.trash.first?.library, teamID)

        try cleo.sync()
        XCTAssertEqual(cleo.files(), ["Brand.otf"], "Cleo heeft hem persoonlijk")
        try anna.sync()
        XCTAssertEqual(anna.files(), ["Brand.otf"], "Anna had hem persoonlijk")

        // Terugzetten uit de prullenbak zet hem terug in het team.
        try bram.engine.restore(rb.trash[0])
        try bram.sync()
        XCTAssertEqual(bram.files(), ["Brand.otf"])
    }

    func testDeletingTeamFontInFontBookBringsItBack() throws {
        try anna.add("Brand.otf", TestFont.make("Brand-Regular"))
        try anna.sync()
        try anna.engine.share(["Brand-Regular"], withTeam: teamID)
        try bram.sync()
        try bram.remove("Brand.otf")
        let rb = try bram.sync()
        XCTAssertEqual(rb.installed, ["Test Family Brand-Regular"])
        XCTAssertEqual(bram.files(), ["Brand.otf"])
        XCTAssertEqual(try personalKeys(bram), [])
    }

    func testExcludedTeamFontIsLeftAlone() throws {
        try anna.add("Brand.otf", TestFont.make("Brand-Regular"))
        try anna.sync()
        try anna.engine.share(["Brand-Regular"], withTeam: teamID)
        try bram.engine.setExcluded("Brand-Regular", true)
        try bram.sync()
        XCTAssertEqual(bram.files(), [])
    }

    func testNewerTeamVersionReplacesOlderPersonalVersion() throws {
        try bram.add("Brand.otf", TestFont.make("Brand-Regular", version: "Version 1.000"))
        try bram.sync()
        try anna.add("Brand.otf", TestFont.make("Brand-Regular", version: "Version 2.000"))
        try anna.sync()
        try anna.engine.share(["Brand-Regular"], withTeam: teamID)

        let rb = try bram.sync()
        XCTAssertEqual(rb.replaced, ["Test Family Brand-Regular"])
        XCTAssertEqual(try FontParser.parse(bram.data("Brand.otf")!).version, 2)
        // Brams persoonlijke bibliotheek krijgt de nieuwe versie ook (hoogste wint).
        try bram.sync()
        let personal = bram.engine.loadState().records["Brand-Regular"]
        XCTAssertEqual(personal?.version, 2)
        XCTAssertEqual(personal?.present, true)
    }

    func testLeavingTeamRemovesTeamOnlyFonts() throws {
        try anna.add("Brand.otf", TestFont.make("Brand-Regular"))
        try anna.add("Own.otf", TestFont.make("Own"))
        try anna.sync()
        try anna.engine.share(["Brand-Regular", "Own"], withTeam: teamID)
        try bram.add("Own.otf", TestFont.make("Own")) // Bram heeft deze ook zelf
        try bram.sync()
        try bram.sync()
        XCTAssertEqual(bram.files(), ["Brand.otf", "Own.otf"])

        let removed = try bram.engine.leaveTeam(teamID)
        XCTAssertEqual(removed, ["Test Family Brand-Regular"])
        XCTAssertEqual(bram.files(), ["Own.otf"])
        let rb = try bram.sync()
        XCTAssertTrue(rb.teams.isEmpty)
        XCTAssertEqual(bram.files(), ["Own.otf"])
        XCTAssertEqual(try personalKeys(bram), ["Own"])
    }

    func testUnavailableTeamDoesNotTurnTeamFontsPersonal() throws {
        try anna.add("Brand.otf", TestFont.make("Brand-Regular"))
        try anna.sync()
        try anna.engine.share(["Brand-Regular"], withTeam: teamID)
        try bram.sync()

        let moved = world.root.appendingPathComponent("Weg")
        try FileManager.default.moveItem(at: teamFolder, to: moved)
        let rb = try bram.sync()
        XCTAssertEqual(rb.problems, [.teamUnavailable(name: "Studio")])
        XCTAssertEqual(bram.files(), ["Brand.otf"], "blijft staan")
        XCTAssertEqual(rb.libraryCount, 0, "wordt geen persoonlijk font")
        XCTAssertThrowsError(try bram.engine.share(["Brand-Regular"], withTeam: teamID)) {
            XCTAssertEqual($0 as? TeamError, .unavailable(name: "Studio"))
        }

        try FileManager.default.moveItem(at: moved, to: teamFolder)
        XCTAssertTrue(try bram.sync().problems.isEmpty)
    }

    func testReadOnlyMemberGetsFontsButCannotChangeTeam() throws {
        try anna.add("Brand.otf", TestFont.make("Brand-Regular"))
        try anna.sync()
        try anna.engine.share(["Brand-Regular"], withTeam: teamID)
        try bram.add("Mine.otf", TestFont.make("Mine"))

        let devices = teamFolder.appendingPathComponent("Devices")
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: devices.path)
        if FileManager.default.isWritableFile(atPath: devices.path) {
            throw XCTSkip("Als root gelden bestandsrechten niet")
        }

        let rb = try bram.sync()
        XCTAssertEqual(rb.teams.first?.canWrite, false)
        XCTAssertEqual(bram.files(), ["Brand.otf", "Mine.otf"])
        XCTAssertThrowsError(try bram.engine.share(["Mine"], withTeam: teamID)) {
            XCTAssertEqual($0 as? TeamError, .readOnly(name: "Studio"))
        }
        XCTAssertThrowsError(try bram.engine.remove(["Brand-Regular"], fromTeam: teamID))
    }

    func testOldStateFileWithoutTeamsStillLoads() throws {
        let old = #"{"records":{},"localPaths":{},"excluded":[],"trash":[],"completedFirstSync":true}"#
        let state = try JSONDecoder().decode(LocalState.self, from: Data(old.utf8))
        XCTAssertTrue(state.completedFirstSync)
        XCTAssertEqual(state.teams, [])
    }
}
