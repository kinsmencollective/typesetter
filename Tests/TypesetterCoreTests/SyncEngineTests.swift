import XCTest
@testable import TypesetterCore

/// Simuleert meerdere Macs met elk een eigen Fonts-map, die één iCloud-map delen.
final class SyncEngineTests: XCTestCase {
    final class World {
        let root: URL
        let library: URL
        /// Gedeelde klok voor alle Macs; begint een uur in de toekomst ten opzichte van de bestandsdatums.
        var now = Timestamp(Date()).adding(seconds: 3600)

        init() throws {
            root = FileManager.default.temporaryDirectory.appendingPathComponent("typesetter-tests-\(UUID().uuidString)")
            library = root.appendingPathComponent("iCloud/Typesetter")
            try FileManager.default.createDirectory(at: library, withIntermediateDirectories: true)
        }

        func tick(_ seconds: TimeInterval = 1) { now = now.adding(seconds: seconds) }
    }

    final class TrashLog: @unchecked Sendable {
        var names: [String] = []
    }

    /// Font Book-collecties in het geheugen.
    final class MemoryCollections: FontCollectionStore, @unchecked Sendable {
        var items: [String: [String]] = [:]
        var readable = true
        func readCollections() -> [String: [String]]? { readable ? items : nil }
        func writeCollection(_ name: String, members: [String]) throws { items[name] = members }
        func deleteCollection(_ name: String) throws { items[name] = nil }
    }

    final class Mac {
        let name: String
        let collections = MemoryCollections()
        let fonts: URL
        let engine: SyncEngine
        let trashLog = TrashLog()
        var trashed: [String] { trashLog.names }
        unowned let world: World

        init(_ name: String, in world: World, library: URL? = nil) throws {
            self.name = name
            self.world = world
            let home = world.root.appendingPathComponent(name)
            fonts = home.appendingPathComponent("Library/Fonts")
            try FileManager.default.createDirectory(at: fonts, withIntermediateDirectories: true)
            let config = SyncConfiguration(fontsDirectory: fonts, libraryRoot: library ?? world.library,
                                           stateFile: home.appendingPathComponent("state.json"),
                                           deviceID: "id-\(name)", deviceName: name)
            let log = trashLog
            engine = SyncEngine(config: config, clock: { [unowned world] in world.now }, moveToTrash: { url in
                log.names.append(url.lastPathComponent)
                try FileManager.default.removeItem(at: url)
            }, collections: collections)
        }

        func add(_ file: String, _ data: Data) throws {
            try data.write(to: fonts.appendingPathComponent(file))
        }

        func remove(_ file: String) throws {
            try FileManager.default.removeItem(at: fonts.appendingPathComponent(file))
        }

        func files() -> [String] {
            ((try? FileManager.default.contentsOfDirectory(atPath: fonts.path)) ?? []).filter { !$0.hasPrefix(".") }.sorted()
        }

        func data(_ file: String) -> Data? { try? Data(contentsOf: fonts.appendingPathComponent(file)) }

        @discardableResult
        func sync(dryRun: Bool = false) throws -> SyncReport {
            world.tick()
            return try engine.run(dryRun: dryRun)
        }
    }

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

    func testNewFontReachesOtherMac() throws {
        try a.add("Aeonik-Bold.otf", TestFont.make("Aeonik-Bold"))
        let ra = try a.sync()
        XCTAssertEqual(ra.uploaded, ["Test Family Aeonik-Bold"])
        XCTAssertTrue(ra.isFirstSync)

        let rb = try b.sync()
        XCTAssertEqual(rb.installed, ["Test Family Aeonik-Bold"])
        XCTAssertEqual(b.files(), ["Aeonik-Bold.otf"])
        XCTAssertEqual(b.data("Aeonik-Bold.otf"), a.data("Aeonik-Bold.otf"))
        XCTAssertEqual(rb.libraryCount, 1)
        XCTAssertEqual(rb.deviceNames, ["Mac mini", "MacBook"])

        // Daarna is alles rustig.
        let again = try b.sync()
        XCTAssertFalse(again.changedThisMac)
        XCTAssertTrue(again.uploaded.isEmpty)
        XCTAssertFalse(again.isFirstSync)
    }

    func testFontsFromBothMacsAreMerged() throws {
        try a.add("A.otf", TestFont.make("A"))
        try b.add("B.ttf", TestFont.make("B"))
        try a.sync(); try b.sync(); try a.sync()
        XCTAssertEqual(a.files(), ["A.otf", "B.ttf"])
        XCTAssertEqual(b.files(), ["A.otf", "B.ttf"])
    }

    func testDeletionReachesOtherMacAndCanBeRestored() throws {
        try a.add("X.otf", TestFont.make("X"))
        try a.sync(); try b.sync()
        XCTAssertEqual(b.files(), ["X.otf"])

        try a.remove("X.otf")
        try a.sync()
        let rb = try b.sync()
        XCTAssertEqual(rb.removed, ["Test Family X"])
        XCTAssertEqual(b.files(), [])
        XCTAssertEqual(b.trashed, ["X.otf"])
        XCTAssertEqual(rb.trash.map(\.key), ["X"])
        XCTAssertEqual(rb.trash.first?.reason, .deleted)

        // Terugzetten vanaf de Mac mini brengt hem op beide Macs terug.
        try b.engine.restore(rb.trash[0])
        let rb2 = try b.sync()
        XCTAssertTrue(rb2.trash.isEmpty)
        try a.sync()
        XCTAssertEqual(a.files(), ["X.otf"])
        XCTAssertEqual(b.files(), ["X.otf"])
    }

    func testNewestVersionWinsAndOldGoesToTrash() throws {
        try a.add("Font.otf", TestFont.make("Font", version: "Version 1.000"))
        try b.add("Font.otf", TestFont.make("Font", version: "Version 2.000"))
        try a.sync()
        try b.sync()
        let ra = try a.sync()
        XCTAssertEqual(ra.replaced, ["Test Family Font"])
        XCTAssertEqual(try FontParser.parse(a.data("Font.otf")!).version, 2)
        XCTAssertEqual(try FontParser.parse(b.data("Font.otf")!).version, 2)
        XCTAssertEqual(ra.trash.map(\.version), [1])
        XCTAssertEqual(ra.trash.first?.reason, .replaced)
    }

    func testInstallingOlderVersionByHandIsUndone() throws {
        try a.add("Font.otf", TestFont.make("Font", version: "Version 2.000"))
        try a.sync(); try b.sync()
        try b.remove("Font.otf")
        try b.add("Font-old.otf", TestFont.make("Font", version: "Version 1.000"))
        try b.sync()
        XCTAssertEqual(b.files(), ["Font.otf"])
        XCTAssertEqual(try FontParser.parse(b.data("Font.otf")!).version, 2)
    }

    func testNewerVersionInstalledLaterSpreads() throws {
        try a.add("Font.otf", TestFont.make("Font", version: "Version 1.000"))
        try a.sync(); try b.sync()
        try b.remove("Font.otf")
        try b.add("Font.otf", TestFont.make("Font", version: "Version 1.100"))
        try b.sync()
        let ra = try a.sync()
        XCTAssertEqual(ra.replaced, ["Test Family Font"])
        XCTAssertEqual(try FontParser.parse(a.data("Font.otf")!).version, 1.1)
    }

    func testDryRunChangesNothing() throws {
        try a.add("A.otf", TestFont.make("A"))
        try a.sync()
        try b.add("B.otf", TestFont.make("B"))

        let preview = try b.sync(dryRun: true)
        XCTAssertTrue(preview.dryRun)
        XCTAssertTrue(preview.isFirstSync)
        XCTAssertEqual(preview.installed, ["Test Family A"])
        XCTAssertEqual(preview.uploaded, ["Test Family B"])
        XCTAssertEqual(b.files(), ["B.otf"])
        XCTAssertFalse(b.engine.loadState().completedFirstSync)
        XCTAssertEqual(try a.sync().libraryCount, 1, "B mag nog niets gepubliceerd hebben")

        let real = try b.sync()
        XCTAssertTrue(real.isFirstSync)
        XCTAssertEqual(b.files(), ["A.otf", "B.otf"])
    }

    /// Een Mac die voor het eerst meedoet, brengt een al verwijderd font niet terug.
    func testFirstSyncRespectsEarlierDeletion() throws {
        try a.add("Old.otf", TestFont.make("Old"))
        try a.sync()
        try a.remove("Old.otf")
        try a.sync() // verwijderd, een uur "na" de bestandsdatum

        try b.add("Old.otf", TestFont.make("Old"))
        let preview = try b.sync(dryRun: true)
        XCTAssertEqual(preview.removed, ["Test Family Old"])
        try b.sync()
        XCTAssertEqual(b.files(), [])
    }

    func testExcludedFontStaysLocal() throws {
        try a.add("Trial.otf", TestFont.make("Trial"))
        try a.add("Keep.otf", TestFont.make("Keep"))
        try a.engine.setExcluded("Trial", true)
        let ra = try a.sync()
        XCTAssertEqual(ra.localFonts.first { $0.key == "Trial" }?.excluded, true)
        try b.sync()
        XCTAssertEqual(b.files(), ["Keep.otf"])

        // Weghalen van een uitgesloten font is geen verwijdering voor de andere Macs.
        try a.remove("Trial.otf")
        try a.sync()
        XCTAssertTrue(try b.sync().trash.isEmpty)

        // Een hele familie in één keer.
        try a.engine.setExcluded(["Keep", "Other"], true)
        XCTAssertEqual(a.engine.loadState().excluded, ["Trial", "Keep", "Other"])
        try a.engine.setExcluded(["Keep", "Other"], false)

        // Weer aanzetten: dan gaat hij alsnog mee.
        try a.add("Trial.otf", TestFont.make("Trial"))
        try a.engine.setExcluded("Trial", false)
        try a.sync(); try b.sync()
        XCTAssertEqual(b.files(), ["Keep.otf", "Trial.otf"])
    }

    func testUnreadableFileIsNotTreatedAsDeleted() throws {
        try a.add("X.otf", TestFont.make("X"))
        try a.sync(); try b.sync()
        try Data("half gekopieerd".utf8).write(to: a.fonts.appendingPathComponent("X.otf"))
        let ra = try a.sync()
        XCTAssertEqual(ra.problems, [.unreadableFont(fileName: "X.otf")])
        try b.sync()
        XCTAssertEqual(b.files(), ["X.otf"])
    }

    func testEmptyFontsFolderIsNotPropagated() throws {
        for i in 1...6 { try a.add("F\(i).otf", TestFont.make("F\(i)")) }
        try a.sync(); try b.sync()
        for i in 1...6 { try a.remove("F\(i).otf") }
        XCTAssertThrowsError(try a.sync()) { XCTAssertEqual($0 as? SyncError, .fontsFolderLooksEmpty) }
        try b.sync()
        XCTAssertEqual(b.files().count, 6)
    }

    func testCollectionFilesSync() throws {
        let ttc = TestFont.collection([.init(postScript: "C-Regular"), .init(postScript: "C-Bold")])
        try a.add("C.ttc", ttc)
        try a.sync(); try b.sync()
        XCTAssertEqual(b.data("C.ttc"), ttc)
    }

    func testDuplicateFilesAreAllRemoved() throws {
        try a.add("X.otf", TestFont.make("X"))
        try a.sync(); try b.sync()
        try b.add("X copy.otf", TestFont.make("X", salt: "kopie"))
        try b.sync() // zelfde versie, ander bestand: geen verandering voor de bibliotheek
        try a.remove("X.otf")
        try a.sync()
        try b.sync()
        XCTAssertEqual(b.files(), [])
        try b.sync()
        try a.sync()
        XCTAssertEqual(a.files(), [], "font mag niet terugkomen")
    }

    func testFontsInSubfoldersAreFound() throws {
        let sub = a.fonts.appendingPathComponent("Klant")
        try FileManager.default.createDirectory(at: sub, withIntermediateDirectories: true)
        try TestFont.make("Sub").write(to: sub.appendingPathComponent("Sub.otf"))
        try a.sync()
        try b.sync()
        XCTAssertEqual(b.files(), ["Sub.otf"])
        try FileManager.default.removeItem(at: sub.appendingPathComponent("Sub.otf"))
        try a.sync(); try b.sync()
        XCTAssertEqual(b.files(), [])
    }

    func testNameClashGetsSuffix() throws {
        try a.add("Font.otf", TestFont.make("FontA"))
        try b.add("Font.otf", TestFont.make("FontB"))
        try a.sync(); try b.sync(); try a.sync()
        XCTAssertEqual(a.files(), ["Font 2.otf", "Font.otf"])
        XCTAssertEqual(b.files(), ["Font 2.otf", "Font.otf"])
    }

    func testManifestOnlyRewrittenWhenSomethingChanged() throws {
        try a.add("X.otf", TestFont.make("X"))
        try a.sync()
        let url = world.library.appendingPathComponent("Devices/id-MacBook.json")
        let first = try Data(contentsOf: url)
        try a.sync()
        XCTAssertEqual(try Data(contentsOf: url), first)
    }

    func testOldFilesAreCleanedUpAfterRetention() throws {
        try a.add("X.otf", TestFont.make("X"))
        try a.sync()
        let stored = world.library.appendingPathComponent("Fonts")
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: stored.path).count, 1)
        try a.remove("X.otf")
        try a.sync()
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: stored.path).count, 1, "nog in de prullenbak")

        world.tick(31 * 24 * 3600)
        let r = try a.sync()
        XCTAssertTrue(r.trash.isEmpty)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: stored.path).count, 0)
    }

    func testMissingLibraryFileIsReuploaded() throws {
        try a.add("X.otf", TestFont.make("X"))
        try a.sync()
        let stored = world.library.appendingPathComponent("Fonts")
        for f in try FileManager.default.contentsOfDirectory(atPath: stored.path) {
            try FileManager.default.removeItem(at: stored.appendingPathComponent(f))
        }
        let rb = try b.sync()
        XCTAssertEqual(rb.waiting, ["Test Family X"])
        try a.sync()
        try b.sync()
        XCTAssertEqual(b.files(), ["X.otf"])
    }
}

extension SyncEngineTests {
    func testDuplicateFilesAreReportedAndRemovedWithoutAffectingOtherMac() throws {
        try a.add("Aeonik-Regular.otf", TestFont.make("Aeonik-Regular", version: "Version 2.000", revision: 2))
        try a.add("Aeonik-Regular 2.otf", TestFont.make("Aeonik-Regular", version: "Version 1.000", revision: 1, salt: "oud"))
        let ra = try a.sync()
        XCTAssertEqual(ra.duplicateFiles.map(\.relativePath), ["Aeonik-Regular 2.otf"])
        XCTAssertEqual(ra.duplicateFiles.first?.keptPath, "Aeonik-Regular.otf")
        XCTAssertEqual(ra.duplicateFiles.first?.versionString, "Version 1.000")
        try b.sync()
        XCTAssertEqual(b.files(), ["Aeonik-Regular.otf"])

        // Het bestand dat de sync gebruikt, gaat nooit weg, ook niet als je erom vraagt.
        let removed = try a.engine.removeDuplicateFiles(["Aeonik-Regular 2.otf", "Aeonik-Regular.otf"])
        XCTAssertEqual(removed, ["Aeonik-Regular 2.otf"])
        XCTAssertEqual(a.files(), ["Aeonik-Regular.otf"])
        XCTAssertEqual(a.trashed, ["Aeonik-Regular 2.otf"])

        let ra2 = try a.sync()
        XCTAssertTrue(ra2.duplicateFiles.isEmpty)
        XCTAssertFalse(ra2.changedThisMac)
        XCTAssertTrue(ra2.uploaded.isEmpty)
        let rb = try b.sync()
        XCTAssertFalse(rb.changedThisMac, "de andere Mac merkt niets")
        XCTAssertEqual(b.files(), ["Aeonik-Regular.otf"])
    }
}

extension SyncEngineTests {
    private var disabledFolder: URL { a.engine.config.disabledDirectory }

    private func disabledFiles() -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: disabledFolder.path)) ?? []).filter { !$0.hasPrefix(".") }.sorted()
    }

    func testDisablingKeepsFontEverywhereElseAndEnablingBringsItBack() throws {
        try a.add("Aeonik-Bold.otf", TestFont.make("Aeonik-Bold"))
        try a.sync(); try b.sync()

        XCTAssertEqual(try a.engine.setDisabled(["Aeonik-Bold"], true), ["Aeonik-Bold"])
        XCTAssertEqual(a.files(), [])
        XCTAssertEqual(disabledFiles(), ["Aeonik-Bold.otf"])

        let ra = try a.sync()
        XCTAssertTrue(ra.removed.isEmpty)
        XCTAssertTrue(ra.installed.isEmpty, "een uitgezet font komt niet vanzelf terug")
        XCTAssertEqual(a.files(), [])
        XCTAssertEqual(ra.localFonts.map(\.key), ["Aeonik-Bold"])
        XCTAssertEqual(ra.localFonts.first?.disabled, true)
        XCTAssertTrue(ra.trash.isEmpty, "uitzetten is geen verwijderen")
        let rb = try b.sync()
        XCTAssertFalse(rb.changedThisMac, "de andere Mac merkt niets")
        XCTAssertEqual(b.files(), ["Aeonik-Bold.otf"])

        XCTAssertEqual(try a.engine.setDisabled(["Aeonik-Bold"], false), ["Aeonik-Bold"])
        XCTAssertEqual(a.files(), ["Aeonik-Bold.otf"])
        XCTAssertEqual(disabledFiles(), [])
        let ra2 = try a.sync()
        XCTAssertFalse(ra2.changedThisMac)
        XCTAssertTrue(ra2.uploaded.isEmpty)
        XCTAssertEqual(ra2.localFonts.first?.disabled, false)
        XCTAssertFalse(try b.sync().changedThisMac)
    }

    func testNewerVersionArrivesWhenFontIsTurnedBackOn() throws {
        try a.add("X.otf", TestFont.make("X", version: "Version 1.000", revision: 1))
        try a.sync(); try b.sync()
        try a.engine.setDisabled(["X"], true)
        try a.sync()

        try b.remove("X.otf")
        try b.add("X.otf", TestFont.make("X", version: "Version 2.000", revision: 2))
        try b.sync()
        let ra = try a.sync()
        XCTAssertTrue(ra.installed.isEmpty && ra.replaced.isEmpty, "uit blijft uit")
        XCTAssertEqual(a.files(), [])

        try a.engine.setDisabled(["X"], false)
        let ra2 = try a.sync()
        XCTAssertEqual(ra2.replaced, ["Test Family X"])
        XCTAssertEqual(a.data("X.otf"), b.data("X.otf"))
        XCTAssertFalse(try b.sync().changedThisMac, "de oude versie gaat niet terug naar de andere Mac")
        XCTAssertEqual(try FontParser.parse(b.data("X.otf")!).versionString, "Version 2.000")
    }

    func testDeletingElsewhereAlsoRemovesTheDisabledCopy() throws {
        try a.add("X.otf", TestFont.make("X"))
        try a.sync(); try b.sync()
        try a.engine.setDisabled(["X"], true)
        try a.sync()
        try b.remove("X.otf")
        try b.sync()
        let ra = try a.sync()
        XCTAssertEqual(ra.removed, ["Test Family X"])
        XCTAssertEqual(disabledFiles(), [])
        XCTAssertTrue(ra.localFonts.isEmpty)
    }

    func testThrowingAwayADisabledFontDeletesIt() throws {
        try a.add("X.otf", TestFont.make("X"))
        try a.sync(); try b.sync()
        try a.engine.setDisabled(["X"], true)
        try a.sync()
        try FileManager.default.removeItem(at: disabledFolder.appendingPathComponent("X.otf"))
        try a.sync()
        let rb = try b.sync()
        XCTAssertEqual(rb.removed, ["Test Family X"])
    }

    func testDisabledTeamFontStaysATeamFont() throws {
        let team = world.root.appendingPathComponent("iCloud/Kinsmen")
        try a.engine.joinTeam(folder: team, createWithName: "Kinsmen")
        try b.engine.joinTeam(folder: team)
        try a.add("Brand.otf", TestFont.make("Brand-Regular"))
        try a.sync()
        let teamID = try XCTUnwrap(a.engine.loadState().teams.first?.teamID)
        try a.engine.share(["Brand-Regular"], withTeam: teamID)
        try a.remove("Brand.otf")
        try a.engine.setExcluded(["Brand-Regular"], false)
        try a.sync(); try b.sync()
        XCTAssertEqual(b.files(), ["Brand.otf"])

        try b.engine.setDisabled(["Brand-Regular"], true)
        let rb = try b.sync()
        XCTAssertEqual(b.files(), [])
        XCTAssertEqual(rb.localFonts.first?.teamIDs, [teamID])
        try b.engine.setDisabled(["Brand-Regular"], false)
        let rb2 = try b.sync()
        XCTAssertTrue(rb2.uploaded.isEmpty, "weer aan: nog steeds een teamfont, niet persoonlijk")
        XCTAssertEqual(b.engine.loadState().records["Brand-Regular"]?.present ?? false, false)
    }
}

extension SyncEngineTests {
    func testDisabledFontCanBeExported() throws {
        try a.add("X.otf", TestFont.make("X"))
        try a.sync()
        try a.engine.setDisabled(["X"], true)
        let out = world.root.appendingPathComponent("export")
        let result = try a.engine.export(["X"], to: out)
        XCTAssertEqual(result.files.map(\.lastPathComponent), ["X.otf"])
        XCTAssertTrue(result.missing.isEmpty)
    }
}
