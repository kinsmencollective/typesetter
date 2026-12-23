#if os(macOS)
import AppKit
import SwiftUI
import TypesetterCore

struct MenuContentView: View {
    enum Tab: Hashable { case fonts, team, trash, settings }

    @EnvironmentObject private var coordinator: SyncCoordinator
    @State private var tab: Tab = .fonts

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            banner
            Picker("", selection: $tab) {
                Text(L10n.t("Fonts", "Fonts")).tag(Tab.fonts)
                Text(L10n.t("Team", "Team")).tag(Tab.team)
                Text(L10n.t("Prullenbak", "Trash")).tag(Tab.trash)
                Text(L10n.t("Instellingen", "Settings")).tag(Tab.settings)
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            switch tab {
            case .fonts: FontsTab()
            case .team: TeamTab()
            case .trash: TrashTab()
            case .settings: SettingsTab()
            }
        }
        .padding(12)
        .frame(width: 380, height: 520)
        .onAppear {
            switch coordinator.initialTab {
            case "team": tab = .team
            case "settings": tab = .settings
            default: break
            }
        }
    }

    // MARK: Kop

    private var header: some View {
        HStack(alignment: .center, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Typesetter").font(.headline)
                TimelineView(.periodic(from: .now, by: 30)) { _ in
                    Text(statusText)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }
            Spacer()
            if coordinator.phase == .syncing {
                ProgressView().controlSize(.small)
            } else {
                Button {
                    coordinator.syncNow(manual: true)
                } label: {
                    Label(L10n.t("Sync nu", "Sync now"), systemImage: "arrow.triangle.2.circlepath")
                }
                .disabled(coordinator.phase == .noICloud)
            }
        }
    }

    private var statusText: String {
        switch coordinator.phase {
        case .starting: return L10n.t("Bezig met opstarten…", "Starting…")
        case .noICloud: return L10n.t("iCloud Drive staat niet aan op deze Mac", "iCloud Drive is off on this Mac")
        case .awaitingFirstSync: return L10n.t("Wacht op je akkoord voor de eerste sync", "Waiting for you to approve the first sync")
        case .syncing: return L10n.t("Bezig met syncen…", "Syncing…")
        case .failed(let message): return message
        case .idle:
            if coordinator.paused { return L10n.t("Gepauzeerd", "Paused") }
            guard let last = coordinator.lastSync else { return L10n.t("Klaar", "Ready") }
            var text = L10n.t("Gesynct \(L10n.relative(last))", "Synced \(L10n.relative(last))")
            if let waiting = coordinator.report?.waiting, !waiting.isEmpty {
                text += L10n.t(" · \(L10n.fonts(waiting.count)) onderweg", " · \(L10n.fonts(waiting.count)) on the way")
            }
            return text
        }
    }

    // MARK: Meldingen bovenin

    @ViewBuilder
    private var banner: some View {
        if coordinator.phase == .noICloud {
            Callout(systemImage: "icloud.slash",
                    text: L10n.t("Zet iCloud Drive aan in Systeeminstellingen → [je naam] → iCloud. Typesetter bewaart je bibliotheek daar.",
                                 "Turn on iCloud Drive in System Settings → [your name] → iCloud. Typesetter keeps your library there.")) {
                Button(L10n.t("Opnieuw proberen", "Try again")) { coordinator.retryStart() }
            }
        } else if coordinator.phase == .awaitingFirstSync {
            Callout(systemImage: "checklist",
                    text: L10n.t("Bekijk eerst wat de eerste sync op deze Mac gaat doen.",
                                 "First, review what the first sync will do on this Mac.")) {
                Button(L10n.t("Bekijk overzicht", "Review")) { coordinator.showFirstSyncOverview() }
            }
        } else if let message = coordinator.message {
            Callout(systemImage: "info.circle", text: message) {
                Button(L10n.t("OK", "OK")) { coordinator.dismissMessage() }
            }
        } else if let problems = coordinator.report?.problems, !problems.isEmpty {
            DisclosureGroup {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(Array(problems.enumerated()), id: \.offset) { _, problem in
                        Text(L10n.describe(problem)).font(.caption).foregroundStyle(.secondary)
                    }
                }
            } label: {
                Label(L10n.t("\(problems.count) aandachtspunt(en)", "\(problems.count) issue(s)"),
                      systemImage: "exclamationmark.triangle")
                    .font(.caption)
            }
        }
    }
}

struct Callout<Actions: View>: View {
    let systemImage: String
    let text: String
    @ViewBuilder let actions: () -> Actions

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: systemImage).foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 6) {
                Text(text).font(.callout).fixedSize(horizontal: false, vertical: true)
                actions()
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
    }
}

// MARK: - Fonts

struct FontsTab: View {
    @EnvironmentObject private var coordinator: SyncCoordinator
    @State private var search = ""
    @State private var expanded: Set<String> = []

    private var groups: [FontFamilyGroup] {
        let all = coordinator.localFonts
        guard !search.isEmpty else { return FontFamilyGroup.group(all) }
        return FontFamilyGroup.group(all.filter {
            $0.displayName.localizedCaseInsensitiveContains(search) || $0.family.localizedCaseInsensitiveContains(search)
        })
    }

    var body: some View {
        let groups = self.groups
        VStack(alignment: .leading, spacing: 8) {
            TextField(L10n.t("Zoeken", "Search"), text: $search)
                .textFieldStyle(.roundedBorder)

            Text(countsText)
                .font(.caption)
                .foregroundStyle(.secondary)

            if coordinator.isFollower, !coordinator.localOnlyFonts.isEmpty, search.isEmpty {
                let count = coordinator.localOnlyFonts.count
                let primary = coordinator.mode?.primaryName ?? L10n.t("de hoofd-Mac", "the main Mac")
                HStack(spacing: 8) {
                    Image(systemName: "laptopcomputer").foregroundStyle(.secondary)
                    Text(L10n.t("\(L10n.fonts(count)) alleen op deze Mac, niet op \(primary)",
                                "\(L10n.fonts(count)) only on this Mac, not on \(primary)"))
                        .font(.caption)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    Button(L10n.t("Opschonen…", "Clean up…")) { coordinator.removeLocalOnlyFonts() }
                        .controlSize(.small)
                }
                .padding(8)
                .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
            }

            if groups.isEmpty, coordinator.report == nil, coordinator.preview == nil {
                // De eerste ronde na het opstarten loopt nog.
                VStack(spacing: 8) {
                    ProgressView()
                    Text(L10n.t("Typesetter vergelijkt je fonts met je andere Macs…", "Typesetter is comparing your fonts with your other Macs…"))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if groups.isEmpty {
                ContentUnavailableView(search.isEmpty ? L10n.t("Nog geen fonts", "No fonts yet") : L10n.t("Niets gevonden", "Nothing found"),
                                       systemImage: "textformat",
                                       description: Text(search.isEmpty
                                                         ? L10n.t("Installeer fonts met Font Book; Typesetter neemt ze vanzelf mee.",
                                                                  "Install fonts with Font Book; Typesetter picks them up automatically.")
                                                         : ""))
                    .frame(maxHeight: .infinity)
            } else {
                List {
                    ForEach(groups) { group in
                        if group.fonts.count == 1, let only = group.fonts.first {
                            FontRow(font: only)
                        } else {
                            DisclosureGroup(isExpanded: isExpanded(group.name)) {
                                ForEach(group.fonts) { font in
                                    FontRow(font: font, inFamily: true)
                                }
                            } label: {
                                FamilyRow(group: group)
                            }
                        }
                    }
                }
                .listStyle(.plain)
            }
        }
        .onAppear { expanded = coordinator.initiallyExpandedFamilies }
    }

    /// Tijdens zoeken staan alle gevonden families open.
    private func isExpanded(_ family: String) -> Binding<Bool> {
        Binding(get: { !search.isEmpty || expanded.contains(family) },
                set: { open in
                    if open { expanded.insert(family) } else { expanded.remove(family) }
                })
    }

    private var countsText: String {
        let fonts = coordinator.localFonts
        let families = Set(fonts.map(\.family)).count
        let familyText = families == 1 ? L10n.t("1 familie", "1 family") : L10n.t("\(families) families", "\(families) families")
        var text = L10n.t("Op deze Mac: \(L10n.fonts(fonts.count)) in \(familyText)",
                          "On this Mac: \(L10n.fonts(fonts.count)) in \(familyText)")
        if let report = coordinator.report {
            text += L10n.t(" · Bibliotheek: \(L10n.fonts(report.libraryCount))", " · Library: \(L10n.fonts(report.libraryCount))")
        }
        return text
    }
}

/// Kopregel van een familie, met één schakelaar voor alle stijlen.
struct FamilyRow: View {
    @EnvironmentObject private var coordinator: SyncCoordinator
    let group: FontFamilyGroup

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 1) {
                Text(group.name)
                    .fontWeight(.medium)
                    .lineLimit(1)
                Text(details)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            // Aan zolang er nog een stijl gesynct wordt; omzetten geldt voor de hele familie.
            Toggle(isOn: Binding(get: { group.syncedCount > 0 },
                                 set: { coordinator.setExcluded(group.fonts.map(\.key), !$0) })) {
                EmptyView()
            }
            .toggleStyle(.switch)
            .controlSize(.mini)
            .labelsHidden()
            .help(L10n.t("Hele familie syncen of niet", "Sync the whole family or not"))
        }
        .opacity(group.syncedCount == 0 ? 0.6 : 1)
        .contextMenu {
            TeamMenuItems(keys: group.fonts.map(\.key),
                          inTeams: group.fonts.dropFirst().reduce(Set(group.fonts.first?.teamIDs ?? [])) { $0.intersection($1.teamIDs) },
                          displayName: group.name)
        }
    }

    private var details: String {
        let count = group.fonts.count
        var text = L10n.t("\(count) stijlen", "\(count) styles")
        let excluded = count - group.syncedCount
        if excluded == count {
            text += L10n.t(" · niet syncen", " · not synced")
        } else if excluded > 0 {
            text += L10n.t(" · \(excluded) niet syncen", " · \(excluded) not synced")
        }
        let localOnly = group.fonts.filter(\.localOnly).count
        if localOnly == count {
            text += L10n.t(" · alleen lokaal", " · this Mac only")
        } else if localOnly > 0 {
            text += L10n.t(" · \(localOnly) alleen lokaal", " · \(localOnly) this Mac only")
        }
        let teamIDs = Set(group.fonts.flatMap(\.teamIDs))
        for id in teamIDs.sorted() { text += " · " + coordinator.teamName(id) }
        return text
    }
}

struct FontRow: View {
    @EnvironmentObject private var coordinator: SyncCoordinator
    let font: FontSummary
    /// Binnen een uitgeklapte familie: de familienaam niet nog eens herhalen.
    var inFamily = false

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 1) {
                Text(font.displayName)
                    .lineLimit(1)
                Text(details)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            Toggle(isOn: Binding(get: { !font.excluded }, set: { coordinator.setExcluded(font.key, !$0) })) {
                EmptyView()
            }
            .toggleStyle(.switch)
            .controlSize(.mini)
            .labelsHidden()
            .help(font.excluded ? L10n.t("Niet syncen: blijft alleen op deze Mac", "Don't sync: stays on this Mac only")
                                : L10n.t("Wordt gesynct", "Syncing"))
        }
        .opacity(font.excluded ? 0.6 : 1)
        .contextMenu {
            TeamMenuItems(keys: [font.key], inTeams: Set(font.teamIDs), displayName: font.displayName)
        }
    }

    private var details: String {
        var parts: [String] = inFamily ? [] : [font.family]
        if !font.versionString.isEmpty { parts.append(font.versionString) }
        if font.excluded { parts.append(L10n.t("niet syncen", "not synced")) }
        if font.localOnly { parts.append(L10n.t("alleen lokaal", "this Mac only")) }
        parts += font.teamIDs.map { coordinator.teamName($0) }
        return parts.joined(separator: " · ")
    }
}

/// Rechtsklik-menu: delen met of weghalen uit een team.
struct TeamMenuItems: View {
    @EnvironmentObject private var coordinator: SyncCoordinator
    let keys: [String]
    /// Teams waar (alle) fonts al in zitten.
    let inTeams: Set<String>
    let displayName: String

    var body: some View {
        let teams = coordinator.teams.filter { $0.available && $0.canWrite }
        if teams.isEmpty {
            Text(L10n.t("Geen team om mee te delen", "No team to share with"))
        }
        ForEach(teams) { team in
            if inTeams.contains(team.teamID) {
                Button(L10n.t("Haal uit \(team.name)…", "Remove from \(team.name)…")) {
                    coordinator.remove(keys, from: team, displayName: displayName)
                }
            } else {
                Button(L10n.t("Deel met \(team.name)", "Share with \(team.name)")) {
                    coordinator.share(keys, with: team)
                }
            }
        }
    }
}

// MARK: - Prullenbak

struct TrashTab: View {
    @EnvironmentObject private var coordinator: SyncCoordinator

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if coordinator.trash.isEmpty {
                ContentUnavailableView(L10n.t("Prullenbak is leeg", "Trash is empty"), systemImage: "trash",
                                       description: Text(L10n.t("Verwijderde en vervangen fonts blijven hier 30 dagen staan.",
                                                                "Removed and replaced fonts stay here for 30 days.")))
                    .frame(maxHeight: .infinity)
            } else {
                List(coordinator.trash) { entry in
                    TrashRow(entry: entry)
                }
                .listStyle(.plain)
                Text(L10n.t("Items blijven 30 dagen bewaard.", "Items are kept for 30 days."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

struct TrashRow: View {
    @EnvironmentObject private var coordinator: SyncCoordinator
    let entry: TrashEntry

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 1) {
                Text(entry.displayName).lineLimit(1)
                Text(details)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            Spacer()
            switch entry.reason {
            case .deleted:
                Button(L10n.t("Zet terug", "Restore")) { coordinator.restore(entry) }
                    .controlSize(.small)
                    .disabled(!canRestore)
            case .replaced:
                // Een oudere versie terugzetten heeft geen zin: de nieuwste versie wint altijd.
                // Wel kun je het bestand zelf pakken.
                Button(L10n.t("Toon", "Show")) { coordinator.revealInFinder(entry) }
                    .controlSize(.small)
                    .help(L10n.t("Toon het oude bestand in de Finder", "Show the old file in Finder"))
            }
        }
    }

    /// Een teamfont terugzetten mag alleen met schrijfrechten in dat team.
    private var canRestore: Bool {
        guard let id = entry.library else { return true }
        return coordinator.teams.first { $0.teamID == id }?.canWrite ?? false
    }

    private var details: String {
        let when = L10n.relative(entry.removedAt.date)
        if let id = entry.library {
            let team = coordinator.teamName(id)
            return L10n.t("Uit \(team) gehaald \(when) door \(entry.removedBy)", "Removed from \(team) \(when) by \(entry.removedBy)")
        }
        let version = entry.versionString.isEmpty ? "" : " · \(entry.versionString)"
        switch entry.reason {
        case .deleted:
            return L10n.t("Verwijderd \(when) op \(entry.removedBy)", "Removed \(when) on \(entry.removedBy)") + version
        case .replaced:
            return L10n.t("Oudere versie, vervangen \(when)", "Older version, replaced \(when)") + version
        }
    }
}

// MARK: - Instellingen

/// Samenvoegen, of één hoofd-Mac die de rest volgt.
struct SyncModeView: View {
    @EnvironmentObject private var coordinator: SyncCoordinator

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).fontWeight(.medium)
            Text(explanation)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                if !coordinator.isPrimary {
                    Button(L10n.t("Maak deze Mac de hoofd-Mac…", "Make this the main Mac…")) { coordinator.makePrimary() }
                }
                if coordinator.mode?.kind == .primary {
                    Button(L10n.t("Terug naar samenvoegen…", "Back to merging…")) { coordinator.useMergeMode() }
                }
            }
            .controlSize(.small)
            .disabled(coordinator.report == nil)
        }
    }

    private var title: String {
        if coordinator.isPrimary { return L10n.t("Deze Mac is de hoofd-Mac", "This is the main Mac") }
        if coordinator.isFollower {
            let name = coordinator.mode?.primaryName ?? "?"
            return L10n.t("Deze Mac volgt \(name)", "This Mac follows \(name)")
        }
        return L10n.t("Samenvoegen", "Merge")
    }

    private var explanation: String {
        if coordinator.isPrimary {
            return L10n.t("Je andere Macs krijgen precies de fonts en collecties van deze Mac.",
                          "Your other Macs get exactly this Mac's fonts and collections.")
        }
        if coordinator.isFollower {
            return L10n.t("Wat je hier weggooit komt terug. Wat je hier extra installeert blijft staan als 'alleen lokaal'; ruim dat op in het tabblad Fonts.",
                          "Anything you delete here comes back. Anything extra you install here stays as 'this Mac only'; clean it up in the Fonts tab.")
        }
        return L10n.t("Alle Macs delen alles: wat je op de ene Mac installeert of weggooit, gebeurt ook op de andere.",
                      "All Macs share everything: what you install or delete on one Mac also happens on the others.")
    }
}

struct SettingsTab: View {
    @EnvironmentObject private var coordinator: SyncCoordinator

    var body: some View {
        Form {
            Toggle(L10n.t("Sync pauzeren", "Pause syncing"), isOn: $coordinator.paused)
            Toggle(L10n.t("Starten bij inloggen", "Launch at login"),
                   isOn: Binding(get: { coordinator.launchAtLogin }, set: { coordinator.setLaunchAtLogin($0) }))
                .disabled(!LoginItem.isAvailable)
            Toggle(L10n.t("Melding bij nieuwe of verwijderde fonts", "Notify about new or removed fonts"),
                   isOn: $coordinator.notificationsEnabled)
            Toggle(isOn: $coordinator.syncCollections) {
                Text(L10n.t("Font Book-collecties syncen", "Sync Font Book collections"))
                if coordinator.syncCollections, let count = coordinator.report?.collectionCount {
                    Text(count == 1 ? L10n.t("1 collectie", "1 collection") : L10n.t("\(count) collecties", "\(count) collections"))
                }
            }

            Section(L10n.t("Sync-modus", "Sync mode")) {
                SyncModeView()
            }

            LabeledContent(L10n.t("Deze Mac", "This Mac"), value: coordinator.deviceName)
            if let names = coordinator.report?.deviceNames, !names.isEmpty {
                LabeledContent(L10n.t("Macs", "Macs"), value: names.joined(separator: ", "))
            }
            LabeledContent(L10n.t("Bibliotheek", "Library")) {
                Button(L10n.t("Toon in Finder", "Show in Finder")) { coordinator.revealLibrary() }
                    .controlSize(.small)
            }
            LabeledContent(L10n.t("Logboek", "Log")) {
                Button(L10n.t("Toon in Finder", "Show in Finder")) { coordinator.revealLog() }
                    .controlSize(.small)
            }

            if !LoginItem.isAvailable {
                Text(L10n.t("Starten bij inloggen en meldingen werken alleen als Typesetter als app is gebouwd (scripts/build-app.sh).",
                            "Launch at login and notifications only work when Typesetter is built as an app (scripts/build-app.sh)."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(maxHeight: .infinity)

        HStack {
            Text(appVersion).font(.caption).foregroundStyle(.secondary)
            Spacer()
            Button(L10n.t("Stop Typesetter", "Quit Typesetter")) { NSApplication.shared.terminate(nil) }
                .controlSize(.small)
        }
    }

    private var appVersion: String {
        let v = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
        return "Typesetter \(v)"
    }
}
#endif
