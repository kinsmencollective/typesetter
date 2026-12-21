#if os(macOS)
import AppKit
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
        stored.register(defaults: [Keys.paused: false, Keys.notifications: true])
        _paused = Published(initialValue: stored.bool(forKey: Keys.paused))
        _notificationsEnabled = Published(initialValue: stored.bool(forKey: Keys.notifications))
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
            })
        let worker = SyncWorker(engine: engine)
        self.worker = worker

        Notifier.setUp()
        configureLoginItemOnce()

        Task {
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
            if notificationsEnabled, let summary = L10n.summary(r) {
                let names = L10n.names(r.installed + r.replaced + r.removed)
                Notifier.post(title: "Typesetter", body: "\(summary): \(names)")
            }
            // Bestandsfouten altijd melden, maar dezelfde niet elke ronde opnieuw.
            let fileErrors = r.problems.filter { if case .fileError = $0 { return true } else { return false } }
            if let first = fileErrors.first {
                alertOnce(L10n.describe(first))
            } else {
                lastAlert = nil
            }
        case .failure(let error):
            let text = L10n.describe(error)
            phase = .failed(text)
            alertOnce(text)
        }

        if rerunRequested {
            rerunRequested = false
            scheduleSync(after: 1)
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

        for url in [Paths.fonts, devices] {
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

    // MARK: Demo (alleen voor schermafbeeldingen in de automatische test)

    /// Families die in de lijst open staan als die verschijnt.
    private(set) var initiallyExpandedFamilies: Set<String> = []

    func loadDemo() {
        func font(_ family: String, _ style: String, excluded: Bool = false) -> FontSummary {
            FontSummary(key: "\(family)-\(style)".replacingOccurrences(of: " ", with: ""), displayName: "\(family) \(style)",
                        family: family, versionString: "Version 2.001", fileName: "\(family)-\(style).otf", excluded: excluded)
        }
        var r = SyncReport()
        r.localFonts = ["Regular", "Italic", "Medium", "Bold", "Black"].map { font("Aeonik", $0) }
            + ["Thin", "Light", "Regular", "SemiBold", "Bold", "ExtraBold"].map { font("Archivo ExtraCondensed", $0) }
            + [font("Abril Fatface", "Regular")]
            + ["Regular", "Bold"].map { font("Aktiv Grotesk Trial", $0, excluded: true) }
            + ["Regular", "Medium"].map { font("Adyen Mono", $0, excluded: $0 == "Medium") }
        r.libraryCount = 14
        r.deviceNames = ["MacBook", "Mac mini"]
        report = r
        lastSync = Date().addingTimeInterval(-60)
        phase = .idle
        initiallyExpandedFamilies = ["Aeonik"]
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
        let url = Paths.library.appendingPathComponent("Fonts").appendingPathComponent(entry.storedName)
        NSWorkspace.shared.activateFileViewerSelecting([url])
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
