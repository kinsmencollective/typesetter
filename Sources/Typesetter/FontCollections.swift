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
#endif
