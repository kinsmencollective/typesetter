import Foundation

/// Een font zoals het op deze Mac in de Fonts-map staat.
public struct LocalFont: Equatable {
    public var key: String
    /// Pad relatief aan de Fonts-map.
    public var relativePath: String
    public var url: URL
    public var sha256: String
    public var info: FontInfo
    public var fileDate: Timestamp

    public var fileName: String { url.lastPathComponent }
}

/// Leest de Fonts-map. Onthoudt hashes van bestanden die niet veranderd zijn,
/// zodat een sync-ronde niet elke keer alle fonts opnieuw hoeft te lezen.
public final class FontScanner {
    private struct CacheEntry {
        var size: Int
        var modified: Date
        var sha256: String
        var info: FontInfo
    }

    private var cache: [String: CacheEntry] = [:]

    public init() {}

    public struct Result {
        public var fonts: [String: LocalFont] = [:]
        public var problems: [SyncProblem] = []
        /// Fontbestanden die (nu) niet te lezen zijn, relatief aan de map. Bijvoorbeeld omdat
        /// Font Book ze op dit moment aan het kopiëren is.
        public var unreadablePaths: Set<String> = []
        /// Extra bestanden met hetzelfde font (lagere versie of ouder), per sleutel.
        public var duplicates: [String: [LocalFont]] = [:]
    }

    public func scan(_ directory: URL) -> Result {
        let fm = FileManager.default
        var result = Result()
        var seenPaths = Set<String>()

        let base = directory.resolvingSymlinksInPath().standardizedFileURL.path
        let keys: [URLResourceKey] = [.isRegularFileKey, .fileSizeKey, .contentModificationDateKey, .creationDateKey]
        guard let enumerator = fm.enumerator(at: directory, includingPropertiesForKeys: keys,
                                             options: [.skipsHiddenFiles, .skipsPackageDescendants]) else {
            return result
        }

        for case let url as URL in enumerator {
            guard FontParser.isSupported(url) else { continue }
            guard let values = try? url.resourceValues(forKeys: Set(keys)), values.isRegularFile == true else { continue }

            let fullPath = url.resolvingSymlinksInPath().standardizedFileURL.path
            var relative = fullPath.hasPrefix(base + "/") ? String(fullPath.dropFirst(base.count + 1)) : url.lastPathComponent
            if relative.isEmpty { relative = url.lastPathComponent }
            seenPaths.insert(relative)

            let size = values.fileSize ?? -1
            let modified = values.contentModificationDate ?? .distantPast
            let entry: CacheEntry
            if let cached = cache[relative], cached.size == size, cached.modified == modified {
                entry = cached
            } else {
                guard let data = try? Data(contentsOf: url), let info = try? FontParser.parse(data) else {
                    result.problems.append(.unreadableFont(fileName: url.lastPathComponent))
                    result.unreadablePaths.insert(relative)
                    continue
                }
                entry = CacheEntry(size: size, modified: modified, sha256: Hashing.sha256Hex(data), info: info)
                cache[relative] = entry
            }

            // Het moment van installeren: creatiedatum van het bestand in de Fonts-map.
            let installed = values.creationDate ?? modified
            let font = LocalFont(key: entry.info.key, relativePath: relative, url: url, sha256: entry.sha256,
                                 info: entry.info, fileDate: Timestamp(installed))

            // Twee bestanden met hetzelfde font: neem de hoogste versie (daarna de nieuwste).
            if let existing = result.fonts[font.key] {
                let better = (font.info.version, font.fileDate, font.relativePath)
                    > (existing.info.version, existing.fileDate, existing.relativePath)
                result.duplicates[font.key, default: []].append(better ? existing : font)
                if !better { continue }
            }
            result.fonts[font.key] = font
        }

        cache = cache.filter { seenPaths.contains($0.key) }
        return result
    }
}
