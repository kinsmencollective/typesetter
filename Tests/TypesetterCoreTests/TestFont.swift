import Foundation

/// Bouwt minimale maar geldige TrueType-bestanden (alleen `head` en `name`) voor tests.
enum TestFont {
    struct Face {
        var postScript: String
        var family = "Test Family"
        var full: String? = nil
        var version = "Version 1.000"
        var revision = 1.0
        /// Extra tekst, zodat twee bestanden met hetzelfde font een andere inhoud hebben.
        var salt = ""
    }

    static func make(_ ps: String, family: String = "Test Family", version: String = "Version 1.000",
                     revision: Double = 1.0, salt: String = "") -> Data {
        makeFace(Face(postScript: ps, family: family, version: version, revision: revision, salt: salt), base: 0)
    }

    static func collection(_ faces: [Face]) -> Data {
        let headerSize = 12 + 4 * faces.count
        var bodies: [Data] = []
        var offsets: [Int] = []
        var position = headerSize
        for face in faces {
            offsets.append(position)
            let body = makeFace(face, base: position)
            bodies.append(body)
            position += body.count
        }
        var out = Data()
        out.append(contentsOf: Array("ttcf".utf8))
        out.append(be32(0x0001_0000))
        out.append(be32(UInt32(faces.count)))
        for o in offsets { out.append(be32(UInt32(o))) }
        for b in bodies { out.append(b) }
        return out
    }

    static func makeFace(_ face: Face, base: Int) -> Data {
        // head-tabel (54 bytes), alleen fontRevision is ingevuld.
        var head = Data(count: 54)
        let fixed = UInt32(bitPattern: Int32((face.revision * 65536).rounded()))
        head.replaceSubrange(0..<4, with: be32(0x0001_0000))
        head.replaceSubrange(4..<8, with: be32(fixed))

        // name-tabel.
        var names: [(Int, String)] = [(1, face.family), (4, face.full ?? "\(face.family) \(face.postScript)"),
                                      (5, face.version), (6, face.postScript)]
        if !face.salt.isEmpty { names.insert((0, face.salt), at: 0) }
        var strings = Data()
        var records = Data()
        for (id, value) in names {
            let utf16 = value.utf16.flatMap { [UInt8($0 >> 8), UInt8($0 & 0xff)] }
            records.append(be16(3)); records.append(be16(1)); records.append(be16(0x0409))
            records.append(be16(UInt16(id))); records.append(be16(UInt16(utf16.count)))
            records.append(be16(UInt16(strings.count)))
            strings.append(contentsOf: utf16)
        }
        var name = Data()
        name.append(be16(0)); name.append(be16(UInt16(names.count))); name.append(be16(UInt16(6 + 12 * names.count)))
        name.append(records); name.append(strings)

        let tables: [(String, Data)] = [("head", head), ("name", name)]
        let directorySize = 12 + 16 * tables.count
        var out = Data()
        out.append(be32(0x0001_0000))
        out.append(be16(UInt16(tables.count))); out.append(be16(0)); out.append(be16(0)); out.append(be16(0))
        var position = directorySize
        var body = Data()
        for (tag, data) in tables {
            out.append(contentsOf: Array(tag.utf8))
            out.append(be32(0))
            out.append(be32(UInt32(base + position)))
            out.append(be32(UInt32(data.count)))
            var padded = data
            while padded.count % 4 != 0 { padded.append(0) }
            body.append(padded)
            position += padded.count
        }
        out.append(body)
        return out
    }

    private static func be16(_ v: UInt16) -> Data { Data([UInt8(v >> 8), UInt8(v & 0xff)]) }
    private static func be32(_ v: UInt32) -> Data {
        Data([UInt8(v >> 24), UInt8((v >> 16) & 0xff), UInt8((v >> 8) & 0xff), UInt8(v & 0xff)])
    }
}
