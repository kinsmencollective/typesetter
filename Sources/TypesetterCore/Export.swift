import Foundation

/// Uitkomst van een export.
public struct ExportResult: Equatable, Sendable {
    /// De gemaakte bestanden.
    public var files: [URL] = []
    /// Fonts die niet op deze Mac en ook niet in een team te vinden waren.
    public var missing: [String] = []

    public init() {}
}

/// Zoekt bij de leden van een Font Book-collectie de fonts op deze Mac.
public enum CollectionMatcher {
    /// - Returns: de sleutels van de fonts die bij de collectie horen, en de leden waar niets bij gevonden is
    ///   (bijvoorbeeld systeemfonts, die Typesetter niet beheert).
    public static func match(_ members: [String], in fonts: [FontSummary]) -> (keys: [String], unmatched: [String]) {
        var keys: [String] = []
        var unmatched: [String] = []
        for member in members {
            let found: [FontSummary]
            if member.hasPrefix("name:") {
                let ps = String(member.dropFirst(5))
                found = fonts.filter { $0.key.split(separator: "+").contains { $0 == ps } }
            } else if member.hasPrefix("family:") {
                let family = String(member.dropFirst(7))
                found = fonts.filter { $0.family.caseInsensitiveCompare(family) == .orderedSame }
            } else if member.hasPrefix("face:") {
                let parts = member.dropFirst(5).split(separator: "\t", maxSplits: 1).map(String.init)
                guard parts.count == 2 else { unmatched.append(member); continue }
                found = fonts.filter {
                    $0.family.caseInsensitiveCompare(parts[0]) == .orderedSame
                        && ($0.displayName.caseInsensitiveCompare("\(parts[0]) \(parts[1])") == .orderedSame
                            || $0.displayName.lowercased().hasSuffix(" " + parts[1].lowercased()))
                }
            } else {
                found = []
            }
            if found.isEmpty { unmatched.append(member) }
            for font in found where !keys.contains(font.key) { keys.append(font.key) }
        }
        return (keys, unmatched)
    }

    /// Leesbare naam van een lid, voor meldingen ("Futura", "Helvetica-Bold").
    public static func displayName(of member: String) -> String {
        if member.hasPrefix("name:") { return String(member.dropFirst(5)) }
        if member.hasPrefix("family:") { return String(member.dropFirst(7)) }
        if member.hasPrefix("face:") { return member.dropFirst(5).replacingOccurrences(of: "\t", with: " ") }
        return member
    }
}
