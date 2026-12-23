#if os(macOS)
import AppKit
import Foundation
import SwiftUI

/// Zoekt nieuwe versies in de openbare repository `kinsmencollective/typesetter-releases`
/// (bestand `latest.json`: versie, download-adres, notities) en installeert ze: downloaden, uitpakken, de app vervangen en opnieuw starten.
@MainActor
final class Updater: ObservableObject {
    struct Release: Equatable {
        var version: String
        var zipURL: URL
        var notes: String
    }

    enum State: Equatable {
        case idle
        case checking
        case upToDate
        case available
        case downloading
        case installing
        case failed(String)
    }

    @Published private(set) var state: State = .idle
    @Published private(set) var available: Release?
    @Published private(set) var lastCheck: Date?
    @Published var autoCheck: Bool = UserDefaults.standard.object(forKey: "autoCheckUpdates") as? Bool ?? true {
        didSet { UserDefaults.standard.set(autoCheck, forKey: "autoCheckUpdates") }
    }

    /// Waar de nieuwste versie staat. In de automatische test een eigen adres (`TYPESETTER_E2E_UPDATE`).
    private let feed: URL
    private let e2e: Bool
    private var timer: Timer?

    var currentVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    }

    init() {
        let env = ProcessInfo.processInfo.environment
        if let test = env["TYPESETTER_E2E_UPDATE"], let url = URL(string: test) {
            feed = url
            e2e = true
        } else {
            feed = URL(string: "https://raw.githubusercontent.com/kinsmencollective/typesetter-releases/main/latest.json")!
            e2e = false
        }
        if env["TYPESETTER_DEMO"] == "1" {
            if env["TYPESETTER_DEMO_UPDATE"] == "1" {
                available = Release(version: "0.6.0", zipURL: URL(string: "https://example.invalid")!, notes: "")
                state = .available
            }
            return
        }
        if e2e {
            Task { await check(manual: false); if available != nil { await install() } }
            return
        }
        // Kort na het opstarten, en daarna elke zes uur.
        DispatchQueue.main.asyncAfter(deadline: .now() + 20) { [weak self] in
            guard let self, self.autoCheck else { return }
            Task { await self.check(manual: false) }
        }
        timer = Timer.scheduledTimer(withTimeInterval: 6 * 3600, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.autoCheck else { return }
                Task { await self.check(manual: false) }
            }
        }
    }

    // MARK: Zoeken

    /// `latest.json` in de openbare repository.
    private struct Feed: Decodable {
        var version: String
        var url: URL
        var notes: String?
    }

    func check(manual: Bool) async {
        guard state != .checking, state != .downloading, state != .installing else { return }
        state = .checking
        do {
            let request = URLRequest(url: feed, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30)
            let (data, response) = try await URLSession.shared.data(for: request)
            if let http = response as? HTTPURLResponse, http.statusCode == 404 {
                // Nog niets gepubliceerd.
                available = nil
                state = .upToDate
                lastCheck = Date()
                return
            }
            if let http = response as? HTTPURLResponse, http.statusCode != 200 {
                throw UpdateError.server(http.statusCode)
            }
            let release = try JSONDecoder().decode(Feed.self, from: data)
            let version = Self.version(fromTag: release.version)
            lastCheck = Date()
            if Self.isNewer(version, than: currentVersion) {
                available = Release(version: version, zipURL: release.url, notes: release.notes ?? "")
                state = .available
                SyncLog.write("update gevonden: \(version)")
            } else {
                available = nil
                state = .upToDate
            }
        } catch {
            SyncLog.write("zoeken naar updates mislukt: \(error)")
            // Automatisch zoeken zonder internet: geen melding.
            state = manual ? .failed(L10n.t("Zoeken naar updates lukte niet. Is er internet?",
                                            "Couldn't check for updates. Are you online?")) : (available == nil ? .idle : .available)
        }
    }

    /// "v0.5.4-build.33" → "0.5.4".
    static func version(fromTag tag: String) -> String {
        var v = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
        if let dash = v.firstIndex(of: "-") { v = String(v[..<dash]) }
        return v
    }

    static func isNewer(_ a: String, than b: String) -> Bool {
        let x = a.split(separator: ".").map { Int($0) ?? 0 }
        let y = b.split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<max(x.count, y.count) {
            let p = i < x.count ? x[i] : 0
            let q = i < y.count ? y[i] : 0
            if p != q { return p > q }
        }
        return false
    }

    // MARK: Installeren

    enum UpdateError: LocalizedError {
        case server(Int)
        case badDownload
        case notInApplications
        case notWritable(String)

        var errorDescription: String? {
            switch self {
            case .server(let code):
                return L10n.t("De server gaf een fout (\(code)).", "The server returned an error (\(code)).")
            case .badDownload:
                return L10n.t("De download klopt niet. Probeer het later nog eens.", "The download isn't right. Try again later.")
            case .notInApplications:
                return L10n.t("Zet Typesetter eerst in de map Apps (Programma's) en open hem daar; dan kan hij zichzelf bijwerken.",
                              "Move Typesetter to the Applications folder first and open it there; then it can update itself.")
            case .notWritable(let folder):
                return L10n.t("Typesetter mag de map \(folder) niet wijzigen. Installeer deze versie met de hand.",
                              "Typesetter isn't allowed to change the \(folder) folder. Install this version by hand.")
            }
        }
    }

    func install() async {
        guard let release = available, state != .downloading, state != .installing else { return }
        let target = Bundle.main.bundleURL
        do {
            if target.path.contains("/AppTranslocation/") { throw UpdateError.notInApplications }
            let folder = target.deletingLastPathComponent()
            guard FileManager.default.isWritableFile(atPath: folder.path) else {
                throw UpdateError.notWritable(folder.lastPathComponent)
            }

            state = .downloading
            SyncLog.write("update downloaden: \(release.zipURL)")
            let work = FileManager.default.temporaryDirectory.appendingPathComponent("TypesetterUpdate-\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
            let zip = work.appendingPathComponent("update.zip")
            let (download, response) = try await URLSession.shared.download(from: release.zipURL)
            if let http = response as? HTTPURLResponse, http.statusCode != 200 { throw UpdateError.server(http.statusCode) }
            try FileManager.default.moveItem(at: download, to: zip)

            let unpacked = work.appendingPathComponent("app")
            try await Self.run("/usr/bin/ditto", ["-x", "-k", zip.path, unpacked.path])
            let items = (try? FileManager.default.contentsOfDirectory(at: unpacked, includingPropertiesForKeys: nil)) ?? []
            guard let newApp = items.first(where: { $0.pathExtension == "app" }),
                  let info = Bundle(url: newApp)?.infoDictionary,
                  info["CFBundleIdentifier"] as? String == Bundle.main.bundleIdentifier,
                  info["CFBundleShortVersionString"] as? String == release.version else {
                throw UpdateError.badDownload
            }

            state = .installing
            SyncLog.write("update \(release.version) installeren in \(target.path)")
            // Een klein script wacht tot deze app gestopt is, zet de nieuwe op zijn plek en start hem.
            // Gaat er iets mis, dan komt de oude versie terug.
            let script = """
            while /bin/kill -0 "$1" 2>/dev/null; do /bin/sleep 0.2; done
            /bin/rm -rf "$2.old"
            if /bin/mv "$2" "$2.old" && /usr/bin/ditto "$3" "$2"; then
              /bin/rm -rf "$2.old"
            else
              /bin/rm -rf "$2"; /bin/mv "$2.old" "$2"
            fi
            /usr/bin/xattr -dr com.apple.quarantine "$2" 2>/dev/null
            /usr/bin/open "$2"
            /bin/rm -rf "$4"
            """
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/bin/sh")
            process.arguments = ["-c", script, "typesetter-update",
                                 String(ProcessInfo.processInfo.processIdentifier), target.path, newApp.path, work.path]
            try process.run()
            NSApp.terminate(nil)
        } catch {
            SyncLog.write("update mislukt: \(error)")
            state = .failed((error as? LocalizedError)?.errorDescription ?? error.localizedDescription)
        }
    }

    private static func run(_ tool: String, _ arguments: [String]) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: tool)
            process.arguments = arguments
            process.terminationHandler = { p in
                if p.terminationStatus == 0 { continuation.resume() } else { continuation.resume(throwing: UpdateError.badDownload) }
            }
            do { try process.run() } catch { continuation.resume(throwing: error) }
        }
    }
}

/// Instellingen: versie en bijwerken.
struct UpdatesCard: View {
    @EnvironmentObject private var updater: Updater

    var body: some View {
        KCard(padding: 4) {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(L10n.t("Versie \(updater.currentVersion)", "Version \(updater.currentVersion)")).kText(.body)
                    Text(status).kText(.caption, KColor.inkMuted).lineLimit(2)
                }
                Spacer(minLength: 8)
                if updater.state == .available {
                    Button(L10n.t("Installeer", "Install")) { Task { await updater.install() } }
                        .buttonStyle(.kinsmen(.primary, .sm))
                } else if updater.state == .checking || updater.state == .downloading || updater.state == .installing {
                    ProgressView().controlSize(.small)
                } else {
                    Button(L10n.t("Zoek naar updates", "Check for updates")) { Task { await updater.check(manual: true) } }
                        .buttonStyle(.kinsmen(.outline, .sm))
                }
            }
            .padding(.horizontal, 8)
            .frame(minHeight: 48)
            Rectangle().fill(KColor.line).frame(height: 1).padding(.horizontal, 8)
            Toggle(isOn: $updater.autoCheck) {
                Text(L10n.t("Automatisch zoeken naar updates", "Check for updates automatically")).kText(.body)
            }
            .toggleStyle(KSwitchStyle())
            .padding(.horizontal, 8)
            .frame(minHeight: 44)
        }
    }

    private var status: String {
        switch updater.state {
        case .idle: return L10n.t("Updates komen uit kinsmencollective/typesetter-releases", "Updates come from kinsmencollective/typesetter-releases")
        case .checking: return L10n.t("Zoeken…", "Checking…")
        case .upToDate: return L10n.t("Je hebt de nieuwste versie.", "You're up to date.")
        case .available: return L10n.t("Versie \(updater.available?.version ?? "") staat klaar.", "Version \(updater.available?.version ?? "") is available.")
        case .downloading: return L10n.t("Downloaden…", "Downloading…")
        case .installing: return L10n.t("Installeren; Typesetter start zo opnieuw.", "Installing; Typesetter will restart.")
        case .failed(let text): return text
        }
    }
}

/// Melding bovenin als er een nieuwe versie is.
struct UpdateBanner: View {
    @EnvironmentObject private var updater: Updater

    var body: some View {
        if updater.state == .available || updater.state == .downloading || updater.state == .installing,
           let release = updater.available {
            KCallout(systemImage: "arrow.down.circle",
                     text: updater.state == .available
                        ? L10n.t("Versie \(release.version) staat klaar.", "Version \(release.version) is available.")
                        : L10n.t("Versie \(release.version) wordt geïnstalleerd…", "Installing version \(release.version)…")) {
                if updater.state == .available {
                    Button(L10n.t("Installeer en herstart", "Install and restart")) { Task { await updater.install() } }
                        .buttonStyle(.kinsmen(.primary, .sm))
                }
            }
        }
    }
}
#endif
