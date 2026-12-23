#if os(macOS)
import AppKit
import TypesetterCore

/// Houdt per team een collectie "Team – <naam>" in Font Book bij.
enum FontCollections {
    private static let namesKey = "fontCollections"
    private static let signaturesKey = "fontCollectionSignatures"

    static func collectionName(for team: TeamSummary) -> String { "Team – \(team.name)" }

    static func update(for teams: [TeamSummary]) {
        let defaults = UserDefaults.standard
        let previous = Set(defaults.stringArray(forKey: namesKey) ?? [])
        var signatures = defaults.dictionary(forKey: signaturesKey) as? [String: String] ?? [:]
        var current = Set<String>()

        for team in teams where team.available {
            let name = collectionName(for: team)
            current.insert(name)
            let postScriptNames = team.fonts.flatMap { $0.key.split(separator: "+").map(String.init) }.sorted()
            let signature = postScriptNames.joined(separator: ",")
            if signatures[name] == signature { continue } // niets veranderd
            let descriptors = postScriptNames.map { NSFontDescriptor(fontAttributes: [.name: $0]) }
            let collection = NSFontCollection(descriptors: descriptors)
            do {
                try NSFontCollection.show(collection, withName: NSFontCollection.Name(rawValue: name), visibility: .user)
                signatures[name] = signature
            } catch {
                signatures[name] = nil
            }
        }

        // Collecties van teams die je hebt verlaten weer weghalen.
        for gone in previous.subtracting(current) {
            try? NSFontCollection.hide(withName: NSFontCollection.Name(rawValue: gone), visibility: .user)
            signatures[gone] = nil
        }
        defaults.set(Array(current), forKey: namesKey)
        defaults.set(signatures, forKey: signaturesKey)
    }
}

/// Je eigen Font Book-collecties, zoals de sync ze ziet.
///
/// Alleen gewone collecties met losse fonts of hele families gaan mee. Slimme collecties,
/// de collecties van macOS zelf en de teamcollecties van Typesetter blijven buiten de sync.
final class FontBookCollections: FontCollectionStore, @unchecked Sendable {
    static let enabledKey = "syncCollections"

    /// Waar macOS de collecties van deze gebruiker bewaart.
    static var folder: URL { Paths.home.appendingPathComponent("Library/FontCollections", isDirectory: true) }

    private var isEnabled: Bool { UserDefaults.standard.object(forKey: Self.enabledKey) as? Bool ?? true }

    /// Namen van alle collecties van deze gebruiker, ook die we niet syncen.
    private func userCollectionNames() -> [String]? {
        let fm = FileManager.default
        guard fm.fileExists(atPath: Self.folder.path) else { return [] }
        guard let files = try? fm.contentsOfDirectory(atPath: Self.folder.path) else { return nil }
        return files.filter { $0.hasSuffix(".collection") && !$0.hasPrefix(".") }
            .map { String($0.dropLast(".collection".count)) }
    }

    private static func isOwnedByOthers(_ name: String) -> Bool {
        name.hasPrefix("Team – ") || name.hasPrefix("com.apple.")
    }

    /// De leden van een collectie, of `nil` als hij niet gesynct kan worden (bijvoorbeeld een slimme collectie).
    static func members(of name: String) -> [String]? {
        guard let collection = NSFontCollection(name: NSFontCollection.Name(rawValue: name), visibility: .user),
              let descriptors = collection.queryDescriptors, !descriptors.isEmpty,
              (collection.exclusionDescriptors ?? []).isEmpty else { return nil }
        var members: [String] = []
        for descriptor in descriptors {
            let attributes = descriptor.fontAttributes
            if let ps = attributes[.name] as? String {
                members.append("name:\(ps)")
            } else if let family = attributes[.family] as? String {
                if let face = attributes[.face] as? String {
                    members.append("face:\(family)\t\(face)")
                } else {
                    members.append("family:\(family)")
                }
            } else {
                return nil // een zoekvraag die we niet kunnen nabouwen
            }
        }
        return Array(Set(members)).sorted()
    }

    func readCollections() -> [String: [String]]? {
        guard isEnabled, let names = userCollectionNames() else { return nil }
        var result: [String: [String]] = [:]
        for name in names where !Self.isOwnedByOthers(name) {
            if let members = Self.members(of: name) { result[name] = members }
        }
        return result
    }

    func writeCollection(_ name: String, members: [String]) throws {
        guard !Self.isOwnedByOthers(name) else { return }
        // Een slimme collectie met dezelfde naam laten we met rust.
        if (userCollectionNames() ?? []).contains(name), Self.members(of: name) == nil,
           NSFontCollection(name: NSFontCollection.Name(rawValue: name), visibility: .user)?.queryDescriptors?.isEmpty == false {
            return
        }
        let descriptors: [NSFontDescriptor] = members.compactMap { member in
            if member.hasPrefix("name:") {
                return NSFontDescriptor(fontAttributes: [.name: String(member.dropFirst(5))])
            }
            if member.hasPrefix("family:") {
                return NSFontDescriptor(fontAttributes: [.family: String(member.dropFirst(7))])
            }
            if member.hasPrefix("face:") {
                let parts = member.dropFirst(5).split(separator: "\t", maxSplits: 1).map(String.init)
                guard parts.count == 2 else { return nil }
                return NSFontDescriptor(fontAttributes: [.family: parts[0], .face: parts[1]])
            }
            return nil
        }
        try NSFontCollection.show(NSFontCollection(descriptors: descriptors),
                                  withName: NSFontCollection.Name(rawValue: name), visibility: .user)
    }

    func deleteCollection(_ name: String) throws {
        guard !Self.isOwnedByOthers(name) else { return }
        try NSFontCollection.hide(withName: NSFontCollection.Name(rawValue: name), visibility: .user)
    }
}
#endif
