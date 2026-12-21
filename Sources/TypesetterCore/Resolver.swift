import Foundation

/// De sync-regels: welke versie van een font "wint" als Macs het oneens zijn.
public enum Resolver {
    /// - Een verwijdering geldt voor alles wat vóór die verwijdering geïnstalleerd was.
    /// - Van wat daarna nog geïnstalleerd is, wint het hoogste versienummer.
    /// - Bij gelijke versie wint de laatste wijziging, en daarna de hash (zodat elke Mac hetzelfde kiest).
    public static func winner(of records: [LibraryRecord]) -> LibraryRecord? {
        guard !records.isEmpty else { return nil }
        let deletions = records.filter { !$0.present }
        let lastDeletion = deletions.map(\.changedAt).max()

        let candidates = records.filter { record in
            guard record.present else { return false }
            guard let lastDeletion else { return true }
            return record.changedAt > lastDeletion
        }

        if candidates.isEmpty {
            return deletions.max { a, b in
                (a.changedAt, a.sha256) < (b.changedAt, b.sha256)
            }
        }
        return candidates.max { a, b in
            if a.version != b.version { return a.version < b.version }
            if a.changedAt != b.changedAt { return a.changedAt < b.changedAt }
            return a.sha256 < b.sha256
        }
    }
}
