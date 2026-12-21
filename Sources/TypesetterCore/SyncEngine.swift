import Foundation

public struct SyncConfiguration {
    /// `~/Library/Fonts`
    public var fontsDirectory: URL
    /// `iCloud Drive/Typesetter`
    public var libraryRoot: URL
    /// `~/Library/Application Support/Typesetter/state.json`
    public var stateFile: URL
    public var deviceID: String
    public var deviceName: String
    /// Hoe lang iets in de prullenbak blijft.
    public var trashRetention: TimeInterval = 30 * 24 * 3600
    /// Een bestand in de bibliotheek waar niemand meer naar verwijst, wordt pas na deze tijd opgeruimd.
    /// Zo ruimen we nooit een bestand op dat een andere Mac net heeft geüpload.
    public var cleanupGracePeriod: TimeInterval = 24 * 3600

    public init(fontsDirectory: URL, libraryRoot: URL, stateFile: URL, deviceID: String, deviceName: String) {
        self.fontsDirectory = fontsDirectory
        self.libraryRoot = libraryRoot
        self.stateFile = stateFile
        self.deviceID = deviceID
        self.deviceName = deviceName
    }
}

public enum SyncError: Error, Equatable, Sendable {
    /// De Fonts-map lijkt leeg terwijl er eerder fonts in stonden.
    case fontsFolderLooksEmpty
}

/// Eén sync-ronde: kijk wat er op deze Mac veranderd is, vergelijk met de andere Macs,
/// en breng deze Mac en de bibliotheek in lijn.
public final class SyncEngine {
    public let config: SyncConfiguration
    public let store: LibraryStore
    private let scanner = FontScanner()
    private let clock: () -> Timestamp
    private let moveToTrash: @Sendable (URL) throws -> Void
    private let fm = FileManager.default

    /// - Parameters:
    ///   - moveToTrash: haalt een font van deze Mac weg (op macOS: naar de Prullenmand van de Finder).
    ///   - requestDownload: vraagt iCloud een bestand te downloaden.
    public init(config: SyncConfiguration,
                clock: @escaping () -> Timestamp = Timestamp.now,
                moveToTrash: @escaping @Sendable (URL) throws -> Void = { try FileManager.default.removeItem(at: $0) },
                requestDownload: @escaping @Sendable (URL) -> Void = { _ in }) {
        self.config = config
        self.clock = clock
        self.moveToTrash = moveToTrash
        store = LibraryStore(root: config.libraryRoot, requestDownload: requestDownload)
    }

    // MARK: Lokale toestand

    public func loadState() -> LocalState {
        guard let data = try? Data(contentsOf: config.stateFile),
              let state = try? JSONDecoder().decode(LocalState.self, from: data) else { return LocalState() }
        return state
    }

    private func save(_ state: LocalState) throws {
        try fm.createDirectory(at: config.stateFile.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(state).write(to: config.stateFile, options: .atomic)
    }

    // MARK: Acties vanuit de app

    /// Zet "Niet syncen" aan of uit voor een font op deze Mac.
    public func setExcluded(_ key: String, _ excluded: Bool) throws {
        try setExcluded([key], excluded)
    }

    /// Zet "Niet syncen" aan of uit voor meerdere fonts tegelijk (bijvoorbeeld een hele familie).
    public func setExcluded(_ keys: [String], _ excluded: Bool) throws {
        var state = loadState()
        for key in keys {
            if excluded {
                state.excluded.insert(key)
                // Deze Mac doet geen uitspraak meer over dit font.
                state.records[key] = nil
                state.localPaths[key] = nil
            } else {
                state.excluded.remove(key)
            }
        }
        try save(state)
    }

    /// Zet een font uit de prullenbak terug op deze Mac. De volgende sync-ronde ziet het als
    /// een nieuw geïnstalleerd font en zet het weer op de andere Macs.
    public func restore(_ entry: TrashEntry) throws {
        switch store.status(ofStored: entry.storedName) {
        case .available: break
        case .notDownloaded:
            store.requestDownload(ofStored: entry.storedName)
            throw CocoaError(.fileReadNoSuchFile)
        case .missing:
            throw CocoaError(.fileReadNoSuchFile)
        }
        let data = try store.readStored(entry.storedName)
        try install(data, fileName: entry.fileName)
        var state = loadState()
        state.trash.removeAll { $0.storedName == entry.storedName }
        try save(state)
    }

    // MARK: Sync

    /// Voert een sync-ronde uit. Met `dryRun` wordt alleen uitgerekend wat er zou gebeuren
    /// (voor het overzicht bij de eerste sync); er wordt dan niets veranderd.
    public func run(dryRun: Bool = false) throws -> SyncReport {
        try store.prepare()
        let now = clock()
        let me = config.deviceName
        var state = loadState()
        var report = SyncReport()
        report.isFirstSync = !state.completedFirstSync
        report.dryRun = dryRun

        let scan = scanner.scan(config.fontsDirectory)
        let local = scan.fonts
        report.problems += scan.problems

        var records = state.records
        var trash = state.trash
        var localPaths = state.localPaths
        let excluded = state.excluded

        func addTrash(_ record: LibraryRecord, _ reason: TrashEntry.Reason) {
            trash.removeAll { $0.storedName == record.storedName }
            trash.append(TrashEntry(record: record, reason: reason, at: now, by: me))
        }

        // 1. Wat is er op deze Mac veranderd sinds de vorige ronde?
        for (key, font) in local.sorted(by: { $0.key < $1.key }) where !excluded.contains(key) {
            if let record = records[key], record.present, record.sha256 == font.sha256 {
                localPaths[key] = font.relativePath
                continue
            }
            if let old = records[key], old.present {
                addTrash(old, .replaced) // met de hand vervangen door een ander bestand
            }
            // Bij de eerste sync telt het moment van installeren, zodat oude fonts een
            // latere verwijdering op een andere Mac niet ongedaan maken.
            let changedAt = report.isFirstSync ? min(font.fileDate, now) : now
            records[key] = LibraryRecord(
                key: key, present: true, sha256: font.sha256, fileName: font.fileName,
                version: font.info.version, versionString: font.info.versionString,
                family: font.info.familyName, displayName: font.info.fullName,
                changedAt: changedAt, changedBy: me)
            localPaths[key] = font.relativePath
        }
        let presentBefore = records.values.filter(\.present).count
        if local.isEmpty && presentBefore >= 5 {
            // Waarschijnlijk is de Fonts-map (tijdelijk) niet leesbaar. Liever niets doen
            // dan al je fonts op alle Macs verwijderen.
            throw SyncError.fontsFolderLooksEmpty
        }
        for (key, record) in records where record.present && local[key] == nil && !excluded.contains(key) {
            // Bestand staat er nog maar is even niet leesbaar: niet als verwijderd zien.
            if let path = localPaths[key], scan.unreadablePaths.contains(path) { continue }
            var deleted = record
            deleted.present = false
            deleted.changedAt = now
            deleted.changedBy = me
            records[key] = deleted
            localPaths[key] = nil
            addTrash(record, .deleted)
        }

        // 2. Wat weten de andere Macs?
        let read = store.readManifests()
        let others = read.manifests.filter { $0.deviceID != config.deviceID }
        report.problems += read.problems

        // 3. Per font de winnaar bepalen en deze Mac daarop aanpassen.
        var allKeys = Set(records.keys)
        for manifest in others { allKeys.formUnion(manifest.records.keys) }

        for key in allKeys.sorted() where !excluded.contains(key) {
            var candidates = others.compactMap { $0.records[key] }
            if let own = records[key] { candidates.append(own) }
            guard let winner = Resolver.winner(of: candidates) else { continue }
            let font = local[key]

            if !winner.present {
                if let font {
                    report.removed.append(winner.displayName)
                    if !dryRun {
                        do {
                            try moveToTrash(font.url)
                            // Ook eventuele dubbele bestanden, anders komt het font de volgende ronde terug.
                            for extra in scan.duplicates[key] ?? [] { try moveToTrash(extra.url) }
                        } catch {
                            report.problems.append(.fileError(name: font.fileName, message: error.localizedDescription))
                            continue
                        }
                    }
                    if let own = records[key], own.present { addTrash(own, .deleted) }
                    localPaths[key] = nil
                }
                records[key] = winner
                continue
            }

            if let font, font.sha256 == winner.sha256 {
                // Deze Mac heeft precies de winnende versie. Staat hij ook in de bibliotheek?
                if store.status(ofStored: winner.storedName) == .missing {
                    report.uploaded.append(winner.displayName)
                    if !dryRun {
                        do {
                            try store.upload(from: font.url, as: winner.storedName)
                        } catch {
                            report.problems.append(.fileError(name: font.fileName, message: error.localizedDescription))
                            continue
                        }
                    }
                }
                records[key] = winner
                localPaths[key] = font.relativePath
                continue
            }

            // De winnende versie moet uit de bibliotheek op deze Mac komen.
            guard store.status(ofStored: winner.storedName) == .available else {
                store.requestDownload(ofStored: winner.storedName)
                report.waiting.append(winner.displayName)
                continue
            }
            if font != nil { report.replaced.append(winner.displayName) } else { report.installed.append(winner.displayName) }
            if dryRun { continue }

            do {
                let data = try store.readStored(winner.storedName)
                guard Hashing.sha256Hex(data) == winner.sha256 else {
                    // Nog niet helemaal binnen uit iCloud: volgende ronde opnieuw.
                    report.problems.append(.checksumMismatch(name: winner.displayName))
                    store.requestDownload(ofStored: winner.storedName)
                    continue
                }
                if let font {
                    try moveToTrash(font.url)
                    if let own = records[key], own.present { addTrash(own, .replaced) }
                }
                localPaths[key] = try install(data, fileName: winner.fileName)
                records[key] = winner
            } catch {
                report.problems.append(.fileError(name: winner.fileName, message: error.localizedDescription))
            }
        }

        // 4. Prullenbak: oude items vergeten.
        let cutoff = now.adding(seconds: -config.trashRetention)
        trash.removeAll { $0.removedAt < cutoff }

        let ownManifest = DeviceManifest(format: DeviceManifest.currentFormat, deviceID: config.deviceID,
                                         deviceName: me, updatedAt: now, records: records, trash: trash)
        let everyone = others + [ownManifest]

        // Rapport voor de app.
        var winners: [String: LibraryRecord] = [:]
        for key in allKeys {
            if let w = Resolver.winner(of: everyone.compactMap { $0.records[key] }) { winners[key] = w }
        }
        report.libraryCount = winners.values.filter(\.present).count
        report.deviceNames = everyone.map(\.deviceName).sorted()
        report.localFonts = local.values.map { font in
            FontSummary(key: font.key, displayName: font.info.fullName, family: font.info.familyName,
                        versionString: font.info.versionString, fileName: font.fileName,
                        excluded: excluded.contains(font.key))
        }.sorted { $0.displayName.localizedStandardCompare($1.displayName) == .orderedAscending }
        report.trash = trashListing(everyone, winners: winners, since: cutoff)

        if dryRun { return report }

        // 5. Opslaan en publiceren.
        state.records = records
        state.trash = trash
        state.localPaths = localPaths
        state.completedFirstSync = true
        try save(state)
        try store.write(ownManifest)

        // 6. Bestanden in de bibliotheek opruimen waar niemand meer naar verwijst.
        var referenced = Set<String>()
        for manifest in everyone {
            for record in manifest.records.values where record.present { referenced.insert(record.storedName) }
            for entry in manifest.trash where entry.removedAt >= cutoff { referenced.insert(entry.storedName) }
        }
        let graceCutoff = now.adding(seconds: -config.cleanupGracePeriod).date
        for file in store.storedFiles() where !referenced.contains(file.name) && file.modified < graceCutoff {
            store.deleteStored(at: file.url)
        }

        return report
    }

    // MARK: Hulpjes

    /// Alle prullenbak-items van alle Macs, zonder dubbele en zonder fonts die er inmiddels weer zijn.
    private func trashListing(_ manifests: [DeviceManifest], winners: [String: LibraryRecord], since cutoff: Timestamp) -> [TrashEntry] {
        var byName: [String: TrashEntry] = [:]
        for entry in manifests.flatMap(\.trash) where entry.removedAt >= cutoff {
            if let w = winners[entry.key], w.present, w.storedName == entry.storedName { continue }
            if let existing = byName[entry.storedName], existing.removedAt >= entry.removedAt { continue }
            byName[entry.storedName] = entry
        }
        return byName.values.sorted { $0.removedAt > $1.removedAt }
    }

    /// Zet een font in de Fonts-map. Eerst als verborgen tijdelijk bestand, zodat macOS
    /// nooit een half bestand ziet.
    /// - Returns: het pad relatief aan de Fonts-map.
    @discardableResult
    private func install(_ data: Data, fileName: String) throws -> String {
        try fm.createDirectory(at: config.fontsDirectory, withIntermediateDirectories: true)
        let name = availableName(for: fileName)
        let temp = config.fontsDirectory.appendingPathComponent(".typesetter-\(UUID().uuidString)")
        try data.write(to: temp)
        do {
            try fm.moveItem(at: temp, to: config.fontsDirectory.appendingPathComponent(name))
        } catch {
            try? fm.removeItem(at: temp)
            throw error
        }
        return name
    }

    /// "Font.otf", of "Font 2.otf" als die naam al bezet is.
    private func availableName(for fileName: String) -> String {
        let ext = (fileName as NSString).pathExtension
        let base = (fileName as NSString).deletingPathExtension
        var candidate = fileName
        var n = 2
        while fm.fileExists(atPath: config.fontsDirectory.appendingPathComponent(candidate).path) {
            candidate = ext.isEmpty ? "\(base) \(n)" : "\(base) \(n).\(ext)"
            n += 1
        }
        return candidate
    }
}
