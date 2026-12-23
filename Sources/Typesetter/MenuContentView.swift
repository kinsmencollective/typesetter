#if os(macOS)
import AppKit
import SwiftUI
import TypesetterCore

struct MenuContentView: View {
    enum Tab: Hashable { case fonts, team, settings }

    @EnvironmentObject private var coordinator: SyncCoordinator
    @State private var tab: Tab = .fonts

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            UpdateBanner()
            banner
            KSegmented(selection: $tab, options: [
                (.fonts, L10n.t("Fonts", "Fonts")),
                (.team, L10n.t("Team", "Team")),
                (.settings, L10n.t("Instellingen", "Settings")),
            ])

            switch tab {
            case .fonts: FontsTab()
            case .team: TeamTab()
            case .settings: SettingsTab()
            }
        }
        .padding(16)
        .frame(width: 400, height: 560)
        .background(KColor.page)
        .tint(KColor.ink)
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
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Typesetter").kText(.heading)
                TimelineView(.periodic(from: .now, by: 30)) { _ in
                    Text(statusText)
                        .kText(.small, KColor.inkMuted)
                        .lineLimit(2)
                }
            }
            Spacer()
            Button {
                LibraryWindow.shared.show(coordinator: coordinator)
            } label: {
                Image(systemName: "rectangle.split.3x1")
            }
            .buttonStyle(.kinsmen(.outline, .sm, iconOnly: true))
            .help(L10n.t("Open de bibliotheek met alle fonts op deze Mac", "Open the library with all fonts on this Mac"))
            if coordinator.phase == .syncing {
                ProgressView().controlSize(.small).frame(width: 32, height: 32)
            } else {
                Button {
                    coordinator.syncNow(manual: true)
                } label: {
                    Label(L10n.t("Sync nu", "Sync now"), systemImage: "arrow.triangle.2.circlepath")
                }
                .buttonStyle(.kinsmen(.outline, .sm))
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
        case .failed: return L10n.t("Er ging iets mis", "Something went wrong")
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
            KCallout(tone: .warning, systemImage: "icloud.slash",
                     text: L10n.t("Zet iCloud Drive aan in Systeeminstellingen → [je naam] → iCloud. Typesetter bewaart je bibliotheek daar.",
                                  "Turn on iCloud Drive in System Settings → [your name] → iCloud. Typesetter keeps your library there.")) {
                Button(L10n.t("Opnieuw proberen", "Try again")) { coordinator.retryStart() }
                    .buttonStyle(.kinsmen(.outline, .sm))
            }
        } else if coordinator.phase == .awaitingFirstSync {
            KCallout(systemImage: "checklist",
                     text: L10n.t("Bekijk eerst wat de eerste sync op deze Mac gaat doen.",
                                  "First, review what the first sync will do on this Mac.")) {
                Button(L10n.t("Bekijk overzicht", "Review")) { coordinator.showFirstSyncOverview() }
                    .buttonStyle(.kinsmen(.primary, .sm))
            }
        } else if case .failed(let text) = coordinator.phase {
            KCallout(tone: .danger, systemImage: "exclamationmark.triangle", text: text)
        } else if let message = coordinator.message {
            KCallout(systemImage: "info.circle", text: message) {
                Button(L10n.t("OK", "OK")) { coordinator.dismissMessage() }
                    .buttonStyle(.kinsmen(.outline, .sm))
            }
        } else if let problems = coordinator.report?.problems, !problems.isEmpty {
            ProblemsCallout(problems: problems)
        }
    }
}

/// Aandachtspunten van de laatste ronde, in te klappen.
struct ProblemsCallout: View {
    let problems: [SyncProblem]
    @State private var open = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                withAnimation(.easeOut(duration: 0.15)) { open.toggle() }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle").font(.system(size: 13, weight: .medium))
                    Text(L10n.t("\(problems.count) aandachtspunt(en)", "\(problems.count) issue(s)")).font(KText.small.font)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 11, weight: .semibold))
                        .rotationEffect(.degrees(open ? 90 : 0))
                }
                .foregroundStyle(KColor.warningInk)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if open {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(Array(problems.enumerated()), id: \.offset) { _, problem in
                        Text(L10n.describe(problem))
                            .kText(.caption, KColor.warningInk)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(KColor.warningSoft))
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
                || ($0.client?.localizedCaseInsensitiveContains(search) ?? false)
        })
    }

    var body: some View {
        let groups = self.groups
        VStack(alignment: .leading, spacing: 10) {
            KSearchField(placeholder: L10n.t("Zoeken", "Search"), text: $search)

            Text(countsText)
                .kText(.caption, KColor.inkMuted)
                .padding(.horizontal, 4)

            if coordinator.isFollower, !coordinator.localOnlyFonts.isEmpty, search.isEmpty {
                let count = coordinator.localOnlyFonts.count
                let primary = coordinator.mode?.primaryName ?? L10n.t("de hoofd-Mac", "the main Mac")
                KCallout(tone: .warning, systemImage: "laptopcomputer",
                         text: L10n.t("\(L10n.fonts(count)) alleen op deze Mac, niet op \(primary).",
                                      "\(L10n.fonts(count)) only on this Mac, not on \(primary).")) {
                    Button(L10n.t("Opschonen…", "Clean up…")) { coordinator.removeLocalOnlyFonts() }
                        .buttonStyle(.kinsmen(.outline, .sm))
                }
            }

            if groups.isEmpty, coordinator.report == nil, coordinator.preview == nil {
                // De eerste ronde na het opstarten loopt nog.
                VStack(spacing: 10) {
                    ProgressView().controlSize(.small)
                    Text(L10n.t("Typesetter vergelijkt je fonts met je andere Macs…", "Typesetter is comparing your fonts with your other Macs…"))
                        .kText(.small, KColor.inkMuted)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if groups.isEmpty {
                KEmptyState(systemImage: "textformat",
                            title: search.isEmpty ? L10n.t("Nog geen fonts", "No fonts yet") : L10n.t("Niets gevonden", "Nothing found"),
                            text: search.isEmpty ? L10n.t("Installeer fonts met Font Book; Typesetter neemt ze vanzelf mee.",
                                                          "Install fonts with Font Book; Typesetter picks them up automatically.") : "")
            } else {
                KCard(padding: 4) {
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 0) {
                            ForEach(groups) { group in
                                if group.fonts.count == 1, let only = group.fonts.first {
                                    FontRow(font: only)
                                } else {
                                    FamilyRow(group: group, isExpanded: isExpanded(group.name))
                                    if isExpanded(group.name).wrappedValue {
                                        ForEach(group.fonts) { font in
                                            FontRow(font: font, inFamily: true)
                                        }
                                    }
                                }
                            }
                        }
                    }
                    .scrollIndicators(.automatic)
                }
                .frame(maxHeight: .infinity)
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
    @Binding var isExpanded: Bool

    var body: some View {
        HStack(spacing: 6) {
            KDisclosureButton(isExpanded: $isExpanded)
            VStack(alignment: .leading, spacing: 1) {
                FontTitle(text: group.name, font: FontPreview.representative(of: group.fonts), fallback: .bodyMedium)
                Text(details)
                    .kText(.caption, KColor.inkMuted)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            RowActions(keys: group.fonts.map(\.key), name: group.name,
                       inTeams: group.fonts.dropFirst().reduce(Set(group.fonts.first?.teamIDs ?? [])) { $0.intersection($1.teamIDs) })
            // Aan zolang er nog een stijl gesynct wordt; omzetten geldt voor de hele familie.
            KSwitch(isOn: Binding(get: { group.syncedCount > 0 },
                                  set: { coordinator.setExcluded(group.fonts.map(\.key), !$0) }))
                .help(L10n.t("Hele familie syncen of niet", "Sync the whole family or not"))
        }
        .kRow()
        .opacity(group.syncedCount == 0 ? 0.6 : 1)
        .onTapGesture { withAnimation(.easeOut(duration: 0.15)) { isExpanded.toggle() } }
        .contextMenu {
            ExportMenuItems(keys: group.fonts.map(\.key), name: group.name)
            KMenuDivider()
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
        HStack(spacing: 6) {
            VStack(alignment: .leading, spacing: 1) {
                FontTitle(text: font.displayName, font: font, fallback: inFamily ? .body : .bodyMedium)
                Text(details)
                    .kText(.caption, KColor.inkMuted)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            RowActions(keys: [font.key], name: font.displayName, inTeams: Set(font.teamIDs))
            KSwitch(isOn: Binding(get: { !font.excluded }, set: { coordinator.setExcluded(font.key, !$0) }))
                .help(font.excluded ? L10n.t("Niet syncen: blijft alleen op deze Mac", "Don't sync: stays on this Mac only")
                                    : L10n.t("Wordt gesynct", "Syncing"))
        }
        .padding(.leading, inFamily ? 40 : 26)
        .kRow()
        .opacity(font.excluded ? 0.6 : 1)
        .contextMenu {
            ExportMenuItems(keys: [font.key], name: font.displayName)
            KMenuDivider()
            TeamMenuItems(keys: [font.key], inTeams: Set(font.teamIDs), displayName: font.displayName)
        }
    }

    private var details: String {
        var parts: [String] = inFamily ? [] : [font.family]
        if !font.versionString.isEmpty { parts.append(font.versionString) }
        if font.excluded { parts.append(L10n.t("niet syncen", "not synced")) }
        if font.disabled { parts.append(L10n.t("uitgezet", "turned off")) }
        if font.localOnly { parts.append(L10n.t("alleen lokaal", "this Mac only")) }
        parts += font.teamIDs.map { coordinator.teamName($0) }
        if let client = font.client { parts.append(client) }
        return parts.joined(separator: " · ")
    }
}

/// Menu-items: exporteren naar een map of als zip (in het knopje en bij rechtsklikken).
struct ExportMenuItems: View {
    @EnvironmentObject private var coordinator: SyncCoordinator
    let keys: [String]
    let name: String

    var body: some View {
        KMenuButton(L10n.t("Exporteer…", "Export…")) { coordinator.export(keys, name: name, asZip: false) }
        KMenuButton(L10n.t("Exporteer als zip…", "Export as zip…")) { coordinator.export(keys, name: name, asZip: true) }
    }
}

/// Knopjes in een font- of familieregel: exporteren, en delen met of weghalen uit een team.
struct RowActions: View {
    @EnvironmentObject private var coordinator: SyncCoordinator
    let keys: [String]
    let name: String
    let inTeams: Set<String>

    var body: some View {
        HStack(spacing: 0) {
            KIconMenu(systemImage: "square.and.arrow.up", help: L10n.t("Exporteren", "Export")) {
                ExportMenuItems(keys: keys, name: name)
            }
            if coordinator.teams.contains(where: { $0.available && $0.canWrite }) {
                KIconMenu(systemImage: inTeams.isEmpty ? "person.2" : "person.2.fill", help: L10n.t("Team", "Team")) {
                    TeamMenuItems(keys: keys, inTeams: inTeams, displayName: name)
                }
            }
        }
    }
}

/// Instellingen: je collecties exporteren.
struct CollectionsCard: View {
    @EnvironmentObject private var coordinator: SyncCoordinator

    var body: some View {
        let collections = coordinator.exportableCollections
        KCard(padding: 4) {
            if collections.isEmpty {
                Text(L10n.t("Nog geen collecties.", "No collections yet."))
                    .kText(.small, KColor.inkMuted)
                    .padding(.horizontal, 8)
                    .frame(minHeight: 40)
            }
            ForEach(Array(collections.enumerated()), id: \.element.name) { index, collection in
                if index > 0 { Rectangle().fill(KColor.line).frame(height: 1).padding(.horizontal, 8) }
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(collection.name).kText(.body).lineLimit(1)
                        Text(collection.keys.isEmpty
                             ? L10n.t("alleen systeemfonts", "system fonts only")
                             : L10n.t("\(L10n.fonts(collection.keys.count)) op deze Mac", "\(L10n.fonts(collection.keys.count)) on this Mac"))
                            .kText(.caption, KColor.inkMuted)
                    }
                    Spacer(minLength: 8)
                    KIconMenu(systemImage: "square.and.arrow.up", help: L10n.t("Collectie exporteren", "Export collection")) {
                        KMenuButton(L10n.t("Exporteer…", "Export…")) { coordinator.exportCollection(collection.name, asZip: false) }
                        KMenuButton(L10n.t("Exporteer als zip…", "Export as zip…")) { coordinator.exportCollection(collection.name, asZip: true) }
                    }
                    .disabled(collection.keys.isEmpty)
                }
                .padding(.leading, 8)
                .padding(.trailing, 4)
                .frame(minHeight: 44)
            }
        }
    }
}

/// Menu-items: delen met of weghalen uit een team (in het knopje en bij rechtsklikken).
struct TeamMenuItems: View {
    @EnvironmentObject private var coordinator: SyncCoordinator
    let keys: [String]
    /// Teams waar (alle) fonts al in zitten.
    let inTeams: Set<String>
    let displayName: String

    var body: some View {
        let teams = coordinator.teams.filter { $0.available && $0.canWrite }
        if teams.isEmpty {
            KMenuNote(L10n.t("Geen team om mee te delen", "No team to share with"))
        }
        ForEach(Array(teams.enumerated()), id: \.element.id) { index, team in
            if index > 0 { KMenuDivider() }
            if inTeams.contains(team.teamID) {
                KMenuButton(L10n.t("Haal uit \(team.name)…", "Remove from \(team.name)…"), role: .destructive) {
                    coordinator.remove(keys, from: team, displayName: displayName)
                }
            } else {
                KMenuSection(L10n.t("Deel met \(team.name)", "Share with \(team.name)")) {
                    KMenuButton(L10n.t("Zonder klant", "No client")) { coordinator.share(keys, with: team) }
                    ForEach(coordinator.clientNames(in: team), id: \.self) { client in
                        KMenuButton(L10n.t("Bij \(client)", "Under \(client)")) { coordinator.share(keys, with: team, client: client) }
                    }
                    KMenuButton(L10n.t("Nieuwe klant…", "New client…")) { coordinator.shareWithNewClient(keys, with: team) }
                }
            }
        }
    }
}

// MARK: - Prullenbak

struct TrashTab: View {
    @EnvironmentObject private var coordinator: SyncCoordinator

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if coordinator.trash.isEmpty {
                KEmptyState(systemImage: "trash",
                            title: L10n.t("Prullenbak is leeg", "Trash is empty"),
                            text: L10n.t("Verwijderde en vervangen fonts blijven hier 30 dagen staan.",
                                         "Removed and replaced fonts stay here for 30 days."))
            } else {
                KCard(padding: 4) {
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 0) {
                            ForEach(coordinator.trash) { entry in
                                TrashRow(entry: entry)
                            }
                        }
                    }
                }
                .frame(maxHeight: .infinity)
                Text(L10n.t("Items blijven 30 dagen bewaard.", "Items are kept for 30 days."))
                    .kText(.caption, KColor.inkMuted)
                    .padding(.horizontal, 4)
            }
        }
    }
}

struct TrashRow: View {
    @EnvironmentObject private var coordinator: SyncCoordinator
    let entry: TrashEntry

    var body: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text(entry.displayName).kText(.bodyMedium).lineLimit(1)
                Text(details)
                    .kText(.caption, KColor.inkMuted)
                    .lineLimit(2)
            }
            Spacer(minLength: 8)
            switch entry.reason {
            case .deleted:
                Button(L10n.t("Zet terug", "Restore")) { coordinator.restore(entry) }
                    .buttonStyle(.kinsmen(.outline, .sm))
                    .disabled(!canRestore)
            case .replaced:
                // Een oudere versie terugzetten heeft geen zin: de nieuwste versie wint altijd.
                // Wel kun je het bestand zelf pakken.
                Button(L10n.t("Toon", "Show")) { coordinator.revealInFinder(entry) }
                    .buttonStyle(.kinsmen(.outline, .sm))
                    .help(L10n.t("Toon het oude bestand in de Finder", "Show the old file in Finder"))
            }
        }
        .kRow()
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
            Text(title).kText(.bodyMedium)
            Text(explanation)
                .kText(.small, KColor.inkMuted)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                if !coordinator.isPrimary {
                    Button(L10n.t("Maak hoofd-Mac…", "Make main Mac…")) { coordinator.makePrimary() }
                        .buttonStyle(.kinsmen(.outline, .sm))
                }
                if coordinator.mode?.kind == .primary {
                    Button(L10n.t("Samenvoegen…", "Merge again…")) { coordinator.useMergeMode() }
                        .buttonStyle(.kinsmen(.outline, .sm))
                }
            }
            .padding(.top, 4)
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
    @State private var showTrash = false
    @AppStorage("showFontPreviews") private var showPreviews = true

    var body: some View {
        if showTrash {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Button {
                        showTrash = false
                    } label: {
                        Label(L10n.t("Instellingen", "Settings"), systemImage: "chevron.left")
                    }
                    .buttonStyle(.kinsmen(.ghost, .sm))
                    Spacer()
                }
                Text(L10n.t("Prullenbak", "Trash")).kText(.heading).padding(.horizontal, 4)
                TrashTab()
            }
        } else {
            settings
        }
    }

    private var settings: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                KSubheading(L10n.t("Sync", "Sync"))
                KCard(padding: 4) {
                    settingRow(L10n.t("Sync pauzeren", "Pause syncing"), isOn: $coordinator.paused)
                    divider
                    settingRow(L10n.t("Starten bij inloggen", "Launch at login"),
                               isOn: Binding(get: { coordinator.launchAtLogin }, set: { coordinator.setLaunchAtLogin($0) }))
                        .disabled(!LoginItem.isAvailable)
                    divider
                    settingRow(L10n.t("Melding bij nieuwe of verwijderde fonts", "Notify about new or removed fonts"),
                               isOn: $coordinator.notificationsEnabled)
                    divider
                    settingRow(L10n.t("Font Book-collecties syncen", "Sync Font Book collections"),
                               detail: collectionsDetail, isOn: $coordinator.syncCollections)
                    divider
                    settingRow(L10n.t("Namen tonen in het font zelf", "Show names in the font itself"),
                               isOn: $showPreviews)
                }

                KSubheading(L10n.t("Collecties", "Collections")).padding(.top, 8)
                CollectionsCard()

                KSubheading(L10n.t("Sync-modus", "Sync mode")).padding(.top, 8)
                KCard { SyncModeView() }

                KSubheading(L10n.t("Updates", "Updates")).padding(.top, 8)
                UpdatesCard()

                KSubheading(L10n.t("Deze Mac", "This Mac")).padding(.top, 8)
                KCard(padding: 4) {
                    infoRow(L10n.t("Naam", "Name"), coordinator.deviceName)
                    if let names = coordinator.report?.deviceNames, !names.isEmpty {
                        divider
                        infoRow(L10n.t("Macs", "Macs"), names.joined(separator: ", "))
                    }
                    divider
                    buttonRow(L10n.t("Bibliotheek", "Library")) { coordinator.revealLibrary() }
                    divider
                    buttonRow(L10n.t("Logboek", "Log")) { coordinator.revealLog() }
                }

                KSubheading(L10n.t("Prullenbak", "Trash")).padding(.top, 8)
                KCard(padding: 4) {
                    HStack(spacing: 8) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(L10n.t("Verwijderde en vervangen fonts", "Removed and replaced fonts")).kText(.body)
                            Text(coordinator.trash.isEmpty ? L10n.t("leeg", "empty")
                                 : L10n.t("\(L10n.fonts(coordinator.trash.count)), 30 dagen terug te zetten",
                                          "\(L10n.fonts(coordinator.trash.count)), restorable for 30 days"))
                                .kText(.caption, KColor.inkMuted)
                        }
                        Spacer(minLength: 8)
                        Button(L10n.t("Open", "Open")) { showTrash = true }
                            .buttonStyle(.kinsmen(.outline, .sm))
                    }
                    .padding(.horizontal, 8)
                    .frame(minHeight: 44)
                }

                if !LoginItem.isAvailable {
                    Text(L10n.t("Starten bij inloggen en meldingen werken alleen als Typesetter als app is gebouwd (scripts/build-app.sh).",
                                "Launch at login and notifications only work when Typesetter is built as an app (scripts/build-app.sh)."))
                        .kText(.caption, KColor.inkMuted)
                        .padding(.horizontal, 4)
                }

                HStack {
                    Text(appVersion).kText(.caption, KColor.inkMuted)
                    Spacer()
                    Button(L10n.t("Stop Typesetter", "Quit Typesetter")) { NSApplication.shared.terminate(nil) }
                        .buttonStyle(.kinsmen(.outline, .sm))
                }
                .padding(.horizontal, 4)
                .padding(.top, 8)
            }
        }
        .scrollIndicators(.automatic)
        .frame(maxHeight: .infinity)
    }

    private var divider: some View {
        Rectangle().fill(KColor.line).frame(height: 1).padding(.horizontal, 8)
    }

    private var collectionsDetail: String? {
        guard coordinator.syncCollections, let count = coordinator.report?.collectionCount else { return nil }
        return count == 1 ? L10n.t("1 collectie", "1 collection") : L10n.t("\(count) collecties", "\(count) collections")
    }

    private func settingRow(_ title: String, detail: String? = nil, isOn: Binding<Bool>) -> some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text(title).kText(.body)
                if let detail { Text(detail).kText(.caption, KColor.inkMuted) }
            }
            Spacer(minLength: 8)
            KSwitch(isOn: isOn)
        }
        .padding(.horizontal, 8)
        .frame(minHeight: 40)
    }

    private func infoRow(_ title: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(title).kText(.body)
            Spacer(minLength: 8)
            Text(value)
                .kText(.small, KColor.inkMuted)
                .multilineTextAlignment(.trailing)
                .lineLimit(2)
                .truncationMode(.middle)
        }
        .padding(.horizontal, 8)
        .frame(minHeight: 40)
    }

    private func buttonRow(_ title: String, action: @escaping () -> Void) -> some View {
        HStack(spacing: 8) {
            Text(title).kText(.body)
            Spacer(minLength: 8)
            Button(L10n.t("Toon in Finder", "Show in Finder"), action: action)
                .buttonStyle(.kinsmen(.outline, .sm))
        }
        .padding(.horizontal, 8)
        .frame(minHeight: 44)
    }

    private var appVersion: String {
        let v = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
        return "Typesetter \(v)"
    }
}
#endif
