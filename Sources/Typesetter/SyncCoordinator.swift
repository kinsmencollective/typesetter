#if os(macOS)
import AppKit
import UniformTypeIdentifiers
import SwiftUI
import TypesetterCore

/// Voert het echte werk één voor één uit, buiten de hoofdthread.
actor SyncWorker {
    private let engine: SyncEngine

    init(engine: SyncEngine) { self.engine = engine }

    func run(dryRun: Bool) throws -> SyncReport { try engine.run(dryRun: dryRun) }
    func setExcluded(_ keys: [String], _ excluded: Bool) throws { try engine.setExcluded(keys, excluded) }
    func restore(_ entry: TrashEntry) throws { try engine.restore(entry) }
    func hasCompletedFirstSync() -> Bool { engine.loadState().completedFirstSync }

    func joinTeam(folder: URL, name: String?) throws -> TeamMembership { try engine.joinTeam(folder: folder, createWithName: name) }
    func leaveTeam(_ id: String) throws -> [String] { try engine.leaveTeam(id) }
    func relocateTeam(_ id: String, to folder: URL) throws -> TeamMembership { try engine.relocateTeam(id, to: folder) }
    func share(_ keys: [String], teamID: String, client: String?) throws { try engine.share(keys, withTeam: teamID, client: client) }
    func shareFiles(_ urls: [URL], teamID: String, client: String?) throws -> (shared: [String], skipped: [String]) {
        try engine.shareFiles(urls, withTeam: teamID, client: client)
    }
    func setClient(_ client: String?, keys: [String], teamID: String) throws { try engine.setClient(client, for: keys, inTeam: teamID) }
    func remove(_ keys: [String], teamID: String) throws { try engine.remove(keys, fromTeam: teamID) }

    func export(_ keys: [String], to folder: URL) throws -> ExportResult { try engine.export(keys, to: folder) }

    func makePrimary() throws { try engine.makePrimary() }
    func useMergeMode() throws { try engine.useMergeMode() }
    func removeLocalOnlyFonts(_ keys: [String]) throws -> [String] { try engine.removeLocalOnlyFonts(keys) }
    func removeDuplicateFiles(_ paths: [String]) throws -> [String] { try engine.removeDuplicateFiles(paths) }
    func setDisabled(_ keys: [String], _ disabled: Bool) throws -> [String] { try engine.setDisabled(keys, disabled) }
}

/// Bepaalt wanneer er gesynct wordt en houdt bij wat de app laat zien.
@MainActor
final class SyncCoordinator: ObservableObject {
    enum Phase: Equatable {
        case starting
        /// iCloud Drive staat niet aan op deze Mac.
        case noICloud
        /// Het overzicht van de eerste sync wacht op akkoord.
        case awaitingFirstSync
        case idle
        case syncing
        case failed(String)
    }

    private enum Keys {
        static let paused = "paused"
        static let notifications = "notifications"
        static let loginItemConfigured = "loginItemConfigured"
    }

    @Published private(set) var phase: Phase = .starting
    /// Uitkomst van de laatste echte sync-ronde.
    @Published private(set) var report: SyncReport?
    /// Overzicht van de eerste sync (proefronde), zolang die nog niet bevestigd is.
    @Published private(set) var preview: SyncReport?
    @Published private(set) var lastSync: Date?
    @Published private(set) var launchAtLogin = LoginItem.isEnabled
    @Published private(set) var message: String?

    @Published var paused: Bool {
        didSet {
            defaults.set(paused, forKey: Keys.paused)
            if !paused { scheduleSync(after: 0.5) }
        }
    }

    @Published var notificationsEnabled: Bool {
        didSet { defaults.set(notificationsEnabled, forKey: Keys.notifications) }
    }

    /// Je eigen Font Book-collecties meesyncen.
    @Published var syncCollections: Bool {
        didSet {
            defaults.set(syncCollections, forKey: FontBookCollections.enabledKey)
            if syncCollections { syncNow(manual: true) }
        }
    }

    let deviceName = DeviceIdentity.name

    private let defaults = UserDefaults.standard
    private var worker: SyncWorker?
    private var firstSyncConfirmed = false
    private var isRunning = false
    private var rerunRequested = false
    private var quietUntil = Date.distantPast
    private var debounceTask: Task<Void, Never>?
    private var watchers: [FolderWatcher] = []
    private var timer: Timer?
    private var wakeObserver: NSObjectProtocol?
    private var lastAlert: String?
    private lazy var firstSyncWindow = FirstSyncWindow()

    init() {
        let stored = UserDefaults.standard
        stored.register(defaults: [Keys.paused: false, Keys.notifications: true, FontBookCollections.enabledKey: true])
        _paused = Published(initialValue: stored.bool(forKey: Keys.paused))
        _notificationsEnabled = Published(initialValue: stored.bool(forKey: Keys.notifications))
        _syncCollections = Published(initialValue: stored.bool(forKey: FontBookCollections.enabledKey))
    }

    // MARK: Wat de app laat zien

    /// Fonts op deze Mac: van de laatste sync, of van het overzicht als de eerste sync nog moet.
    var localFonts: [FontSummary] { (report ?? preview)?.localFonts ?? [] }
    var trash: [TrashEntry] { report?.trash ?? [] }

    var menuBarSymbol: String {
        switch phase {
        case .failed, .noICloud: return "exclamationmark.triangle"
        case .awaitingFirstSync: return "textformat.alt"
        default: return paused ? "pause.circle" : "textformat"
        }
    }

    // MARK: Opstarten

    func start() {
        guard worker == nil else { return }
        guard FileManager.default.fileExists(atPath: Paths.iCloudDrive.path) else {
            phase = .noICloud
            return
        }

        let config = SyncConfiguration(fontsDirectory: Paths.fonts, libraryRoot: Paths.library,
                                       stateFile: Paths.stateFile, deviceID: DeviceIdentity.id(),
                                       deviceName: deviceName)
        let engine = SyncEngine(
            config: config,
            moveToTrash: { url in
                // Naar de Prullenmand van de Finder, zodat je hem ook daar nog terug kunt halen.
                try FileManager.default.trashItem(at: url, resultingItemURL: nil)
            },
            requestDownload: { url in
                try? FileManager.default.startDownloadingUbiquitousItem(at: url)
            },
            collections: FontBookCollections())
        engine.log = { SyncLog.write($0) }
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
        SyncLog.write("Typesetter \(version) start op \(deviceName)")
        let worker = SyncWorker(engine: engine)
        self.worker = worker

        Notifier.setUp()
        configureLoginItemOnce()

        Task {
            await runTestHookJoinTeam(worker)
            if await worker.hasCompletedFirstSync() {
                firstSyncConfirmed = true
                beginAutomaticSync()
                syncNow(manual: true)
            } else {
                makePreview(showWindow: true)
            }
        }
    }

    func retryStart() {
        worker = nil
        phase = .starting
        start()
    }

    private func configureLoginItemOnce() {
        guard LoginItem.isAvailable, !defaults.bool(forKey: Keys.loginItemConfigured) else { return }
        defaults.set(true, forKey: Keys.loginItemConfigured)
        setLaunchAtLogin(true)
    }

    // MARK: Eerste sync

    private func makePreview(showWindow: Bool) {
        guard let worker else { return }
        phase = .syncing
        Task {
            do {
                preview = try await worker.run(dryRun: true)
                phase = .awaitingFirstSync
                // Alleen voor de automatische test op GitHub: eerste sync meteen bevestigen.
                if ProcessInfo.processInfo.environment["TYPESETTER_AUTO_CONFIRM"] == "1" {
                    confirmFirstSync()
                    return
                }
                if showWindow { firstSyncWindow.show(coordinator: self) }
            } catch {
                phase = .failed(L10n.describe(error))
            }
        }
    }

    func showFirstSyncOverview() {
        if preview == nil { makePreview(showWindow: true) } else { firstSyncWindow.show(coordinator: self) }
    }

    func confirmFirstSync() {
        firstSyncConfirmed = true
        firstSyncWindow.close()
        phase = .idle
        beginAutomaticSync()
        syncNow(manual: true)
    }

    func postponeFirstSync() {
        firstSyncWindow.close()
    }

    // MARK: Syncen

    func syncNow(manual: Bool = false) {
        guard let worker else {
            if phase == .noICloud { retryStart() }
            return
        }
        guard firstSyncConfirmed else {
            if manual { showFirstSyncOverview() }
            return
        }
        if paused && !manual { return }
        if isRunning {
            rerunRequested = true
            return
        }

        isRunning = true
        phase = .syncing
        Task {
            do {
                finish(.success(try await worker.run(dryRun: false)))
            } catch {
                finish(.failure(error))
            }
        }
    }

    private func finish(_ result: Result<SyncReport, Error>) {
        isRunning = false
        // Onze eigen wijzigingen in de mappen niet als nieuwe aanleiding zien.
        quietUntil = Date().addingTimeInterval(3)

        switch result {
        case .success(let r):
            report = r
            preview = nil
            lastSync = Date()
            phase = .idle
            FontCollections.update(for: r.teams)
            runTestHookShareAll(r)
            runTestHookExport(r)
            runTestHookToggle(r)
            recordActivity(r)
            if notificationsEnabled, let summary = L10n.summary(r) {
                let names = L10n.names(r.installed + r.replaced + r.removed)
                Notifier.post(title: "Typesetter", body: names.isEmpty ? summary : "\(summary): \(names)")
            }
            // Bestandsfouten altijd melden, maar dezelfde niet elke ronde opnieuw.
            for problem in r.problems { SyncLog.write("aandachtspunt: \(L10n.describe(problem))") }
            let fileErrors = r.problems.filter { if case .fileError = $0 { return true } else { return false } }
            if let first = fileErrors.first {
                alertOnce(L10n.describe(first))
            } else {
                lastAlert = nil
            }
        case .failure(let error):
            let text = L10n.describe(error)
            SyncLog.write("fout: \(error)")
            phase = .failed(text)
            alertOnce(text)
        }

        if rerunRequested {
            rerunRequested = false
            scheduleSync(after: 1)
        }
    }

    /// Zet wat deze sync deed in de Activiteit-kolom (niet bij de eerste sync, dan zou alles tegelijk binnenkomen).
    private func recordActivity(_ r: SyncReport) {
        guard !r.isFirstSync, !r.dryRun else { return }
        let activity = ActivityStore.shared
        let incoming = r.installed + r.replaced
        if !incoming.isEmpty {
            activity.record(.received, L10n.t("Fonts binnengekomen", "Fonts arrived"), L10n.names(incoming), count: incoming.count)
        }
        if !r.uploaded.isEmpty {
            activity.record(.sent, L10n.t("Gesynct naar je andere Mac", "Synced to your other Mac"), L10n.names(r.uploaded), count: r.uploaded.count)
        }
        if !r.removed.isEmpty {
            activity.record(.removed, L10n.t("Van deze Mac gehaald", "Removed from this Mac"), L10n.names(r.removed), count: r.removed.count)
        }
    }

    private func alertOnce(_ text: String) {
        guard text != lastAlert else { return }
        lastAlert = text
        Notifier.post(title: L10n.t("Typesetter: er ging iets mis", "Typesetter: something went wrong"), body: text)
    }

    private func scheduleSync(after delay: TimeInterval = 3) {
        guard worker != nil, firstSyncConfirmed, !paused else { return }
        debounceTask?.cancel()
        debounceTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            guard !Task.isCancelled else { return }
            self?.syncNow()
        }
    }

    private func folderChanged() {
        guard !isRunning, Date() >= quietUntil else { return }
        scheduleSync()
    }

    private func beginAutomaticSync() {
        guard watchers.isEmpty else { return }
        let devices = Paths.library.appendingPathComponent("Devices", isDirectory: true)
        try? FileManager.default.createDirectory(at: Paths.fonts, withIntermediateDirectories: true)
        try? FileManager.default.createDirectory(at: devices, withIntermediateDirectories: true)

        try? FileManager.default.createDirectory(at: FontBookCollections.folder, withIntermediateDirectories: true)
        for url in [Paths.fonts, devices, FontBookCollections.folder] {
            if let watcher = FolderWatcher(url: url, onChange: { [weak self] in
                Task { @MainActor in self?.folderChanged() }
            }) {
                watchers.append(watcher)
            }
        }
        // Vangnet: elke 5 minuten, ook als een wijziging gemist is.
        timer = Timer.scheduledTimer(withTimeInterval: 300, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.syncNow() }
        }
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.scheduleSync(after: 15) }
        }
    }

    // MARK: Acties

    func setExcluded(_ key: String, _ excluded: Bool) {
        setExcluded([key], excluded)
    }

    /// "Niet syncen" voor één of meer fonts, bijvoorbeeld een hele familie.
    func setExcluded(_ keys: [String], _ excluded: Bool) {
        let keySet = Set(keys)
        func mark(_ r: SyncReport?) -> SyncReport? {
            guard var r else { return nil }
            for i in r.localFonts.indices where keySet.contains(r.localFonts[i].key) {
                r.localFonts[i].excluded = excluded
            }
            return r
        }
        report = mark(report)
        preview = mark(preview)
        guard let worker else { return }
        Task {
            do {
                try await worker.setExcluded(keys, excluded)
            } catch {
                message = L10n.describe(error)
                return
            }
            if firstSyncConfirmed {
                syncNow(manual: true)
            } else {
                makePreview(showWindow: false)
            }
        }
    }

    // MARK: Exporteren

    /// De gesyncte collecties, op naam gesorteerd, met de fonts op deze Mac die erbij horen.
    var exportableCollections: [(name: String, keys: [String], unmatched: [String])] {
        let fonts = localFonts
        return (report?.collections ?? [:]).keys.sorted { $0.localizedStandardCompare($1) == .orderedAscending }.map { name in
            let match = CollectionMatcher.match(report?.collections[name] ?? [], in: fonts)
            return (name, match.keys, match.unmatched)
        }
    }

    func exportCollection(_ name: String, asZip: Bool) {
        guard let collection = exportableCollections.first(where: { $0.name == name }) else { return }
        export(collection.keys, name: name, asZip: asZip, skipped: collection.unmatched.map(CollectionMatcher.displayName(of:)))
    }

    /// Exporteert de originele fontbestanden naar een map die je kiest, of als zip-bestand.
    /// - Parameters:
    ///   - name: naam van het font, de familie of de collectie. Bij meer dan één bestand komt alles in een map met die naam.
    ///   - skipped: leden van een collectie die niet op deze Mac staan (meestal systeemfonts).
    func export(_ keys: [String], name: String, asZip: Bool, skipped: [String] = []) {
        guard let worker else { return }
        guard !keys.isEmpty else {
            message = L10n.t("\(name) heeft geen fonts op deze Mac die je kunt exporteren. Systeemfonts van macOS gaan niet mee.",
                             "\(name) has no fonts on this Mac that can be exported. macOS system fonts aren't included.")
            return
        }
        let safeName = Self.fileSafe(name)
        NSApp.activate()
        let destination: URL
        if asZip {
            let panel = NSSavePanel()
            panel.nameFieldStringValue = "\(safeName).zip"
            panel.allowedContentTypes = [.zip]
            panel.canCreateDirectories = true
            panel.directoryURL = FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first
            panel.message = L10n.t("Waar wil je het zip-bestand bewaren?", "Where do you want to save the zip file?")
            guard panel.runModal() == .OK, let url = panel.url else { return }
            destination = url
        } else {
            let panel = NSOpenPanel()
            panel.canChooseDirectories = true
            panel.canChooseFiles = false
            panel.canCreateDirectories = true
            panel.allowsMultipleSelection = false
            panel.directoryURL = FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first
            panel.prompt = L10n.t("Exporteer", "Export")
            panel.message = keys.count == 1
                ? L10n.t("Kies de map waarin het fontbestand komt.", "Choose the folder for the font file.")
                : L10n.t("Kies een map. Typesetter maakt daarin een map \"\(safeName)\" met de fontbestanden.",
                         "Choose a folder. Typesetter creates a folder \"\(safeName)\" in it with the font files.")
            guard panel.runModal() == .OK, let url = panel.url else { return }
            destination = url
        }

        Task {
            do {
                let fm = FileManager.default
                let result: ExportResult
                var shown: [URL]
                if asZip {
                    let temp = fm.temporaryDirectory.appendingPathComponent("typesetter-export-\(UUID().uuidString)")
                    defer { try? fm.removeItem(at: temp) }
                    let folder = temp.appendingPathComponent(safeName)
                    result = try await worker.export(keys, to: folder)
                    if !result.files.isEmpty {
                        try? fm.removeItem(at: destination)
                        try Self.zip(folder, to: destination)
                    }
                    shown = [destination]
                } else {
                    let folder = keys.count == 1 ? destination : Self.uniqueFolder(in: destination, name: safeName)
                    result = try await worker.export(keys, to: folder)
                    shown = keys.count == 1 ? result.files : [folder]
                }
                guard !result.files.isEmpty else {
                    message = L10n.t("Er is niets geëxporteerd: de fontbestanden zijn niet gevonden.",
                                     "Nothing was exported: the font files weren't found.")
                    return
                }
                var text = L10n.t("\(L10n.fonts(result.files.count)) geëxporteerd.", "Exported \(L10n.fonts(result.files.count)).")
                let notFound = skipped + result.missing
                if !notFound.isEmpty {
                    text += L10n.t(" Niet meegenomen (systeemfont of niet op deze Mac): \(L10n.names(notFound)).",
                                   " Not included (system font or not on this Mac): \(L10n.names(notFound)).")
                }
                message = text
                SyncLog.write("export: \(result.files.count) bestanden naar \(destination.path)")
                if !shown.isEmpty { NSWorkspace.shared.activateFileViewerSelecting(shown) }
            } catch {
                message = L10n.t("Exporteren lukte niet: \(error.localizedDescription)", "Export failed: \(error.localizedDescription)")
            }
        }
    }

    /// Alleen voor de automatische test op GitHub: fonts die met "E2E-Toggle" beginnen uitzetten, en 40 seconden
    /// later weer aanzetten.
    private var toggleStage = 0

    private func runTestHookToggle(_ r: SyncReport) {
        guard ProcessInfo.processInfo.environment["TYPESETTER_E2E_TOGGLE"] == "1" else { return }
        let fonts = r.localFonts.filter { $0.fileName.hasPrefix("E2E-Toggle") }
        guard !fonts.isEmpty else { return }
        let keys = fonts.map(\.key)
        if toggleStage == 0, fonts.allSatisfy({ !$0.disabled }) {
            toggleStage = 1
            SyncLog.write("e2e-toggle: uitzetten")
            Task { _ = await setActive(keys, false) }
        } else if toggleStage == 1, fonts.allSatisfy(\.disabled) {
            toggleStage = 2
            SyncLog.write("e2e-toggle: staat uit, over 40 s weer aan")
            DispatchQueue.main.asyncAfter(deadline: .now() + 40) {
                Task { @MainActor in
                    SyncLog.write("e2e-toggle: aanzetten")
                    _ = await self.setActive(keys, true)
                }
            }
        }
    }

    /// Alleen voor de automatische test op GitHub: alle fonts op deze Mac als zip exporteren, zonder vensters.
    private var didExportForTest = false

    private func runTestHookExport(_ r: SyncReport) {
        guard let path = ProcessInfo.processInfo.environment["TYPESETTER_E2E_EXPORT"], !didExportForTest,
              let worker, !r.localFonts.isEmpty else { return }
        didExportForTest = true
        Task {
            let temp = FileManager.default.temporaryDirectory.appendingPathComponent("typesetter-e2e-\(UUID().uuidString)/E2E Export")
            do {
                let result = try await worker.export(r.localFonts.map(\.key), to: temp)
                try Self.zip(temp, to: URL(fileURLWithPath: path))
                SyncLog.write("e2e-export: \(result.files.count) bestanden, \(result.missing.count) niet gevonden")
            } catch {
                SyncLog.write("e2e-export mislukt: \(error)")
            }
        }
    }

    /// Geen tekens die in een bestandsnaam niet mogen.
    private static func fileSafe(_ name: String) -> String {
        let cleaned = name.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? "Fonts" : cleaned
    }

    private static func uniqueFolder(in parent: URL, name: String) -> URL {
        var candidate = parent.appendingPathComponent(name, isDirectory: true)
        var n = 2
        while FileManager.default.fileExists(atPath: candidate.path) {
            candidate = parent.appendingPathComponent("\(name) \(n)", isDirectory: true)
            n += 1
        }
        return candidate
    }

    /// Maakt een zip zoals de Finder dat doet ("Comprimeer").
    private static func zip(_ folder: URL, to destination: URL) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        process.arguments = ["-c", "-k", "--sequesterRsrc", "--keepParent", folder.path, destination.path]
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            throw NSError(domain: "Typesetter", code: Int(process.terminationStatus),
                          userInfo: [NSLocalizedDescriptionKey: L10n.t("het zip-bestand kon niet worden gemaakt", "the zip file couldn't be created")])
        }
    }

    // MARK: Hoofd-Mac

    var mode: SyncMode? { report?.mode }
    var isPrimary: Bool { report?.isPrimary ?? false }
    var isFollower: Bool { report?.isFollower ?? false }
    var localOnlyFonts: [FontSummary] { localFonts.filter(\.localOnly) }

    func makePrimary() {
        guard let worker else { return }
        guard confirm(L10n.t("\(deviceName) de hoofd-Mac maken?", "Make \(deviceName) the main Mac?"),
                      L10n.t("Je andere Macs krijgen dan precies de fonts en collecties van deze Mac. Wat je op een andere Mac weggooit komt terug; wat je daar extra installeert blijft staan als 'alleen lokaal'.",
                             "Your other Macs then get exactly this Mac's fonts and collections. Anything you delete on another Mac comes back; anything extra you install there stays as 'this Mac only'."),
                      button: L10n.t("Maak hoofd-Mac", "Make main Mac")) else { return }
        Task {
            do {
                try await worker.makePrimary()
                syncNow(manual: true)
            } catch {
                message = L10n.describe(error)
            }
        }
    }

    func useMergeMode() {
        guard let worker else { return }
        guard confirm(L10n.t("Terug naar samenvoegen?", "Go back to merging?"),
                      L10n.t("Alle Macs delen dan weer alles met elkaar. Fonts die nu 'alleen lokaal' zijn, gaan dan ook naar je andere Macs.",
                             "All Macs share everything with each other again. Fonts that are 'this Mac only' now will also go to your other Macs."),
                      button: L10n.t("Samenvoegen", "Merge")) else { return }
        Task {
            do {
                try await worker.useMergeMode()
                syncNow(manual: true)
            } catch {
                message = L10n.describe(error)
            }
        }
    }

    /// Haalt de fonts weg die alleen op deze (volgende) Mac staan.
    func removeLocalOnlyFonts() {
        guard let worker else { return }
        let fonts = localOnlyFonts
        guard !fonts.isEmpty else { return }
        let primary = mode?.primaryName ?? L10n.t("de hoofd-Mac", "the main Mac")
        guard confirm(L10n.t("\(L10n.fonts(fonts.count)) opruimen?", "Clean up \(L10n.fonts(fonts.count))?"),
                      L10n.t("Deze fonts staan niet op \(primary) en gaan van deze Mac af (naar de Prullenmand): \(L10n.names(fonts.map(\.displayName), limit: 5)).",
                             "These fonts aren't on \(primary) and will be removed from this Mac (to the Trash): \(L10n.names(fonts.map(\.displayName), limit: 5))."),
                      button: L10n.t("Opschonen", "Clean up")) else { return }
        Task {
            do {
                let removed = try await worker.removeLocalOnlyFonts(fonts.map(\.key))
                message = L10n.t("\(L10n.fonts(removed.count)) opgeruimd.", "Cleaned up \(L10n.fonts(removed.count)).")
                syncNow(manual: true)
            } catch {
                message = L10n.describe(error)
            }
        }
    }

    /// Zet fonts op deze Mac aan of uit. Uit: weg uit je apps, maar ze blijven in je bibliotheek en op je andere Macs.
    /// - Returns: een foutmelding, of `nil`.
    func setActive(_ keys: [String], _ on: Bool) async -> String? {
        guard !keys.isEmpty else { return nil }
        if !on && keys.count > 20 {
            guard confirm(L10n.t("\(L10n.fonts(keys.count)) uitzetten?", "Turn off \(L10n.fonts(keys.count))?"),
                          L10n.t("Ze verdwijnen op deze Mac uit je apps. Ze blijven in je bibliotheek en op je andere Mac, en je zet ze hier met één klik weer aan.",
                                 "They disappear from your apps on this Mac. They stay in your library and on your other Mac, and you can turn them back on here with one click."),
                          button: L10n.t("Zet uit", "Turn off")) else { return "" }
        }
        guard let worker else { return nil }
        do {
            let changed = try await worker.setDisabled(keys, !on)
            SyncLog.write("\(on ? "aangezet" : "uitgezet"): \(changed.count) fonts")
            if !changed.isEmpty {
                ActivityStore.shared.record(on ? .turnedOn : .turnedOff, on ? L10n.t("Aangezet", "Turned on") : L10n.t("Uitgezet", "Turned off"),
                                            L10n.t("op deze Mac", "on this Mac"), count: changed.count)
            }
            syncNow()
            return nil
        } catch {
            return L10n.describe(error)
        }
    }

    /// Ruimt extra exemplaren van fonts in je Fonts-map op (naar de Prullenmand), na een vraag.
    /// - Parameter relativePaths: paden relatief aan de Fonts-map.
    /// - Returns: een melding voor in het bibliotheekvenster, of `nil` als er niets gebeurd is.
    func removeDuplicateFiles(_ relativePaths: [String]) async -> String? {
        guard !relativePaths.isEmpty else { return nil }
        let count = relativePaths.count
        let files = count == 1 ? L10n.t("1 extra bestand", "1 extra file") : L10n.t("\(count) extra bestanden", "\(count) extra files")
        guard confirm(L10n.t("\(files) opruimen?", "Clean up \(files)?"),
                      L10n.t("Ze gaan naar de Prullenmand. Het exemplaar met de hoogste versie blijft staan en de sync gebruikt alleen dat, dus je andere Mac merkt hier niets van.",
                             "They go to the Trash. The copy with the highest version stays, and sync only uses that one, so your other Mac won't notice."),
                      button: L10n.t("Opruimen", "Clean up")) else { return nil }
        guard let worker else { return L10n.t("Typesetter is nog niet klaar met opstarten.", "Typesetter hasn't finished starting.") }
        do {
            let removed = try await worker.removeDuplicateFiles(relativePaths)
            syncNow()
            return removed.count == 1 ? L10n.t("1 bestand opgeruimd.", "Cleaned up 1 file.")
                : L10n.t("\(removed.count) bestanden opgeruimd.", "Cleaned up \(removed.count) files.")
        } catch {
            return L10n.describe(error)
        }
    }

    // MARK: Demo (alleen voor schermafbeeldingen in de automatische test)

    /// Families die in de lijst open staan als die verschijnt.
    private(set) var initiallyExpandedFamilies: Set<String> = []
    /// Klantmappen die open staan als het Team-tabblad verschijnt (alleen voor schermafbeeldingen).
    private(set) var initiallyOpenClients: Set<String> = []

    /// Tabblad dat bij het openen gekozen is (alleen voor schermafbeeldingen).
    private(set) var initialTab: String?

    func loadDemo() {
        func font(_ family: String, _ style: String, excluded: Bool = false, team: Bool = false) -> FontSummary {
            FontSummary(key: "\(family)-\(style)".replacingOccurrences(of: " ", with: ""), displayName: "\(family) \(style)",
                        family: family, versionString: "Version 2.001", fileName: "\(family)-\(style).otf", excluded: excluded,
                        teamIDs: team ? ["demo"] : [], inPersonal: !team)
        }
        var r = SyncReport()
        func client(_ name: String, _ fonts: [FontSummary]) -> [FontSummary] {
            fonts.map { var f = $0; f.client = name; return f }
        }
        let teamFonts = client("Bakkerij Jansen", ["Regular", "Italic", "Medium", "Bold", "Black"].map { font("Aeonik", $0, team: true) })
            + client("Acme", ["Regular", "Bold"].map { font("Brand Sans", $0, team: true) })
            + [font("Brand Display", "Black", team: true)]
        r.teams = [TeamSummary(teamID: "demo", name: "Studio", path: "/tmp", available: true, canWrite: true,
                               fonts: teamFonts, memberNames: ["Mac mini", "MacBook", "Studio iMac"]),
                   TeamSummary(teamID: "demo2", name: "Klant X", path: "/tmp", available: true, canWrite: false,
                               fonts: [font("Brand Serif", "Regular", team: true)], memberNames: ["MacBook", "Klant X"])]
        initialTab = ProcessInfo.processInfo.environment["TYPESETTER_DEMO_TAB"]
        // De demofonts staan niet op de test-Mac; systeemfonts vallen in voor het voorbeeld.
        FontPreview.demoStandIns = ["Aeonik": "AvenirNext-Regular", "Abril Fatface": "Didot-Bold", "Adyen Mono": "Menlo-Regular",
                                    "Archivo ExtraCondensed": "Futura-CondensedMedium", "Aktiv Grotesk Trial": "HelveticaNeue",
                                    "Brand Sans": "GillSans", "Brand Display": "Copperplate-Bold", "Brand Serif": "Baskerville",
                                    "Abel Display": "Rockwell-Regular"]
        r.localFonts = teamFonts
            + ["Thin", "Light", "Regular", "SemiBold", "Bold", "ExtraBold"].map { font("Archivo ExtraCondensed", $0) }
            + [font("Abril Fatface", "Regular")]
            + ["Regular", "Bold"].map { font("Aktiv Grotesk Trial", $0, excluded: true) }
            + ["Regular", "Medium"].map { font("Adyen Mono", $0, excluded: $0 == "Medium") }
        if ProcessInfo.processInfo.environment["TYPESETTER_DEMO_FOLLOWER"] == "1" {
            // Deze Mac volgt een hoofd-Mac; twee fonts staan alleen hier.
            r.mode = SyncMode(kind: .primary, primaryDeviceID: "studio", primaryName: "Studio iMac", changedAt: Timestamp(Date()), changedBy: "Studio iMac")
            var extra = ["Regular", "Italic"].map { font("Abel Display", $0) }
            for i in extra.indices { extra[i].localOnly = true }
            r.localFonts = extra + r.localFonts
            r.localOnly = extra.map(\.displayName)
        }
        if ProcessInfo.processInfo.environment["TYPESETTER_LIBRARY_DEMO_DISABLED"] == "1" {
            // Uitgezette fonts in de bibliotheek.
            for i in r.localFonts.indices where ["Brand Sans", "Archivo ExtraCondensed", "Abril Fatface"].contains(r.localFonts[i].family) {
                r.localFonts[i].disabled = true
            }
        }
        r.collectionCount = 2
        r.collections = ["Huisstijl": ["family:Aeonik", "family:Brand Sans"], "Modern": ["family:Futura", "family:Optima"]]
        r.libraryCount = 14
        r.deviceNames = ["MacBook", "Mac mini"]
        report = r
        lastSync = Date().addingTimeInterval(-60)
        phase = .idle
        initiallyExpandedFamilies = ["Aeonik"]
        initiallyOpenClients = ["Bakkerij Jansen"]
    }

    func restore(_ entry: TrashEntry) {
        guard let worker else { return }
        Task {
            do {
                try await worker.restore(entry)
                message = nil
                syncNow(manual: true)
            } catch {
                message = L10n.t("\(entry.displayName) kon niet worden teruggezet. Mogelijk komt hij nog binnen uit iCloud; probeer het zo nog eens.",
                                 "Couldn't restore \(entry.displayName). It may still be arriving from iCloud; try again shortly.")
            }
        }
    }

    func revealInFinder(_ entry: TrashEntry) {
        let root = entry.library.flatMap { id in teams.first { $0.teamID == id } }.map { URL(fileURLWithPath: $0.path) } ?? Paths.library
        NSWorkspace.shared.activateFileViewerSelecting([root.appendingPathComponent("Fonts").appendingPathComponent(entry.storedName)])
    }

    // MARK: Teams

    var teams: [TeamSummary] { report?.teams ?? [] }

    func teamName(_ id: String) -> String { teams.first { $0.teamID == id }?.name ?? "team" }

    /// Kies een gedeelde map. Is het al een teambibliotheek, dan word je lid; anders maak je een nieuw team.
    func chooseTeamFolder() {
        guard let worker else { return }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        // Standaard in de Typesetter-map, zodat een nieuw team daar bij de rest staat.
        panel.directoryURL = FileManager.default.fileExists(atPath: Paths.library.path) ? Paths.library : Paths.iCloudDrive
        panel.prompt = L10n.t("Kies", "Choose")
        panel.message = L10n.t("Kies de gedeelde iCloud Drive-map van je team, of maak een nieuwe map.",
                               "Choose your team's shared iCloud Drive folder, or create a new folder.")
        NSApp.activate()
        guard panel.runModal() == .OK, let folder = panel.url else { return }

        var newName: String?
        let isTeam = FileManager.default.fileExists(atPath: folder.appendingPathComponent(TeamDescriptor.fileName).path)
        if !isTeam {
            guard let name = askTeamName(default: folder.lastPathComponent) else { return }
            newName = name
        }
        Task {
            do {
                let team = try await worker.joinTeam(folder: folder, name: newName)
                message = isTeam
                    ? L10n.t("Je bent lid van \(team.name). De teamfonts komen nu binnen.", "You joined \(team.name). Team fonts are on their way.")
                    : L10n.t("Team \(team.name) is gemaakt. Deel de map in de Finder met je collega's (rechtsklik → Deel).",
                             "Team \(team.name) was created. Share the folder with your colleagues in Finder (right-click → Share).")
                syncNow(manual: true)
            } catch {
                message = L10n.describe(error)
            }
        }
    }

    /// De teammap opnieuw aanwijzen (na hernoemen of verplaatsen), zonder het team te verlaten.
    func relocateTeam(_ team: TeamSummary) {
        guard let worker else { return }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        let parent = URL(fileURLWithPath: team.path).deletingLastPathComponent()
        panel.directoryURL = FileManager.default.fileExists(atPath: parent.path) ? parent : Paths.iCloudDrive
        panel.prompt = L10n.t("Kies", "Choose")
        panel.message = L10n.t("Waar staat de map van \(team.name) nu?", "Where is \(team.name)'s folder now?")
        NSApp.activate()
        guard panel.runModal() == .OK, let folder = panel.url else { return }
        Task {
            do {
                _ = try await worker.relocateTeam(team.teamID, to: folder)
                message = L10n.t("De map van \(team.name) is weer gevonden.", "\(team.name)'s folder was found again.")
                syncNow(manual: true)
            } catch {
                message = L10n.describe(error)
            }
        }
    }

    // MARK: Klanten in een team

    /// Klanten die je hebt aangemaakt en waar nog geen fonts in zitten (alleen op deze Mac, tot er iets in staat).
    /// Bewaard in de voorkeuren, zodat ze een herstart of update overleven.
    @Published private var newClients: [String: [String]] =
        UserDefaults.standard.dictionary(forKey: "emptyClients") as? [String: [String]] ?? [:] {
        didSet { UserDefaults.standard.set(newClients, forKey: "emptyClients") }
    }

    /// Alle klanten in een team, op naam.
    func clientNames(in team: TeamSummary) -> [String] {
        Array(Set(team.fonts.compactMap(\.client) + (newClients[team.teamID] ?? [])))
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    /// Lege klantmappen (nog zonder fonts).
    func emptyClients(in team: TeamSummary) -> [String] {
        let used = Set(team.fonts.compactMap(\.client))
        return (newClients[team.teamID] ?? []).filter { !used.contains($0) }
    }

    /// Nieuwe klant. Met fonts: die gaan er meteen in; zonder: een lege map om fonts op te slepen.
    func newClient(in team: TeamSummary, keys: [String] = []) {
        guard let name = askText(title: L10n.t("Nieuwe klant", "New client"),
                                 info: L10n.t("Hoe heet de klant?", "What's the client called?"),
                                 default: "", button: L10n.t("Maak klant", "Create client")) else { return }
        if keys.isEmpty {
            if !clientNames(in: team).contains(name) { newClients[team.teamID, default: []].append(name) }
            // Meteen fonts kiezen; wie annuleert, houdt een lege klantmap.
            afterMenuCloses { [weak self] in self?.addFonts(to: team, client: name) }
        } else {
            setClient(name, keys: keys, in: team)
        }
    }

    /// Nieuwe klant en meteen delen met het team (vanuit het Fonts-tabblad).
    func shareWithNewClient(_ keys: [String], with team: TeamSummary) {
        guard let name = askText(title: L10n.t("Nieuwe klant", "New client"),
                                 info: L10n.t("Hoe heet de klant?", "What's the client called?"),
                                 default: "", button: L10n.t("Deel", "Share")) else { return }
        share(keys, with: team, client: name)
    }

    /// Fonts (of mappen met fonts) kiezen en op deze Mac installeren; de sync neemt ze daarna mee.
    func installFonts() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.allowedContentTypes = [.font, .folder]
        panel.prompt = L10n.t("Installeer", "Install")
        panel.message = L10n.t("Kies fonts of mappen met fonts. Ze komen in je Fonts-map en gaan mee naar je andere Mac.",
                               "Choose fonts or folders with fonts. They go into your Fonts folder and to your other Mac.")
        NSApp.activate()
        guard panel.runModal() == .OK, !panel.urls.isEmpty else { return }
        let result = Self.install(panel.urls, into: URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Fonts"))
        SyncLog.write("fonts toegevoegd: \(result.added.count), al aanwezig: \(result.skipped.count), mislukt: \(result.failed.count)")
        if !result.added.isEmpty {
            ActivityStore.shared.record(.added, L10n.t("Fonts toegevoegd", "Fonts added"), L10n.names(result.added), count: result.added.count)
        }
        var text = result.added.isEmpty ? L10n.t("Geen nieuwe fonts toegevoegd.", "No new fonts added.")
            : L10n.t("\(L10n.fonts(result.added.count)) toegevoegd.", "\(L10n.fonts(result.added.count)) added.")
        if !result.skipped.isEmpty {
            text += L10n.t(" \(L10n.fonts(result.skipped.count)) stond(en) er al.", " \(L10n.fonts(result.skipped.count)) already there.")
        }
        if !result.failed.isEmpty {
            text += L10n.t(" Niet gelukt: \(result.failed.joined(separator: ", ")).", " Failed: \(result.failed.joined(separator: ", ")).")
        }
        message = text
        syncNow(manual: true)
    }

    /// Kopieert fontbestanden (ook uit mappen) naar de Fonts-map. Een bestand met dezelfde naam blijft staan.
    nonisolated static func install(_ urls: [URL], into folder: URL) -> (added: [String], skipped: [String], failed: [String]) {
        let fm = FileManager.default
        var files: [URL] = []
        for url in urls {
            var isDirectory: ObjCBool = false
            guard fm.fileExists(atPath: url.path, isDirectory: &isDirectory) else { continue }
            if isDirectory.boolValue {
                let items = fm.enumerator(at: url, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])
                while let item = items?.nextObject() as? URL {
                    if FontParser.supportedExtensions.contains(item.pathExtension.lowercased()) { files.append(item) }
                }
            } else if FontParser.supportedExtensions.contains(url.pathExtension.lowercased()) {
                files.append(url)
            }
        }
        try? fm.createDirectory(at: folder, withIntermediateDirectories: true)
        var added: [String] = [], skipped: [String] = [], failed: [String] = []
        for file in files {
            let target = folder.appendingPathComponent(file.lastPathComponent)
            if fm.fileExists(atPath: target.path) { skipped.append(file.lastPathComponent); continue }
            do {
                try fm.copyItem(at: file, to: target)
                added.append(file.lastPathComponent)
            } catch {
                failed.append(file.lastPathComponent)
            }
        }
        return (added, skipped, failed)
    }

    /// Klanten met hun fonts, voor snel exporteren.
    var quickExportClients: [(name: String, keys: [String])] {
        var byClient: [String: [String]] = [:]
        for team in teams { for font in team.fonts { if let client = font.client { byClient[client, default: []].append(font.key) } } }
        return byClient.map { (name: $0.key, keys: Array(Set($0.value))) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// Fonts kiezen in een venster en delen met het team, eventueel bij een klant.
    /// (Slepen vanuit de Finder lukt niet altijd: het menubalkvenster sluit als je naar de Finder gaat.)
    func addFonts(to team: TeamSummary, client: String?) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.allowedContentTypes = [.font, .folder]
        panel.prompt = L10n.t("Deel", "Share")
        panel.message = client.map { L10n.t("Kies fonts of mappen met fonts voor \($0).", "Choose fonts or folders with fonts for \($0).") }
            ?? L10n.t("Kies fonts of mappen met fonts om met \(team.name) te delen.",
                      "Choose fonts or folders with fonts to share with \(team.name).")
        NSApp.activate()
        guard panel.runModal() == .OK, !panel.urls.isEmpty else { return }
        shareFiles(panel.urls, with: team, client: client)
    }

    func setClient(_ client: String?, keys: [String], in team: TeamSummary) {
        guard let worker, !keys.isEmpty else { return }
        Task {
            do {
                try await worker.setClient(client, keys: keys, teamID: team.teamID)
                syncNow(manual: true)
            } catch {
                message = L10n.describe(error)
            }
        }
    }

    func renameClient(_ old: String, keys: [String], in team: TeamSummary) {
        guard let name = askText(title: L10n.t("Klant hernoemen", "Rename client"),
                                 info: L10n.t("Nieuwe naam voor \(old):", "New name for \(old):"),
                                 default: old, button: L10n.t("Hernoem", "Rename")), name != old else { return }
        if var pending = newClients[team.teamID], let i = pending.firstIndex(of: old) {
            pending[i] = name
            newClients[team.teamID] = pending
        }
        setClient(name, keys: keys, in: team)
    }

    func forgetEmptyClient(_ name: String, in team: TeamSummary) {
        newClients[team.teamID]?.removeAll { $0 == name }
    }

    private func askText(title: String, info: String, default value: String, button: String) -> String? {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = info
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        field.stringValue = value
        alert.accessoryView = field
        alert.addButton(withTitle: button)
        alert.addButton(withTitle: L10n.t("Annuleer", "Cancel"))
        alert.window.initialFirstResponder = field
        NSApp.activate()
        guard alert.runModal() == .alertFirstButtonReturn else { return nil }
        let text = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }

    private func askTeamName(default name: String) -> String? {
        let alert = NSAlert()
        alert.messageText = L10n.t("Nieuw team maken", "Create a new team")
        alert.informativeText = L10n.t("Deze map is nog geen teambibliotheek. Hoe heet het team?",
                                       "This folder isn't a team library yet. What's the team called?")
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        field.stringValue = name
        alert.accessoryView = field
        alert.addButton(withTitle: L10n.t("Maak team", "Create team"))
        alert.addButton(withTitle: L10n.t("Annuleer", "Cancel"))
        alert.window.initialFirstResponder = field
        NSApp.activate()
        guard alert.runModal() == .alertFirstButtonReturn else { return nil }
        let value = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? nil : value
    }

    func leaveTeam(_ team: TeamSummary) {
        guard let worker else { return }
        guard confirm(L10n.t("Team \(team.name) verlaten?", "Leave team \(team.name)?"),
                      L10n.t("Fonts die je alleen via dit team hebt, gaan van deze Mac af (naar de Prullenmand). Fonts die je zelf hebt geïnstalleerd blijven staan.",
                             "Fonts you only have through this team are removed from this Mac (to the Trash). Fonts you installed yourself stay."),
                      button: L10n.t("Verlaat team", "Leave team")) else { return }
        Task {
            do {
                let removed = try await worker.leaveTeam(team.teamID)
                message = L10n.t("Je hebt \(team.name) verlaten. \(L10n.fonts(removed.count)) van deze Mac gehaald.",
                                 "You left \(team.name). Removed \(L10n.fonts(removed.count)) from this Mac.")
                syncNow(manual: true)
            } catch {
                message = L10n.describe(error)
            }
        }
    }

    func share(_ keys: [String], with team: TeamSummary, client: String? = nil) {
        guard let worker, !keys.isEmpty else { return }
        Task {
            do {
                try await worker.share(keys, teamID: team.teamID, client: client)
                ActivityStore.shared.record(.shared, L10n.t("Gedeeld met \(team.name)", "Shared with \(team.name)"),
                                            client.map { L10n.t("bij \($0)", "under \($0)") } ?? "", count: keys.count)
                syncNow(manual: true)
            } catch {
                message = L10n.describe(error)
            }
        }
    }

    func shareFiles(_ urls: [URL], with team: TeamSummary, client: String? = nil) {
        guard let worker, !urls.isEmpty else { return }
        Task {
            do {
                let result = try await worker.shareFiles(urls, teamID: team.teamID, client: client)
                if !result.shared.isEmpty {
                    ActivityStore.shared.record(.shared, L10n.t("Gedeeld met \(team.name)", "Shared with \(team.name)"),
                                                client.map { L10n.t("bij \($0)", "under \($0)") } ?? "", count: result.shared.count)
                }
                var text = client.map { client in
                    L10n.t("\(L10n.fonts(result.shared.count)) gedeeld met \(team.name), bij \(client).",
                           "Shared \(L10n.fonts(result.shared.count)) with \(team.name), under \(client).")
                } ?? L10n.t("\(L10n.fonts(result.shared.count)) gedeeld met \(team.name).",
                            "Shared \(L10n.fonts(result.shared.count)) with \(team.name).")
                if !result.skipped.isEmpty {
                    text += L10n.t(" Overgeslagen (geen TTF/OTF): \(L10n.names(result.skipped)).",
                                   " Skipped (not TTF/OTF): \(L10n.names(result.skipped)).")
                }
                message = text
                syncNow(manual: true)
            } catch {
                message = L10n.describe(error)
            }
        }
    }

    func remove(_ keys: [String], from team: TeamSummary, displayName: String) {
        guard let worker, !keys.isEmpty else { return }
        guard confirm(L10n.t("\(displayName) uit \(team.name) halen?", "Remove \(displayName) from \(team.name)?"),
                      L10n.t("Het verdwijnt bij alle teamleden, behalve bij wie het zelf heeft geïnstalleerd. Je kunt het 30 dagen terugzetten vanuit de prullenbak.",
                             "It disappears for all team members, except those who installed it themselves. You can restore it from the trash for 30 days."),
                      button: L10n.t("Haal uit team", "Remove from team")) else { return }
        Task {
            do {
                try await worker.remove(keys, teamID: team.teamID)
                ActivityStore.shared.record(.unshared, L10n.t("Uit \(team.name) gehaald", "Removed from \(team.name)"),
                                            displayName, count: keys.count)
                syncNow(manual: true)
            } catch {
                message = L10n.describe(error)
            }
        }
    }

    func revealLog() {
        if FileManager.default.fileExists(atPath: Paths.logFile.path) {
            NSWorkspace.shared.activateFileViewerSelecting([Paths.logFile])
        } else {
            message = L10n.t("Er is nog geen logboek.", "There's no log yet.")
        }
    }

    func revealTeam(_ team: TeamSummary) {
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: team.path)])
    }

    private func confirm(_ title: String, _ text: String, button: String) -> Bool {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        alert.addButton(withTitle: button)
        alert.addButton(withTitle: L10n.t("Annuleer", "Cancel"))
        NSApp.activate()
        return alert.runModal() == .alertFirstButtonReturn
    }

    // MARK: Test-haakjes (alleen voor de automatische test op GitHub)

    private var didShareAllForTest = false

    private func runTestHookJoinTeam(_ worker: SyncWorker) async {
        guard let path = ProcessInfo.processInfo.environment["TYPESETTER_JOIN_TEAM"] else { return }
        let name = ProcessInfo.processInfo.environment["TYPESETTER_TEAM_NAME"]
        _ = try? await worker.joinTeam(folder: URL(fileURLWithPath: path, isDirectory: true), name: name)
    }

    private func runTestHookShareAll(_ r: SyncReport) {
        guard ProcessInfo.processInfo.environment["TYPESETTER_E2E_SHARE_ALL"] == "1", !didShareAllForTest,
              let team = r.teams.first else { return }
        didShareAllForTest = true
        share(r.localFonts.map(\.key), with: team)
    }

    func revealLibrary() {
        NSWorkspace.shared.activateFileViewerSelecting([Paths.library])
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            try LoginItem.set(enabled)
        } catch {
            message = L10n.t("Starten bij inloggen lukte niet: \(error.localizedDescription)",
                             "Couldn't change launch at login: \(error.localizedDescription)")
        }
        launchAtLogin = LoginItem.isEnabled
    }

    func dismissMessage() { message = nil }
}
#endif
