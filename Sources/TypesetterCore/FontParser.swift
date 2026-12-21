import Foundation

/// Wat we uit een fontbestand halen. Een `.ttc`/`.otc` kan meerdere fonts bevatten.
public struct FontInfo: Equatable, Sendable {
    /// PostScript-namen van alle fonts in het bestand, in volgorde.
    public var postScriptNames: [String]
    public var familyName: String
    public var fullName: String
    /// Vergelijkbaar versienummer (bijv. 2.003).
    public var version: Double
    /// Versietekst zoals de foundry hem schrijft (bijv. "Version 2.003").
    public var versionString: String

    /// Unieke sleutel waarmee Typesetter een font herkent, ongeacht de bestandsnaam.
    public var key: String { postScriptNames.joined(separator: "+") }
}

public enum FontParseError: Error, Equatable {
    case unsupportedFormat
    case truncated
    case missingNames
}

/// Leest de `name`- en `head`-tabellen van TrueType/OpenType-fonts, zonder CoreText.
public enum FontParser {
    public static let supportedExtensions: Set<String> = ["ttf", "otf", "ttc", "otc"]

    public static func isSupported(_ url: URL) -> Bool {
        supportedExtensions.contains(url.pathExtension.lowercased())
    }

    public static func parse(_ data: Data) throws -> FontInfo {
        let r = ByteReader(bytes: [UInt8](data))
        if try r.u32(0) == 0x7474_6366 { // "ttcf"
            let count = Int(try r.u32(8))
            guard count > 0, count <= 4096 else { throw FontParseError.unsupportedFormat }
            var faces: [FontInfo] = []
            for i in 0..<count {
                faces.append(try parseFace(r, at: Int(try r.u32(12 + 4 * i))))
            }
            var combined = faces[0]
            combined.postScriptNames = faces.flatMap(\.postScriptNames)
            combined.version = faces.map(\.version).max() ?? combined.version
            return combined
        }
        return try parseFace(r, at: 0)
    }

    private static func parseFace(_ r: ByteReader, at offset: Int) throws -> FontInfo {
        let sfnt = try r.u32(offset)
        let known: Set<UInt32> = [0x0001_0000, 0x4F54_544F /* OTTO */, 0x7472_7565 /* true */, 0x7479_7031 /* typ1 */]
        guard known.contains(sfnt) else { throw FontParseError.unsupportedFormat }

        let tableCount = try r.u16(offset + 4)
        var tables: [UInt32: (offset: Int, length: Int)] = [:]
        for i in 0..<tableCount {
            let rec = offset + 12 + 16 * i
            tables[try r.u32(rec)] = (Int(try r.u32(rec + 8)), Int(try r.u32(rec + 12)))
        }

        guard let nameTable = tables[0x6E61_6D65] else { throw FontParseError.missingNames } // "name"
        let names = try readNames(r, offset: nameTable.offset)

        var revision: Double?
        if let head = tables[0x6865_6164], head.length >= 8 { // "head"
            revision = Double(Int32(bitPattern: try r.u32(head.offset + 4))) / 65536
        }

        let full = clean(names[4])
        var ps = clean(names[6])
        if ps == nil, let full { ps = full.replacingOccurrences(of: " ", with: "") }
        guard let postScript = ps else { throw FontParseError.missingNames }
        let family = clean(names[16]) ?? clean(names[1]) ?? postScript
        let versionString = clean(names[5]) ?? ""

        let version = parseVersionNumber(versionString) ?? revision.map(round3) ?? 0
        return FontInfo(postScriptNames: [postScript], familyName: family, fullName: full ?? family,
                        version: version, versionString: versionString)
    }

    /// Haalt het eerste getal uit bijv. "Version 2.003;hotconv 1.0.116" → 2.003.
    public static func parseVersionNumber(_ s: String) -> Double? {
        var digits = ""
        var seenDot = false
        for ch in s {
            if ch.isASCII, ch.isNumber {
                digits.append(ch)
            } else if ch == ".", !digits.isEmpty, !seenDot {
                seenDot = true
                digits.append(ch)
            } else if !digits.isEmpty {
                break
            }
        }
        if digits.hasSuffix(".") { digits.removeLast() }
        return Double(digits)
    }

    private static func round3(_ v: Double) -> Double { (v * 1000).rounded() / 1000 }

    private static func clean(_ s: String?) -> String? {
        guard let t = s?.trimmingCharacters(in: .whitespacesAndNewlines.union(.controlCharacters)), !t.isEmpty else { return nil }
        return t
    }

    /// Leest name-IDs 1, 4, 5, 6 en 16, met voorkeur voor Windows/Engels.
    private static func readNames(_ r: ByteReader, offset: Int) throws -> [Int: String] {
        let count = try r.u16(offset + 2)
        let storage = offset + (try r.u16(offset + 4))
        let wanted: Set<Int> = [1, 4, 5, 6, 16]
        var best: [Int: (score: Int, value: String)] = [:]

        for i in 0..<count {
            let rec = offset + 6 + 12 * i
            let platform = try r.u16(rec)
            let encoding = try r.u16(rec + 2)
            let language = try r.u16(rec + 4)
            let nameID = try r.u16(rec + 6)
            guard wanted.contains(nameID) else { continue }

            let score: Int
            switch platform {
            case 3 where language == 0x0409: score = 4
            case 3: score = 3
            case 0: score = 2
            case 1 where encoding == 0 && language == 0: score = 1
            default: continue
            }
            if let current = best[nameID], current.score >= score { continue }

            let length = try r.u16(rec + 8)
            let bytes = try r.slice(storage + (try r.u16(rec + 10)), length)
            let value: String?
            if platform == 1 {
                value = String(bytes: bytes, encoding: .macOSRoman) ?? String(bytes: bytes, encoding: .isoLatin1)
            } else {
                var units: [UInt16] = []
                var j = bytes.startIndex
                while j + 1 < bytes.endIndex {
                    units.append(UInt16(bytes[j]) << 8 | UInt16(bytes[j + 1]))
                    j += 2
                }
                value = String(decoding: units, as: UTF16.self)
            }
            if let value { best[nameID] = (score, value) }
        }
        return best.mapValues(\.value)
    }
}

struct ByteReader {
    let bytes: [UInt8]

    func u16(_ o: Int) throws -> Int {
        guard o >= 0, o + 2 <= bytes.count else { throw FontParseError.truncated }
        return Int(bytes[o]) << 8 | Int(bytes[o + 1])
    }

    func u32(_ o: Int) throws -> UInt32 {
        guard o >= 0, o + 4 <= bytes.count else { throw FontParseError.truncated }
        return UInt32(bytes[o]) << 24 | UInt32(bytes[o + 1]) << 16 | UInt32(bytes[o + 2]) << 8 | UInt32(bytes[o + 3])
    }

    func slice(_ o: Int, _ length: Int) throws -> ArraySlice<UInt8> {
        guard o >= 0, length >= 0, o + length <= bytes.count else { throw FontParseError.truncated }
        return bytes[o..<(o + length)]
    }
}
