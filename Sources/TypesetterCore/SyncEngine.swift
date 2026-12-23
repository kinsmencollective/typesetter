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
    /// Waar uitgezette fonts staan (buiten de Fonts-map, dus niet actief): naast het state-bestand.
    public var disabledDirectory: URL

    public init(fontsDirectory: URL, libraryRoot: URL, stateFile: URL, deviceID: String, deviceName: String) {
        self.fontsDirectory = fontsDirectory
        self.libraryRoot = libraryRoot
        self.stateFile = stateFile
        disabledDirectory = stateFile.deletingLastPathComponent().appendingPathComponent("Uitgezet")
        self.deviceID = deviceID
        self.deviceName = deviceName
    }
}

public enum SyncError: Error, Equatable, Sendable {
    /// De Fonts-map lijkt leeg terwijl er eerder fonts in stonden.
    case fontsFolderLooksEmpty
    /// De gegevens van de hoofd-Mac zijn (nog) niet op deze Mac.
    case primaryUnavailable(name: String)
}

public enum TeamError: Error, Equatable, Sendable {
    /// De gekozen map is (nog) geen teambibliotheek en er is geen naam opgegeven om er een te maken.
    case notATeamFolder
    /// De gekozen map is je persoonlijke bibliotheek, een van de mappen die Typesetter daarin beheert
    /// (`Fonts`, `Devices`), of een map waar je persoonlijke bibliotheek in zit.
    case isPersonalLibrary
    case alreadyMember(name: String)
    /// De gekozen map is de teambibliotheek van een ander team.
    case differentTeam(name: String)
    case unknownTeam
    /// De teammap is niet bereikbaar.
    case unavailable(name: String)
    /// Je hebt in deze teammap alleen leesrechten.
    case readOnly(name: String)
    /// Het bestand staat (nog) niet in de bibliotheek.
    case fileNotAvailable(name: String)
}

/// Toegang tot de Font Book-collecties van deze Mac (op macOS via `NSFontCollection`).
public protocol FontCollectionStore: AnyObject {
    /// Collecties die gesynct mogen worden: naam → leden ("name:<PostScript-naam>" of "family:<familie>").
    /// `nil` als ze nu niet te lezen zijn: dan slaat de sync collecties deze ronde over.
    func readCollections() -> [String: [String]]?
    func writeCollection(_ name: String, members: [String]) throws
    func deleteCollection(_ name: String) throws
}

/// Eén sync-ronde: kijk wat er op deze Mac veranderd is, vergelijk met de andere Macs en de teams,
/// en breng deze Mac en de bibliotheken in lijn.
public final class SyncEngine {
    public let config: SyncConfiguration
    /// De persoonlijke bibliotheek.
    public let store: LibraryStore
    private let scanner = FontScanner()
    private let disabledScanner = FontScanner()
    private let clock: () -> Timestamp
    private let moveToTrash: @Sendable (URL) throws -> Void
    private let requestDownload: @Sendable (URL) -> Void
    private let collectionStore: FontCollectionStore?
    /// Logboek: wat de sync doet, om problemen te kunnen terugzien.
    public var log: (String) -> Void = { _ in }
    private let fm = FileManager.default

    /// - Parameters:
    ///   - moveToTrash: haalt een font van deze Mac weg (op macOS: naar de Prullenmand van de Finder).
    ///   - requestDownload: vraagt iCloud een bestand te downloaden.
    public init(config: SyncConfiguration,
                clock: @escaping () -> Timestamp = Timestamp.now,
                moveToTrash: @escaping @Sendable (URL) throws -> Void = { try FileManager.default.removeItem(at: $0) },
                requestDownload: @escaping @Sendable (URL) -> Void = { _ in },
                collections: FontCollectionStore? = nil) {
        self.config = config
        self.clock = clock
        self.moveToTrash = moveToTrash
        self.requestDownload = requestDownload
        collectionStore = collections
        store = LibraryStore(root: config.libraryRoot, requestDownload: requestDownload)
    }

    // MARK: Lokale toestand

    public func loadState() -> LocalState {
        guard let data = try? Data(contentsOf: config.stateFile),
              let state = try? JSONDecoder().decode(LocalState.self, from: data) else { return LocalState() }
        return state
    }

    func save(_ state: LocalState) throws {
        try fm.createDirectory(at: config.stateFile.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(state).write(to: config.stateFile, options: .atomic)
    }

    // MARK: Acties vanuit de app

    /// Zet "Niet syncen" aan of uit voor een font op deze Mac.
    public func setExcluded(_ key: String, _ excluded: Bool) throws {
        try setExcluded([key], excluded)
    }

    /// Zet "Niet syncen" aan of uit voor meerdere fonts tegelijk (bijvoorbeeld een hele familie).
    /// Geldt voor alle bibliotheken: een uitgesloten font laat Typesetter op deze Mac helemaal met rust.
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

    /// Zet een font uit de prullenbak terug. Een persoonlijk font komt terug op deze Mac (en daarna
    /// op je andere Macs); een teamfont komt terug in het team (en daarna bij alle teamleden).
    public func restore(_ entry: TrashEntry) throws {
        if let teamID = entry.library {
            let (membership, team) = try teamStore(teamID)
            guard team.canWrite(as: config.deviceID) else { throw TeamError.readOnly(name: membership.name) }
            guard team.status(ofStored: entry.storedName) != .missing else {
                throw TeamError.fileNotAvailable(name: entry.displayName)
            }
            let now = clock()
            var own = team.manifest(for: config.deviceID, deviceName: config.deviceName, now: now)
            own.records[entry.key] = LibraryRecord(
                key: entry.key, present: true, sha256: entry.sha256, fileName: entry.fileName,
                version: entry.version, versionString: entry.versionString, family: entry.family,
                displayName: entry.displayName, changedAt: now, changedBy: config.deviceName)
            own.trash.removeAll { $0.storedName == entry.storedName }
            try team.write(own)
            return
        }

        switch store.status(ofStored: entry.storedName) {
        case .available: break
        case .notDownloaded:
            store.requestDownload(ofStored: entry.storedName)
            throw TeamError.fileNotAvailable(name: entry.displayName)
        case .missing:
            throw TeamError.fileNotAvailable(name: entry.displayName)
        }
        let data = try store.readStored(entry.storedName)
        try install(data, fileName: entry.fileName)
        var state = loadState()
        state.trash.removeAll { $0.storedName == entry.storedName }
        try save(state)
    }

    // MARK: Sync-modus

    /// Maakt deze Mac de hoofd-Mac: de andere Macs volgen hem vanaf nu.
    public func makePrimary() throws {
        var state = loadState()
        state.mode = SyncMode(kind: .primary, primaryDeviceID: config.deviceID, primaryName: config.deviceName,
                              changedAt: clock(), changedBy: config.deviceName)
        try save(state)
    }

    /// Terug naar samenvoegen: alles van alle Macs komt overal.
    public func useMergeMode() throws {
        var state = loadState()
        state.mode = SyncMode(kind: .merge, changedAt: clock(), changedBy: config.deviceName)
        try save(state)
    }

    /// Op een Mac die een hoofd-Mac volgt: haalt fonts weg die de hoofd-Mac niet heeft (naar de Prullenmand).
    /// Fonts die de hoofd-Mac wél heeft, of die uit een team komen, blijven altijd staan.
    /// - Returns: de namen van de weggehaalde fonts.
    @discardableResult
    public func removeLocalOnlyFonts(_ keys: [String]) throws -> [String] {
        let state = loadState()
        guard let mode = state.mode, mode.kind == .primary, let primaryID = mode.primaryDeviceID,
              primaryID != config.deviceID else { return [] }
        guard let primary = store.readManifests().manifests.first(where: { $0.deviceID == primaryID }) else {
            throw SyncError.primaryUnavailable(name: mode.primaryName ?? "?")
        }
        let teamFonts = Set(state.teams.flatMap { snapshot(of: $0).winners.filter { $0.value.present }.keys })
        let scan = scanner.scan(config.fontsDirectory)
        var removed: [String] = []
        for key in Set(keys).sorted() {
            guard let font = scan.fonts[key], !state.excluded.contains(key), primary.records[key]?.present != true,
                  !teamFonts.contains(key), !state.teamKeys.values.contains(where: { $0[key] != nil }) else { continue }
            try moveToTrash(font.url)
            for extra in scan.duplicates[key] ?? [] { try moveToTrash(extra.url) }
            removed.append(font.info.fullName)
        }
        return removed
    }

    /// Zet fonts op deze Mac uit of weer aan. Een uitgezet font gaat uit de Fonts-map naar een aparte map, zodat
    /// apps het niet meer tonen. Het blijft in je bibliotheek en op je andere Macs; Typesetter slaat het op deze
    /// Mac over tot je het weer aanzet.
    /// - Returns: de sleutels van de fonts die veranderd zijn.
    @discardableResult
    public func setDisabled(_ keys: [String], _ disabled: Bool) throws -> [String] {
        var state = loadState()
        var changed: [String] = []
        if disabled {
            let scan = scanner.scan(config.fontsDirectory)
            for key in Set(keys).sorted() where state.disabled[key] == nil {
                guard let font = scan.fonts[key] else { continue }
                let files = [font] + (scan.duplicates[key] ?? [])
                var targets: [String] = []
                for file in files {
                    let target = Self.available(file.relativePath, in: config.disabledDirectory, avoiding: targets)
                    targets.append(target)
                }
                // Eerst vastleggen, dan verplaatsen: zo ziet een sync-ronde het nooit als verwijderd.
                state.disabled[key] = targets
                try save(state)
                var moved: [(URL, URL)] = []
                do {
                    for (file, target) in zip(files, targets) {
                        let destination = config.disabledDirectory.appendingPathComponent(target)
                        try fm.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
                        try fm.moveItem(at: file.url, to: destination)
                        moved.append((file.url, destination))
                    }
                } catch {
                    for (original, destination) in moved { try? fm.moveItem(at: destination, to: original) }
                    state.disabled[key] = nil
                    try save(state)
                    throw error
                }
                changed.append(key)
            }
        } else {
            for key in Set(keys).sorted() {
                guard let paths = state.disabled[key] else { continue }
                for path in paths {
                    let source = config.disabledDirectory.appendingPathComponent(path)
                    guard fm.fileExists(atPath: source.path) else { continue }
                    let target = Self.available(path, in: config.fontsDirectory, avoiding: [])
                    let destination = config.fontsDirectory.appendingPathComponent(target)
                    try fm.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
                    try fm.moveItem(at: source, to: destination)
                }
                state.disabled[key] = nil
                try save(state)
                changed.append(key)
            }
        }
        return changed
    }

    /// Een vrij pad (relatief) in een map: "Naam.otf", anders "Naam 2.otf", enzovoort.
    static func available(_ relativePath: String, in folder: URL, avoiding taken: [String]) -> String {
        let dir = (relativePath as NSString).deletingLastPathComponent
        let name = (relativePath as NSString).lastPathComponent
        let ext = (name as NSString).pathExtension
        let base = (name as NSString).deletingPathExtension
        var candidate = relativePath
        var n = 2
        while taken.contains(candidate) || FileManager.default.fileExists(atPath: folder.appendingPathComponent(candidate).path) {
            let file = ext.isEmpty ? "\(base) \(n)" : "\(base) \(n).\(ext)"
            candidate = dir.isEmpty ? file : (dir as NSString).appendingPathComponent(file)
            n += 1
        }
        return candidate
    }

    /// Haalt extra bestanden van hetzelfde font uit de Fonts-map (naar de Prullenmand). Alleen bestanden die de
    /// sync níet gebruikt gaan weg, dus voor je andere Macs verandert er niets.
    /// - Returns: de paden (relatief aan de Fonts-map) die weg zijn.
    public func removeDuplicateFiles(_ relativePaths: [String]) throws -> [String] {
        let wanted = Set(relativePaths)
        let scan = scanner.scan(config.fontsDirectory)
        var removed: [String] = []
        for extra in scan.duplicates.values.joined() where wanted.contains(extra.relativePath) {
            try moveToTrash(extra.url)
            removed.append(extra.relativePath)
        }
        return removed.sorted()
    }

    // MARK: Exporteren

    /// Kopieert de originele bestanden van fonts naar een map, met hun eigen bestandsnaam.
    ///
    /// Eerst uit de Fonts-map van deze Mac; staat een font daar niet (bijvoorbeeld een teamfont met
    /// "Niet syncen"), dan uit een teambibliotheek. Bestaat een naam al in de map, dan krijgt de kopie
    /// er een nummer bij. Fonts die nergens te vinden zijn, staan in `missing`.
    public func export(_ keys: [String], to folder: URL) throws -> ExportResult {
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        let local = scanner.scan(config.fontsDirectory).fonts
        // Ook uitgezette fonts kun je exporteren.
        let disabled = loadState().disabled.isEmpty ? [:] : disabledScanner.scan(config.disabledDirectory).fonts
        var teamCache: [TeamSnapshot]?
        var result = ExportResult()
        for key in orderedUnique(keys) {
            if let font = local[key] ?? disabled[key] {
                let target = uniqueURL(in: folder, fileName: font.fileName)
                try fm.copyItem(at: font.url, to: target)
                result.files.append(target)
                continue
            }
            if teamCache == nil { teamCache = loadState().teams.map(snapshot(of:)).filter(\.available) }
            let fromTeam = (teamCache ?? []).lazy.compactMap { team -> (LibraryStore, LibraryRecord)? in
                guard let record = team.winners[key], record.present,
                      team.store.status(ofStored: record.storedName) == .available else { return nil }
                return (team.store, record)
            }.first
            if let (store, record) = fromTeam, let data = try? store.readStored(record.storedName),
               Hashing.sha256Hex(data) == record.sha256 {
                let target = uniqueURL(in: folder, fileName: record.fileName)
                try data.write(to: target)
                result.files.append(target)
            } else {
                result.missing.append(key)
            }
        }
        return result
    }

    private func orderedUnique(_ keys: [String]) -> [String] {
        var seen = Set<String>()
        return keys.filter { seen.insert($0).inserted }
    }

    private func uniqueURL(in folder: URL, fileName: String) -> URL {
        let base = (fileName as NSString).deletingPathExtension
        let ext = (fileName as NSString).pathExtension
        var candidate = folder.appendingPathComponent(fileName)
        var n = 2
        while fm.fileExists(atPath: candidate.path) {
            candidate = folder.appendingPathComponent(ext.isEmpty ? "\(base) \(n)" : "\(base) \(n).\(ext)")
            n += 1
        }
        return candidate
    }

    // MARK: Teams

    private func teamStore(_ teamID: String) throws -> (TeamMembership, LibraryStore) {
        guard let membership = loadState().teams.first(where: { $0.teamID == teamID }) else { throw TeamError.unknownTeam }
        let team = LibraryStore(root: membership.url, requestDownload: requestDownload)
        guard team.exists, team.readDescriptor()?.teamID == teamID else { throw TeamError.unavailable(name: membership.name) }
        return (membership, team)
    }

    /// Wordt lid van het team in `folder`. Is de map nog geen teambibliotheek en geef je een naam op,
    /// dan wordt er een nieuw team gemaakt.
    @discardableResult
    public func joinTeam(folder: URL, createWithName newName: String? = nil) throws -> TeamMembership {
        let folder = folder.standardizedFileURL
        try checkNotPersonalLibrary(folder)
        let team = LibraryStore(root: folder, requestDownload: requestDownload)
        var descriptor = team.readDescriptor()
        if descriptor == nil {
            guard let name = newName?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty else {
                throw TeamError.notATeamFolder
            }
            let created = TeamDescriptor(format: 1, teamID: UUID().uuidString, name: name,
                                         createdAt: clock(), createdBy: config.deviceName)
            try team.prepare()
            try team.writeDescriptor(created)
            descriptor = created
        }
        guard let descriptor else { throw TeamError.notATeamFolder }

        var state = loadState()
        if let existing = state.teams.first(where: { $0.teamID == descriptor.teamID }) {
            throw TeamError.alreadyMember(name: existing.name)
        }
        let membership = TeamMembership(teamID: descriptor.teamID, name: descriptor.name, path: folder.path)
        state.teams.append(membership)
        try save(state)
        return membership
    }

    /// Een teammap mag in je Typesetter-map staan (bijv. Typesetter/Studio), maar niet de
    /// bibliotheek zelf zijn, niet in Fonts/ of Devices/ staan, en de bibliotheek niet bevatten.
    private func checkNotPersonalLibrary(_ folder: URL) throws {
        let target = folder.resolvingSymlinksInPath().path
        let personal = config.libraryRoot.standardizedFileURL.resolvingSymlinksInPath().path
        let managed = ["Fonts", "Devices"].map { personal + "/" + $0 }
        if target == personal
            || managed.contains(where: { target == $0 || target.hasPrefix($0 + "/") })
            || personal.hasPrefix(target + "/") {
            throw TeamError.isPersonalLibrary
        }
    }

    /// Wijs de map van een team opnieuw aan, bijvoorbeeld na hernoemen of verplaatsen.
    /// Je blijft lid; teamfonts blijven gewoon staan.
    @discardableResult
    public func relocateTeam(_ teamID: String, to folder: URL) throws -> TeamMembership {
        let folder = folder.standardizedFileURL
        try checkNotPersonalLibrary(folder)
        var state = loadState()
        guard let index = state.teams.firstIndex(where: { $0.teamID == teamID }) else { throw TeamError.unknownTeam }
        guard let descriptor = LibraryStore(root: folder, requestDownload: requestDownload).readDescriptor() else {
            throw TeamError.notATeamFolder
        }
        guard descriptor.teamID == teamID else { throw TeamError.differentTeam(name: descriptor.name) }
        state.teams[index].path = folder.path
        try save(state)
        return state.teams[index]
    }

    /// Is de map van een team weg, kijk dan of hij hernoemd is: een map ernaast met hetzelfde team.
    private func findRenamedTeam(_ membership: TeamMembership) -> URL? {
        guard !fm.fileExists(atPath: membership.path) else { return nil }
        let parent = membership.url.deletingLastPathComponent()
        let items = (try? fm.contentsOfDirectory(at: parent, includingPropertiesForKeys: [.isDirectoryKey],
                                                  options: [.skipsHiddenFiles])) ?? []
        return items.first { item in
            (try? item.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
                && fm.fileExists(atPath: item.appendingPathComponent(TeamDescriptor.fileName).path)
                && LibraryStore(root: item, requestDownload: requestDownload).readDescriptor()?.teamID == membership.teamID
        }
    }

    /// Verlaat een team. Fonts die je alléén via dit team had, gaan van deze Mac af (naar de Prullenmand).
    /// - Returns: de namen van de weggehaalde fonts.
    @discardableResult
    public func leaveTeam(_ teamID: String) throws -> [String] {
        var state = loadState()
        guard state.teams.contains(where: { $0.teamID == teamID }) else { throw TeamError.unknownTeam }
        let provided = state.teamKeys[teamID] ?? [:]
        let otherTeams = state.teamKeys.filter { $0.key != teamID }
        let scan = scanner.scan(config.fontsDirectory)
        var removed: [String] = []
        for (key, sha) in provided.sorted(by: { $0.key < $1.key }) where !state.excluded.contains(key) {
            if state.records[key]?.present == true { continue } // ook persoonlijk
            if otherTeams.values.contains(where: { $0[key] != nil }) { continue } // ook via een ander team
            if let paths = state.disabled[key] {
                // Uitgezet: de kopie in de map met uitgezette fonts gaat weg.
                for path in paths { try? moveToTrash(config.disabledDirectory.appendingPathComponent(path)) }
                state.disabled[key] = nil
                removed.append(key)
                continue
            }
            guard let font = scan.fonts[key], font.sha256 == sha else { continue }
            try moveToTrash(font.url)
            for extra in scan.duplicates[key] ?? [] { try moveToTrash(extra.url) }
            removed.append(font.info.fullName)
        }
        state.teams.removeAll { $0.teamID == teamID }
        state.teamKeys[teamID] = nil
        try save(state)
        return removed
    }

    /// Klantnaam zonder spaties eromheen; leeg wordt `nil` (geen klant).
    static func clientName(_ name: String?) -> String? {
        guard let trimmed = name?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else { return nil }
        return trimmed
    }

    /// Bij delen zonder klant houdt een font de klant die het in het team al had (bijv. bij een nieuwe versie).
    private static func client(_ requested: String?, for key: String, in manifests: [DeviceManifest]) -> String? {
        clientName(requested) ?? Resolver.winner(of: manifests.compactMap { $0.records[key] })?.client
    }

    /// Deelt fonts die op deze Mac staan met een team, eventueel bij een klant.
    public func share(_ keys: [String], withTeam teamID: String, client: String? = nil) throws {
        let (membership, team) = try teamStore(teamID)
        guard team.canWrite(as: config.deviceID) else { throw TeamError.readOnly(name: membership.name) }
        let fonts = scanner.scan(config.fontsDirectory).fonts
        let now = clock()
        let manifests = team.readManifests().manifests
        var own = team.manifest(for: config.deviceID, deviceName: config.deviceName, now: now)
        for key in keys {
            guard let font = fonts[key] else { continue }
            var record = Self.record(for: font, present: true, at: now, by: config.deviceName)
            record.client = Self.client(client, for: key, in: manifests)
            try team.upload(from: font.url, as: record.storedName)
            own.records[key] = record
        }
        try team.write(own)
    }

    /// Deelt fontbestanden (of mappen met fonts) met een team, bijvoorbeeld na slepen.
    /// De fonts komen daarna via de sync ook op deze Mac.
    /// - Returns: gedeelde fonts en overgeslagen bestanden.
    @discardableResult
    public func shareFiles(_ urls: [URL], withTeam teamID: String, client: String? = nil) throws -> (shared: [String], skipped: [String]) {
        let (membership, team) = try teamStore(teamID)
        guard team.canWrite(as: config.deviceID) else { throw TeamError.readOnly(name: membership.name) }
        let now = clock()
        let manifests = team.readManifests().manifests
        var own = team.manifest(for: config.deviceID, deviceName: config.deviceName, now: now)
        var shared: [String] = []
        var skipped: [String] = []
        for url in expandFolders(urls) {
            guard FontParser.isSupported(url), let data = try? Data(contentsOf: url),
                  let info = try? FontParser.parse(data) else {
                skipped.append(url.lastPathComponent)
                continue
            }
            let font = LocalFont(key: info.key, relativePath: url.lastPathComponent, url: url,
                                 sha256: Hashing.sha256Hex(data), info: info, fileDate: now)
            var record = Self.record(for: font, present: true, at: now, by: config.deviceName)
            record.client = Self.client(client, for: font.key, in: manifests)
            try team.upload(from: url, as: record.storedName)
            own.records[font.key] = record
            shared.append(info.fullName)
        }
        try team.write(own)
        return (shared, skipped)
    }

    /// Zet fonts in een team bij een klant, of haalt ze bij hun klant weg (`nil`).
    /// Zo hernoem je ook een klant: zet al zijn fonts bij de nieuwe naam.
    public func setClient(_ client: String?, for keys: [String], inTeam teamID: String) throws {
        let (membership, team) = try teamStore(teamID)
        guard team.canWrite(as: config.deviceID) else { throw TeamError.readOnly(name: membership.name) }
        let name = Self.clientName(client)
        let now = clock()
        let manifests = team.readManifests().manifests
        var own = team.manifest(for: config.deviceID, deviceName: config.deviceName, now: now)
        var changed = false
        for key in keys {
            guard var winner = Resolver.winner(of: manifests.compactMap { $0.records[key] }),
                  winner.present, winner.client != name else { continue }
            winner.client = name
            winner.changedAt = now
            winner.changedBy = config.deviceName
            own.records[key] = winner
            changed = true
        }
        if changed { try team.write(own) }
    }

    /// Haalt fonts uit een team. Ze verdwijnen bij alle teamleden, behalve bij wie ze ook persoonlijk heeft.
    public func remove(_ keys: [String], fromTeam teamID: String) throws {
        let (membership, team) = try teamStore(teamID)
        guard team.canWrite(as: config.deviceID) else { throw TeamError.readOnly(name: membership.name) }
        let now = clock()
        let manifests = team.readManifests().manifests
        var own = team.manifest(for: config.deviceID, deviceName: config.deviceName, now: now)
        for key in keys {
            guard let winner = Resolver.winner(of: manifests.compactMap { $0.records[key] }), winner.present else { continue }
            var deleted = winner
            deleted.present = false
            deleted.changedAt = now
            deleted.changedBy = config.deviceName
            own.records[key] = deleted
            own.trash.removeAll { $0.storedName == winner.storedName }
            own.trash.append(TrashEntry(record: winner, reason: .deleted, at: now, by: config.deviceName, library: teamID))
        }
        try team.write(own)
    }

    private func expandFolders(_ urls: [URL]) -> [URL] {
        var result: [URL] = []
        for url in urls {
            var isDirectory: ObjCBool = false
            guard fm.fileExists(atPath: url.path, isDirectory: &isDirectory) else { continue }
            if isDirectory.boolValue {
                let items = fm.enumerator(at: url, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])
                while let item = items?.nextObject() as? URL {
                    if FontParser.isSupported(item) { result.append(item) }
                }
            } else {
                result.append(url)
            }
        }
        return result
    }

    static func record(for font: LocalFont, present: Bool, at time: Timestamp, by device: String) -> LibraryRecord {
        LibraryRecord(key: font.key, present: present, sha256: font.sha256, fileName: font.fileName,
                      version: font.info.version, versionString: font.info.versionString,
                      family: font.info.familyName, displayName: font.info.fullName,
                      changedAt: time, changedBy: device)
    }

    // MARK: Sync

    /// Een team zoals het er deze ronde voor staat.
    private struct TeamSnapshot {
        var membership: TeamMembership
        var store: LibraryStore
        var available: Bool
        var canWrite: Bool
        var manifests: [DeviceManifest]
        var winners: [String: LibraryRecord]
    }

    private func snapshot(of membership: TeamMembership) -> TeamSnapshot {
        let team = LibraryStore(root: membership.url, requestDownload: requestDownload)
        guard team.exists, team.readDescriptor()?.teamID == membership.teamID else {
            return TeamSnapshot(membership: membership, store: team, available: false, canWrite: false, manifests: [], winners: [:])
        }
        let manifests = team.readManifests().manifests
        var winners: [String: LibraryRecord] = [:]
        for key in Set(manifests.flatMap(\.records.keys)) {
            if let w = Resolver.winner(of: manifests.compactMap { $0.records[key] }) { winners[key] = w }
        }
        return TeamSnapshot(membership: membership, store: team, available: true,
                            canWrite: team.canWrite(as: config.deviceID), manifests: manifests, winners: winners)
    }

    /// Waar de winnende versie van een font vandaan komt.
    private enum Source: Equatable {
        case personal
        case team(Int)
    }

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
        let started = Date()
        func elapsed() -> String { String(format: "%.1fs", Date().timeIntervalSince(started)) }
        log("ronde begint\(dryRun ? " (proef)" : "")")

        let scan = scanner.scan(config.fontsDirectory)
        let local = scan.fonts
        report.problems += scan.problems
        report.duplicateFiles = scan.duplicates.flatMap { key, extras in
            extras.map { DuplicateFile(key: key, relativePath: $0.relativePath, versionString: $0.info.versionString,
                                       keptPath: local[key]?.relativePath ?? "", keptVersionString: local[key]?.info.versionString ?? "") }
        }.sorted { $0.relativePath < $1.relativePath }
        log("Fonts-map gelezen: \(local.count) fonts, \(scan.problems.count) problemen (\(elapsed()))")

        var records = state.records
        var trash = state.trash
        var localPaths = state.localPaths
        let excluded = state.excluded

        // Uitgezette fonts. Weg uit de map (zelf weggegooid): dan gewoon verwijderd. Weer in de Fonts-map gezet:
        // dan staat het weer aan en is de uitgezette kopie overbodig.
        var disabled = state.disabled
        for (key, paths) in disabled {
            let files = paths.map { config.disabledDirectory.appendingPathComponent($0) }.filter { fm.fileExists(atPath: $0.path) }
            if files.isEmpty {
                disabled[key] = nil
            } else if local[key] != nil {
                if !dryRun { for file in files { try? moveToTrash(file) } }
                disabled[key] = nil
            }
        }
        let disabledScan = disabled.isEmpty ? FontScanner.Result() : disabledScanner.scan(config.disabledDirectory)

        func addTrash(_ record: LibraryRecord, _ reason: TrashEntry.Reason) {
            trash.removeAll { $0.storedName == record.storedName }
            trash.append(TrashEntry(record: record, reason: reason, at: now, by: me))
        }

        // 0. Teams. `teamKeys` onthoudt welke fonts Typesetter uit een team op deze Mac heeft gezet.
        // Die zijn niet persoonlijk, ook niet als het team even onbereikbaar is of het font weghaalt.
        // Een font dat je zelf installeert is altijd persoonlijk, ook als het team hetzelfde bestand heeft.
        for i in state.teams.indices {
            if let moved = findRenamedTeam(state.teams[i]) {
                log("teammap \(state.teams[i].name) gevonden op nieuwe plek: \(moved.lastPathComponent)")
                state.teams[i].path = moved.standardizedFileURL.path
            }
        }
        let teams = state.teams.map(snapshot(of:))
        if !teams.isEmpty { log("teams gelezen: \(teams.map { "\($0.membership.name)\($0.available ? "" : " (onbereikbaar)")" }.joined(separator: ", ")) (\(elapsed()))") }
        var teamKeys = state.teamKeys.filter { id, _ in teams.contains { $0.membership.teamID == id } }
        for team in teams where !team.available {
            report.problems.append(.teamUnavailable(name: team.membership.name))
        }
        func receivedFromTeam(_ key: String, _ sha: String) -> Bool {
            teamKeys.values.contains { $0[key] == sha }
        }
        func forgetTeamInstall(_ key: String) {
            for id in teamKeys.keys { teamKeys[id]?[key] = nil }
        }
        var installedThisRound = Set<String>()

        // Wat weten je andere Macs, en in welke modus werken we?
        let read = store.readManifests()
        let others = read.manifests.filter { $0.deviceID != config.deviceID }
        log("andere Macs: \(others.map(\.deviceName).joined(separator: ", ")); \(read.problems.count) nog niet binnen (\(elapsed()))")
        report.problems += read.problems
        let mode = ([state.mode] + others.map(\.mode)).compactMap { $0 }.max { $0.changedAt < $1.changedAt }
        let primaryID = mode?.kind == .primary ? mode?.primaryDeviceID : nil
        let isPrimary = primaryID != nil && primaryID == config.deviceID
        let isFollower = primaryID != nil && !isPrimary
        let primaryManifest = isFollower ? others.first { $0.deviceID == primaryID } : nil
        // Volgt deze Mac een hoofd-Mac waarvan nog niets binnen is, dan verandert er niets aan je persoonlijke fonts.
        let personalFrozen = isFollower && primaryManifest == nil
        if personalFrozen { report.problems.append(.primaryUnavailable(name: mode?.primaryName ?? "?")) }
        report.mode = mode
        report.isPrimary = isPrimary
        // Bij samenvoegen tellen alle Macs mee; de hoofd-Mac luistert alleen naar zichzelf;
        // een volgende Mac alleen naar de hoofd-Mac.
        let personalOthers: [DeviceManifest] = isFollower ? (primaryManifest.map { [$0] } ?? []) : (isPrimary ? [] : others)

        // 1. Wat is er op deze Mac veranderd sinds de vorige ronde? (Niet op een volgende Mac:
        // daar telt alleen wat de hoofd-Mac heeft.)
        if isFollower && !personalFrozen {
            records = [:]
            localPaths = [:]
        }
        for (key, font) in local.sorted(by: { $0.key < $1.key }) where !excluded.contains(key) && !isFollower {
            if let record = records[key], record.present, record.sha256 == font.sha256 {
                localPaths[key] = font.relativePath
                continue
            }
            // Een font dat via een team binnenkwam, is geen persoonlijk font.
            if records[key]?.present != true, receivedFromTeam(key, font.sha256) { continue }
            if let old = records[key], old.present {
                addTrash(old, .replaced) // met de hand vervangen door een ander bestand
            }
            // Bij de eerste sync telt het moment van installeren, zodat oude fonts een
            // latere verwijdering op een andere Mac niet ongedaan maken.
            let changedAt = report.isFirstSync ? min(font.fileDate, now) : now
            records[key] = Self.record(for: font, present: true, at: changedAt, by: me)
            localPaths[key] = font.relativePath
        }
        let presentBefore = records.values.filter(\.present).count
        if !isFollower && local.isEmpty && presentBefore >= 5 {
            // Waarschijnlijk is de Fonts-map (tijdelijk) niet leesbaar. Liever niets doen
            // dan al je fonts op alle Macs verwijderen.
            throw SyncError.fontsFolderLooksEmpty
        }
        for (key, record) in records where record.present && local[key] == nil && !excluded.contains(key)
            && disabled[key] == nil && !isFollower {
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

        // 2. Per font bepalen wat er op deze Mac hoort, en deze Mac daarop aanpassen.
        var allKeys = Set(records.keys)
        for manifest in personalOthers { allKeys.formUnion(manifest.records.keys) }
        for team in teams { allKeys.formUnion(team.winners.keys) }

        func storeFor(_ source: Source) -> LibraryStore {
            switch source {
            case .personal: return store
            case .team(let i): return teams[i].store
            }
        }

        for key in allKeys.sorted() where !excluded.contains(key) {
            var candidates = personalOthers.compactMap { $0.records[key] }
            if !isFollower, let own = records[key] { candidates.append(own) }
            let personal = personalFrozen ? nil : Resolver.winner(of: candidates)
            let font = local[key]

            var options: [(record: LibraryRecord, source: Source)] = []
            if let personal, personal.present { options.append((personal, .personal)) }
            for (i, team) in teams.enumerated() where team.available {
                if let w = team.winners[key], w.present { options.append((w, .team(i))) }
            }

            // Uitgezet op deze Mac: niets installeren of bijwerken. Alleen als niemand het font meer wil,
            // gaat de uitgezette kopie ook weg.
            if let paths = disabled[key] {
                let known = personal != nil || teams.contains { $0.available && $0.winners[key] != nil }
                if options.isEmpty && known && !personalFrozen {
                    report.removed.append(personal?.displayName ?? key)
                    if !dryRun {
                        for path in paths { try? moveToTrash(config.disabledDirectory.appendingPathComponent(path)) }
                        if let own = records[key], own.present { addTrash(own, .deleted) }
                        disabled[key] = nil
                        if let personal { records[key] = personal }
                        forgetTeamInstall(key)
                    }
                }
                continue
            }

            if options.isEmpty {
                // Niemand wil dit font (meer). Alleen weghalen als een bibliotheek het kende.
                let known = personal != nil || teams.contains { $0.available && $0.winners[key] != nil }
                if let font, known {
                    let name = personal?.displayName ?? font.info.fullName
                    report.removed.append(name)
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
                    if !dryRun { forgetTeamInstall(key) }
                }
                if let personal { records[key] = personal }
                continue
            }

            // Hoogste versie wint, ook tussen je persoonlijke bibliotheek en teams.
            let best = options.max { a, b in
                if a.record.version != b.record.version { return a.record.version < b.record.version }
                if a.record.changedAt != b.record.changedAt { return a.record.changedAt < b.record.changedAt }
                return a.record.sha256 < b.record.sha256
            }!

            if let font, font.sha256 == best.record.sha256 {
                // Deze Mac heeft precies de goede versie. Staat hij ook in de bibliotheek?
                if let personal, personal.present, personal.sha256 == font.sha256,
                   store.status(ofStored: personal.storedName) == .missing {
                    report.uploaded.append(personal.displayName)
                    if !dryRun {
                        do {
                            try store.upload(from: font.url, as: personal.storedName)
                        } catch {
                            report.problems.append(.fileError(name: font.fileName, message: error.localizedDescription))
                            continue
                        }
                    }
                }
                for option in options where option.record.sha256 == font.sha256 {
                    guard case .team(let i) = option.source, teams[i].canWrite, !dryRun,
                          teams[i].store.status(ofStored: option.record.storedName) == .missing else { continue }
                    _ = try? teams[i].store.upload(from: font.url, as: option.record.storedName)
                }
                if let personal { records[key] = personal }
                if records[key]?.present == true { localPaths[key] = font.relativePath }
                continue
            }

            // De winnende versie moet uit een bibliotheek op deze Mac komen.
            let source = storeFor(best.source)
            guard source.status(ofStored: best.record.storedName) == .available else {
                source.requestDownload(ofStored: best.record.storedName)
                report.waiting.append(best.record.displayName)
                log("wacht op iCloud: \(best.record.storedName)")
                continue
            }
            if font != nil { report.replaced.append(best.record.displayName) } else { report.installed.append(best.record.displayName) }
            if dryRun { continue }

            do {
                let data = try source.readStored(best.record.storedName)
                guard Hashing.sha256Hex(data) == best.record.sha256 else {
                    // Nog niet helemaal binnen uit iCloud: volgende ronde opnieuw.
                    report.problems.append(.checksumMismatch(name: best.record.displayName))
                    source.requestDownload(ofStored: best.record.storedName)
                    continue
                }
                if let font {
                    try moveToTrash(font.url)
                    if let own = records[key], own.present { addTrash(own, .replaced) }
                }
                let path = try install(data, fileName: best.record.fileName)
                log("geïnstalleerd: \(best.record.fileName) (\(elapsed()))")
                installedThisRound.insert(key)
                forgetTeamInstall(key)
                if case .team(let i) = best.source {
                    teamKeys[teams[i].membership.teamID, default: [:]][key] = best.record.sha256
                }
                if let personal { records[key] = personal }
                if records[key]?.present == true { localPaths[key] = path }
            } catch {
                report.problems.append(.fileError(name: best.record.fileName, message: error.localizedDescription))
            }
        }

        // 3. Font Book-collecties: dezelfde regels, maar de laatste wijziging wint.
        var collections = isFollower && !personalFrozen ? [:] : state.collections
        log("fonts klaar: \(report.installed.count) erbij, \(report.replaced.count) bijgewerkt, \(report.removed.count) weg, \(report.waiting.count) wachten (\(elapsed()))")
        if let collectionStore, !personalFrozen, let localCollections = collectionStore.readCollections() {
            func latest(_ name: String, in manifests: [DeviceManifest]) -> CollectionRecord? {
                manifests.compactMap { $0.collections?[name] }.max(by: Self.collectionOrder)
            }
            if !isFollower {
                for (name, members) in localCollections {
                    var record = CollectionRecord(name: name, members: members, present: true, changedAt: now, changedBy: me)
                    if let known = state.collections[name], known.present, known.members == record.members { continue }
                    if state.collections[name] == nil, let elsewhere = latest(name, in: personalOthers), elsewhere.present {
                        // Op deze Mac nog nooit gesynct, maar elders bestaat hij ook: samenvoegen.
                        record.members = Array(Set(record.members).union(elsewhere.members)).sorted()
                    }
                    collections[name] = record
                }
                for (name, record) in collections where record.present && localCollections[name] == nil {
                    collections[name] = CollectionRecord(name: name, members: record.members, present: false, changedAt: now, changedBy: me)
                }
            }
            var names = Set(collections.keys)
            for manifest in personalOthers { names.formUnion((manifest.collections ?? [:]).keys) }
            for name in names.sorted() {
                var candidates = personalOthers.compactMap { $0.collections?[name] }
                if !isFollower, let own = collections[name] { candidates.append(own) }
                guard let winner = candidates.max(by: Self.collectionOrder) else { continue }
                let localMembers = localCollections[name]?.sorted()
                if winner.present, localMembers != winner.members {
                    report.collectionsChanged.append(name)
                    if !dryRun {
                        do { try collectionStore.writeCollection(name, members: winner.members) } catch {
                            report.problems.append(.fileError(name: name, message: error.localizedDescription))
                            continue
                        }
                    }
                } else if !winner.present, localMembers != nil {
                    report.collectionsChanged.append(name)
                    if !dryRun {
                        do { try collectionStore.deleteCollection(name) } catch {
                            report.problems.append(.fileError(name: name, message: error.localizedDescription))
                            continue
                        }
                    }
                }
                collections[name] = winner
            }
        }
        report.collectionCount = collections.values.filter(\.present).count
        report.collections = Dictionary(uniqueKeysWithValues: collections.values.filter(\.present).map { ($0.name, $0.members) })

        // 4. Prullenbak: oude items vergeten.
        let cutoff = now.adding(seconds: -config.trashRetention)
        trash.removeAll { $0.removedAt < cutoff }

        let ownManifest = DeviceManifest(format: DeviceManifest.currentFormat, deviceID: config.deviceID,
                                         deviceName: me, updatedAt: now, records: records, trash: trash,
                                         collections: collections.isEmpty ? nil : collections, mode: mode)
        let everyone = others + [ownManifest]

        // Wat deze Mac nu heeft (opnieuw gelezen als er iets veranderd is).
        let current = (dryRun || !report.changedThisMac) ? local : scanner.scan(config.fontsDirectory).fonts
        // Teamfonts die er niet meer (in die versie) staan, hoeven we niet meer te onthouden.
        for (id, keys) in teamKeys {
            teamKeys[id] = keys.filter { key, sha in
                current[key]?.sha256 == sha || installedThisRound.contains(key) || disabled[key] != nil
            }
        }

        // Rapport voor de app.
        var winners: [String: LibraryRecord] = [:]
        for key in allKeys {
            if let w = Resolver.winner(of: everyone.compactMap { $0.records[key] }) { winners[key] = w }
        }
        report.libraryCount = winners.values.filter(\.present).count
        report.deviceNames = everyone.map(\.deviceName).sorted()
        func teamIDs(_ key: String) -> [String] {
            teams.filter { $0.available && $0.winners[key]?.present == true }.map(\.membership.teamID)
        }
        // Op een volgende Mac: fonts die de hoofd-Mac niet heeft en ook niet uit een team komen.
        func isLocalOnly(_ key: String) -> Bool {
            isFollower && !excluded.contains(key) && primaryManifest?.records[key]?.present != true
                && teamIDs(key).isEmpty && !teamKeys.values.contains { $0[key] != nil }
        }
        report.localFonts = current.values.map { font in
            FontSummary(key: font.key, displayName: font.info.fullName, family: font.info.familyName,
                        versionString: font.info.versionString, fileName: font.fileName,
                        excluded: excluded.contains(font.key), teamIDs: teamIDs(font.key),
                        inPersonal: winners[font.key]?.present == true, localOnly: isLocalOnly(font.key),
                        client: teams.lazy.compactMap { $0.available && $0.winners[font.key]?.present == true ? $0.winners[font.key]?.client : nil }.first)
        }
        report.localFonts += disabled.keys.compactMap { key -> FontSummary? in
            guard let font = disabledScan.fonts[key] else { return nil }
            return FontSummary(key: key, displayName: font.info.fullName, family: font.info.familyName,
                               versionString: font.info.versionString, fileName: font.fileName,
                               excluded: excluded.contains(key), teamIDs: teamIDs(key),
                               inPersonal: winners[key]?.present == true,
                               client: teams.lazy.compactMap { $0.available && $0.winners[key]?.present == true ? $0.winners[key]?.client : nil }.first,
                               disabled: true, path: font.url.path)
        }
        report.localFonts.sort { $0.displayName.localizedStandardCompare($1.displayName) == .orderedAscending }
        report.localOnly = report.localFonts.filter(\.localOnly).map(\.displayName)

        report.teams = teams.map { team in
            let fonts = team.winners.values.filter(\.present).map { r in
                FontSummary(key: r.key, displayName: r.displayName, family: r.family, versionString: r.versionString,
                            fileName: r.fileName, excluded: excluded.contains(r.key), teamIDs: [team.membership.teamID],
                            inPersonal: winners[r.key]?.present == true, client: r.client)
            }.sorted { $0.displayName.localizedStandardCompare($1.displayName) == .orderedAscending }
            return TeamSummary(teamID: team.membership.teamID, name: team.membership.name, path: team.membership.path,
                               available: team.available, canWrite: team.canWrite, fonts: fonts,
                               memberNames: Array(Set(team.manifests.map(\.deviceName))).sorted())
        }
        var listing = trashListing(everyone, winners: winners, since: cutoff)
        for team in teams where team.available {
            listing += trashListing(team.manifests, winners: team.winners, since: cutoff)
        }
        report.trash = listing.sorted { $0.removedAt > $1.removedAt }

        log("collecties: \(report.collectionCount), \(report.collectionsChanged.count) gewijzigd (\(elapsed()))")
        if dryRun { return report }

        // 5. Opslaan en publiceren.
        state.records = records
        state.trash = trash
        state.localPaths = localPaths
        state.teamKeys = teamKeys
        state.disabled = disabled
        state.collections = collections
        state.mode = mode
        state.completedFirstSync = true
        try save(state)
        try store.write(ownManifest)

        // 6. Bestanden opruimen waar niemand meer naar verwijst: in je eigen bibliotheek, en in teams
        // waar je mag schrijven.
        cleanUp(store, manifests: everyone, now: now, cutoff: cutoff)
        for team in teams where team.available && team.canWrite {
            var own = team.store.manifest(for: config.deviceID, deviceName: me, now: now)
            let before = own.trash.count
            own.trash.removeAll { $0.removedAt < cutoff }
            if own.trash.count != before { _ = try? team.store.write(own) }
            cleanUp(team.store, manifests: team.manifests, now: now, cutoff: cutoff)
        }

        log("ronde klaar (\(elapsed()))")
        return report
    }

    // MARK: Hulpjes

    /// Volgorde van collectieversies: de laatste wijziging wint; bij gelijke tijd beslist de inhoud.
    private static func collectionOrder(_ a: CollectionRecord, _ b: CollectionRecord) -> Bool {
        if a.changedAt != b.changedAt { return a.changedAt < b.changedAt }
        if a.present != b.present { return !a.present }
        return a.members.joined(separator: "\n") < b.members.joined(separator: "\n")
    }

    private func cleanUp(_ library: LibraryStore, manifests: [DeviceManifest], now: Timestamp, cutoff: Timestamp) {
        var referenced = Set<String>()
        for manifest in manifests {
            for record in manifest.records.values where record.present { referenced.insert(record.storedName) }
            for entry in manifest.trash where entry.removedAt >= cutoff { referenced.insert(entry.storedName) }
        }
        let graceCutoff = now.adding(seconds: -config.cleanupGracePeriod).date
        for file in library.storedFiles() where !referenced.contains(file.name) && file.modified < graceCutoff {
            library.deleteStored(at: file.url)
        }
    }

    /// Prullenbak-items uit manifesten, zonder dubbele en zonder fonts die er inmiddels weer zijn.
    private func trashListing(_ manifests: [DeviceManifest], winners: [String: LibraryRecord], since cutoff: Timestamp) -> [TrashEntry] {
        var byName: [String: TrashEntry] = [:]
        for entry in manifests.flatMap(\.trash) where entry.removedAt >= cutoff {
            if let w = winners[entry.key], w.present, w.storedName == entry.storedName { continue }
            if let existing = byName[entry.storedName], existing.removedAt >= entry.removedAt { continue }
            byName[entry.storedName] = entry
        }
        return Array(byName.values)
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
