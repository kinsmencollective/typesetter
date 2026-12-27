import Foundation
#if os(macOS)
import Darwin
#endif

/// De gedeelde bibliotheek in iCloud Drive:
///
///     Typesetter/
///       Fonts/            fontbestanden, als "<hash>-<bestandsnaam>"
///       Devices/<id>.json per Mac wat die Mac weet (elke Mac schrijft alleen zijn eigen bestand)
///       LEESMIJ.txt
public final class LibraryStore {
    public enum FileStatus: Equatable {
        case available
        /// Staat in iCloud, maar nog niet op deze Mac.
        case notDownloaded
        case missing
    }

    public let root: URL
    public var fontsDirectory: URL { root.appendingPathComponent("Fonts", isDirectory: true) }
    public var devicesDirectory: URL { root.appendingPathComponent("Devices", isDirectory: true) }

    /// Vraagt iCloud een bestand te downloaden (op macOS: `startDownloadingUbiquitousItem`).
    public var requestDownload: @Sendable (URL) -> Void

    private let fm = FileManager.default

    public init(root: URL, requestDownload: @escaping @Sendable (URL) -> Void = { _ in }) {
        self.root = root
        self.requestDownload = requestDownload
    }

    public func prepare() throws {
        try fm.createDirectory(at: fontsDirectory, withIntermediateDirectories: true)
        try fm.createDirectory(at: devicesDirectory, withIntermediateDirectories: true)
        let readme = root.appendingPathComponent("LEESMIJ.txt")
        if !fm.fileExists(atPath: readme.path) {
            let text = """
            Deze map wordt beheerd door Typesetter.
            Verander hier niets met de hand: installeer of verwijder fonts gewoon in Font Book.

            This folder is managed by Typesetter.
            Don't change anything here by hand: install or remove fonts in Font Book.
            """
            try? Data(text.utf8).write(to: readme, options: .atomic)
        }
    }

    // MARK: Fonts

    public func storedURL(_ name: String) -> URL { fontsDirectory.appendingPathComponent(name) }

    private func placeholderURL(_ name: String) -> URL { fontsDirectory.appendingPathComponent(".\(name).icloud") }

    /// Of de inhoud van een bestand echt op deze Mac staat.
    ///
    /// Sinds macOS 14 zijn nog niet gedownloade iCloud-bestanden "dataless": ze bestaan wel, maar
    /// lezen blokkeert tot iCloud de inhoud heeft opgehaald. Staat die inhoud nog niet in iCloud
    /// (de andere Mac is nog aan het uploaden of staat uit), dan blijft het lezen hangen.
    /// Zulke bestanden lezen we dus niet; we vragen iCloud ze op te halen en kijken de volgende ronde weer.
    public static func isLocal(_ url: URL) -> Bool {
        #if os(macOS)
        var info = stat()
        if lstat(url.path, &info) == 0, info.st_flags & UInt32(SF_DATALESS) != 0 { return false }
        if let values = try? url.resourceValues(forKeys: [.isUbiquitousItemKey, .ubiquitousItemDownloadingStatusKey]),
           values.isUbiquitousItem == true, values.ubiquitousItemDownloadingStatus == .notDownloaded {
            return false
        }
        #endif
        return true
    }

    public func status(ofStored name: String) -> FileStatus {
        let url = storedURL(name)
        if fm.fileExists(atPath: url.path) { return Self.isLocal(url) ? .available : .notDownloaded }
        if fm.fileExists(atPath: placeholderURL(name).path) { return .notDownloaded }
        return .missing
    }

    public func requestDownload(ofStored name: String) {
        requestDownload(storedURL(name))
    }

    public func readStored(_ name: String) throws -> Data {
        try Data(contentsOf: storedURL(name))
    }

    /// Zet een font in de bibliotheek. Eerst als verborgen tijdelijk bestand, dan in één keer hernoemd.
    public func upload(from source: URL, as name: String) throws {
        let destination = storedURL(name)
        if fm.fileExists(atPath: destination.path) { return }
        let temp = fontsDirectory.appendingPathComponent(".upload-\(UUID().uuidString)")
        try fm.copyItem(at: source, to: temp)
        do {
            try fm.moveItem(at: temp, to: destination)
        } catch {
            try? fm.removeItem(at: temp)
            if !fm.fileExists(atPath: destination.path) { throw error }
        }
    }

    /// Alle bestanden in `Fonts/`, ook de nog niet gedownloade.
    public func storedFiles() -> [(name: String, url: URL, modified: Date)] {
        guard let items = try? fm.contentsOfDirectory(at: fontsDirectory, includingPropertiesForKeys: [.contentModificationDateKey]) else { return [] }
        return items.compactMap { url in
            var name = url.lastPathComponent
            if name.hasPrefix(".upload-") { return nil }
            if name.hasPrefix("."), name.hasSuffix(".icloud") {
                name = String(name.dropFirst().dropLast(".icloud".count))
            } else if name.hasPrefix(".") {
                return nil
            }
            let modified = (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? Date()
            return (name, url, modified)
        }
    }

    public func deleteStored(at url: URL) {
        try? fm.removeItem(at: url)
    }

    // MARK: Team

    private var descriptorURL: URL { root.appendingPathComponent(TeamDescriptor.fileName) }

    /// `team.json`, als deze map een teambibliotheek is.
    public func readDescriptor() -> TeamDescriptor? {
        if fm.fileExists(atPath: descriptorURL.path), !Self.isLocal(descriptorURL) {
            requestDownload(descriptorURL)
            return nil
        }
        guard let data = try? Data(contentsOf: descriptorURL) else {
            if fm.fileExists(atPath: root.appendingPathComponent(".\(TeamDescriptor.fileName).icloud").path) {
                requestDownload(descriptorURL)
            }
            return nil
        }
        return try? JSONDecoder().decode(TeamDescriptor.self, from: data)
    }

    public func writeDescriptor(_ descriptor: TeamDescriptor) throws {
        try Self.encoder.encode(descriptor).write(to: descriptorURL, options: .atomic)
    }

    public var exists: Bool {
        var isDirectory: ObjCBool = false
        return fm.fileExists(atPath: root.path, isDirectory: &isDirectory) && isDirectory.boolValue
    }

    /// Of deze Mac in de map mag schrijven. Bij een gedeelde map met alleen leesrechten niet.
    public func canWrite(as deviceID: String) -> Bool {
        let probe = devicesDirectory.appendingPathComponent(".write-test-\(deviceID)")
        do {
            try fm.createDirectory(at: devicesDirectory, withIntermediateDirectories: true)
            try Data().write(to: probe)
            try fm.removeItem(at: probe)
            return true
        } catch {
            return false
        }
    }

    /// Het manifest van één Mac, of een leeg manifest als die er nog geen heeft.
    public func manifest(for deviceID: String, deviceName: String, now: Timestamp) -> DeviceManifest {
        let existing = readManifests().manifests.first { $0.deviceID == deviceID }
        var manifest = existing ?? DeviceManifest(format: DeviceManifest.currentFormat, deviceID: deviceID,
                                                  deviceName: deviceName, updatedAt: now, records: [:], trash: [])
        manifest.deviceName = deviceName
        manifest.updatedAt = now
        return manifest
    }

    // MARK: Devices

    private func manifestURL(_ deviceID: String) -> URL {
        devicesDirectory.appendingPathComponent("\(deviceID).json")
    }

    private static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        return e
    }()

    /// Leest de manifesten van alle Macs. Bestanden die nog niet gedownload zijn worden opgevraagd en overgeslagen,
    /// zonder melding: iCloud haalt de nieuwe versie van een andere Mac vaak net op, dat gaat vanzelf over.
    /// Een melding komt er alleen als een andere Mac een nieuwere Typesetter heeft.
    public func readManifests() -> (manifests: [DeviceManifest], problems: [SyncProblem]) {
        guard let items = try? fm.contentsOfDirectory(at: devicesDirectory, includingPropertiesForKeys: nil) else { return ([], []) }
        var byDevice: [String: DeviceManifest] = [:]
        var problems: [SyncProblem] = []
        for url in items {
            let name = url.lastPathComponent
            if name.hasPrefix("."), name.hasSuffix(".icloud") {
                requestDownload(devicesDirectory.appendingPathComponent(String(name.dropFirst().dropLast(".icloud".count))))
                continue
            }
            guard url.pathExtension == "json", !name.hasPrefix(".") else { continue }
            guard Self.isLocal(url) else {
                requestDownload(url)
                continue
            }
            // Half geschreven of nog niet helemaal binnen: de volgende ronde weer.
            guard let data = try? Data(contentsOf: url),
                  let manifest = try? JSONDecoder().decode(DeviceManifest.self, from: data) else { continue }
            guard manifest.format <= DeviceManifest.currentFormat else {
                problems.append(.unreadableDevice(fileName: name))
                continue
            }
            // iCloud kan een conflictkopie maken ("<id> 2.json"); neem dan de nieuwste.
            if let existing = byDevice[manifest.deviceID], existing.updatedAt >= manifest.updatedAt { continue }
            byDevice[manifest.deviceID] = manifest
        }
        return (byDevice.values.sorted { $0.deviceName < $1.deviceName }, problems)
    }

    /// Schrijft het manifest van deze Mac, maar alleen als de inhoud echt veranderd is.
    /// - Returns: `true` als er geschreven is.
    @discardableResult
    public func write(_ manifest: DeviceManifest) throws -> Bool {
        let url = manifestURL(manifest.deviceID)
        if Self.isLocal(url), let data = try? Data(contentsOf: url),
           let existing = try? JSONDecoder().decode(DeviceManifest.self, from: data),
           existing.hasSameContent(as: manifest) {
            return false
        }
        try Self.encoder.encode(manifest).write(to: url, options: .atomic)
        return true
    }
}
