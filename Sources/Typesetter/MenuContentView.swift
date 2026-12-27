#if os(macOS)
import AppKit
import SwiftUI
import TypesetterCore

/// Het kleine venster in de menubalk: voor snelle dingen. Al het andere staat in het grote venster.
struct MenuContentView: View {
    @EnvironmentObject private var coordinator: SyncCoordinator
    @EnvironmentObject private var updater: Updater
    /// Het venster van dit menu, om het te sluiten als het grote venster opengaat.
    @State private var menuWindow = WindowHolder()
    @ObservedObject private var catalog = LibraryWindow.shared.catalog
    @State private var search = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            SyncBanners()
            KSearchField(placeholder: L10n.t("Zoek een font", "Find a font"), text: $search)
            if search.isEmpty {
                overview
                actions
            } else {
                results
            }
            footer
        }
        .padding(16)
        .frame(width: 360)
        .background(KColor.page)
        .tint(KColor.ink)
        .onAppear {
            if catalog.fonts.isEmpty && !catalog.loading { catalog.reload() }
        }
        .background(WindowReader(holder: menuWindow))
    }

    // MARK: Kop

    private var header: some View {
        HStack(alignment: .center, spacing: 12) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .interpolation(.high)
                .frame(width: 36, height: 36)
            VStack(alignment: .leading, spacing: 1) {
                Text("Typesetter").kText(.heading)
                TimelineView(.periodic(from: .now, by: 30)) { _ in
                    Text(coordinator.statusText)
                        .kText(.small, coordinator.statusIsBad ? KColor.dangerInk : KColor.inkMuted)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            if coordinator.phase == .syncing {
                ProgressView().controlSize(.small).frame(width: 32, height: 32)
            } else {
                Button { coordinator.syncNow(manual: true) } label: {
                    Image(systemName: "arrow.triangle.2.circlepath")
                }
                .buttonStyle(.kinsmen(.outline, .sm, iconOnly: true))
                .disabled(coordinator.phase == .noICloud)
                .help(L10n.t("Sync nu", "Sync now"))
            }
        }
    }

    // MARK: Overzicht

    private var overview: some View {
        HStack(spacing: 8) {
            tile(L10n.t("Mijn fonts", "My fonts"), coordinator.localFonts.count) { $0.scope = .source(.mine) }
            tile(L10n.t("Uitgezet", "Turned off"), coordinator.localFonts.filter(\.disabled).count) { $0.scope = .disabled }
            tile(L10n.t("Problemen", "Problems"), catalog.issues.count, warning: !catalog.issues.isEmpty) { $0.scope = .problems }
        }
    }

    private func tile(_ title: String, _ count: Int, warning: Bool = false, _ scope: @escaping (inout CatalogFilter) -> Void) -> some View {
        Button {
            var filter = CatalogFilter()
            scope(&filter)
            open(.filter(filter))
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(count.formatted()).font(KFont.display(20, weight: 600)).monospacedDigit()
                    .foregroundStyle(warning ? KColor.warningInk : KColor.ink)
                Text(title).kText(.caption, KColor.inkMuted).lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(warning ? KColor.warningSoft : KColor.card))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(warning ? .clear : KColor.line, lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(L10n.t("Open in Typesetter", "Open in Typesetter"))
    }

    // MARK: Snelle acties

    private var actions: some View {
        let writable = coordinator.teams.filter { $0.available && $0.canWrite }
        let collections = coordinator.exportableCollections.filter { !$0.keys.isEmpty }
        let clients = coordinator.quickExportClients
        return KCard(padding: 4) {
            KActionRow(systemImage: "plus", title: L10n.t("Fonts toevoegen…", "Add fonts…"),
                       detail: L10n.t("Installeren op deze Mac en syncen", "Install on this Mac and sync"),
                       perform: { coordinator.installFonts() })
            .disabled(coordinator.phase == .noICloud)
            if !writable.isEmpty {
                KActionRow(systemImage: "person.2", title: L10n.t("Delen met je team…", "Share with your team…"),
                           detail: L10n.t("Kies fonts voor een team of klant", "Choose fonts for a team or client"), action: nil) {
                    ForEach(Array(writable.enumerated()), id: \.element.id) { index, team in
                        if index > 0 { KMenuDivider() }
                        KMenuSection(team.name) {
                            KMenuButton(L10n.t("Zonder klant", "No client")) { coordinator.addFonts(to: team, client: nil) }
                            ForEach(coordinator.clientNames(in: team), id: \.self) { client in
                                KMenuButton(L10n.t("Bij \(client)", "Under \(client)")) { coordinator.addFonts(to: team, client: client) }
                            }
                        }
                    }
                }
            }
            KActionRow(systemImage: "square.and.arrow.up", title: L10n.t("Snel exporteren", "Quick export"),
                       detail: L10n.t("Een klant of collectie als zip", "A client or collection as a zip"), action: nil,
                       startOpen: ProcessInfo.processInfo.environment["TYPESETTER_DEMO_EXPORT_MENU"] == "1") {
                if clients.isEmpty && collections.isEmpty {
                    KMenuNote(L10n.t("Nog geen klanten of collecties met eigen fonts.", "No clients or collections with your own fonts yet."))
                }
                if !clients.isEmpty {
                    KMenuSection(L10n.t("Klanten", "Clients")) {
                        ForEach(clients, id: \.name) { client in
                            KMenuButton(client.name) { coordinator.export(client.keys, name: client.name, asZip: true) }
                        }
                    }
                }
                if !clients.isEmpty && !collections.isEmpty { KMenuDivider() }
                if !collections.isEmpty {
                    KMenuSection(L10n.t("Collecties", "Collections")) {
                        ForEach(collections, id: \.name) { collection in
                            KMenuButton(collection.name) { coordinator.exportCollection(collection.name, asZip: true) }
                        }
                    }
                }
            }
        }
    }

    // MARK: Zoeken

    private var results: some View {
        let families = CatalogFamily.group(catalog.fonts.filter {
            $0.family.localizedCaseInsensitiveContains(search) || $0.displayName.localizedCaseInsensitiveContains(search)
                || ($0.client?.localizedCaseInsensitiveContains(search) ?? false)
        })
        return Group {
            if catalog.fonts.isEmpty {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text(L10n.t("Fonts inlezen…", "Reading fonts…")).kText(.small, KColor.inkMuted)
                }
                .frame(maxWidth: .infinity, minHeight: 60)
            } else if families.isEmpty {
                Text(L10n.t("Niets gevonden", "Nothing found")).kText(.small, KColor.inkMuted)
                    .frame(maxWidth: .infinity, minHeight: 60)
            } else {
                KCard(padding: 4) {
                    ForEach(families.prefix(6)) { family in
                        MenuSearchResult(family: family) { open(.family(family.name)) }
                    }
                    if families.count > 6 {
                        Button(L10n.t("Alle \(families.count) resultaten", "All \(families.count) results")) {
                            var filter = CatalogFilter()
                            filter.search = search
                            open(.filter(filter))
                        }
                        .buttonStyle(.kinsmen(.ghost, .sm))
                        .padding(4)
                    }
                }
            }
        }
    }

    // MARK: Voet

    private var footer: some View {
        HStack(spacing: 8) {
            Button {
                open(nil)
            } label: {
                Label(L10n.t("Open Typesetter", "Open Typesetter"), systemImage: "macwindow")
            }
            .buttonStyle(.kinsmen(.primary, .sm))
            Spacer()
            Button(L10n.t("Stop", "Quit")) { NSApplication.shared.terminate(nil) }
                .buttonStyle(.kinsmen(.ghost, .sm))
                .help(L10n.t("Stop Typesetter (de sync stopt dan ook)", "Quit Typesetter (syncing stops too)"))
        }
        .padding(.top, 2)
    }

    private func open(_ request: LibraryRequest?) {
        // Eerst dit menu dicht, dan het venster open.
        menuWindow.window?.close()
        for window in NSApp.windows where window.className.contains("MenuBarExtra") && window.isVisible { window.close() }
        LibraryWindow.shared.show(coordinator: coordinator, updater: updater)
        if let request { catalog.request = request }
    }
}

/// Bewaart het venster waarin een view staat.
@MainActor
final class WindowHolder {
    weak var window: NSWindow?
}

/// Geeft het venster van de view door aan een `WindowHolder`.
struct WindowReader: NSViewRepresentable {
    let holder: WindowHolder

    func makeNSView(context: Context) -> NSView {
        let view = ReaderView()
        view.holder = holder
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {}

    final class ReaderView: NSView {
        weak var holder: WindowHolder?
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let window { holder?.window = window }
        }
    }
}

/// Zoekresultaat in de menubalk: de naam in het font zelf.
struct MenuSearchResult: View {
    let family: CatalogFamily
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                SpecimenText(text: family.name, font: family.representative, size: 17)
                Spacer(minLength: 8)
                Text(family.fonts.count == 1 ? SourcePill.title(family.representative.source)
                     : L10n.t("\(family.fonts.count) stijlen", "\(family.fonts.count) styles"))
                    .kText(.caption, KColor.inkMuted)
            }
            .padding(.horizontal, 10)
            .frame(minHeight: 40)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(hovering ? KColor.hover : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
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
    /// Gekozen team (tweede stap): met welke klant, of eruit halen.
    @State private var chosen: String?

    var body: some View {
        let teams = coordinator.teams.filter { $0.available && $0.canWrite }
        if teams.isEmpty {
            KMenuNote(L10n.t("Geen team om mee te delen", "No team to share with"))
        } else if let id = chosen, let team = teams.first(where: { $0.teamID == id }) {
            KMenuStepButton(L10n.t("Delen met team", "Share with team"), back: true) { chosen = nil }
            if inTeams.contains(team.teamID) {
                KMenuSection(team.name) {
                    KMenuButton(L10n.t("Haal uit \(team.name)…", "Remove from \(team.name)…"), role: .destructive) {
                        coordinator.remove(keys, from: team, displayName: displayName)
                    }
                }
            } else {
                KMenuSection(L10n.t("\(team.name): bij welke klant?", "\(team.name): which client?")) {
                    KMenuButton(L10n.t("Zonder klant", "No client")) { coordinator.share(keys, with: team) }
                    ForEach(coordinator.clientNames(in: team), id: \.self) { client in
                        KMenuButton(client) { coordinator.share(keys, with: team, client: client) }
                    }
                    KMenuButton(L10n.t("Nieuwe klant…", "New client…")) { coordinator.shareWithNewClient(keys, with: team) }
                }
            }
        } else {
            KMenuSection(L10n.t("Delen met team", "Share with team")) {
                ForEach(teams) { team in
                    KMenuStepButton(team.name, detail: inTeams.contains(team.teamID) ? L10n.t("gedeeld", "shared") : nil) {
                        chosen = team.teamID
                    }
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
            return L10n.t("Wat je hier weggooit komt terug. Wat je hier extra installeert blijft staan als 'alleen lokaal'; dat ruim je op met de melding bovenin het venster.",
                          "Anything you delete here comes back. Anything extra you install here stays as 'this Mac only'; clean it up from the notice at the top of the window.")
        }
        return L10n.t("Alle Macs delen alles: wat je op de ene Mac installeert of weggooit, gebeurt ook op de andere.",
                      "All Macs share everything: what you install or delete on one Mac also happens on the others.")
    }
}

/// De instellingen (in het grote venster, onder Instellingen).
struct SettingsTab: View {
    @EnvironmentObject private var coordinator: SyncCoordinator
    @AppStorage("showFontPreviews") private var showPreviews = true
    @AppStorage(AppAppearance.key) private var appearance = AppAppearance.system.rawValue
    /// Breed venster: twee kolommen naast elkaar.
    var twoColumns = false

    var body: some View {
        if twoColumns {
            HStack(alignment: .top, spacing: 24) {
                VStack(alignment: .leading, spacing: 8) { appearanceSection; syncSection; syncModeSection }
                    .frame(maxWidth: .infinity)
                VStack(alignment: .leading, spacing: 8) { collectionsSection; updatesSection; macSection; footer }
                    .frame(maxWidth: .infinity)
            }
        } else {
            VStack(alignment: .leading, spacing: 8) {
                appearanceSection; syncSection; collectionsSection; syncModeSection; updatesSection; macSection; footer
            }
        }
    }

    @ViewBuilder
    private var appearanceSection: some View {
        KSubheading(L10n.t("Weergave", "Appearance"))
        KCard(padding: 4) {
            VStack(alignment: .leading, spacing: 10) {
                Text(L10n.t("Licht of donker", "Light or dark")).kText(.body)
                KSegmented(selection: Binding(get: { appearance }, set: { value in
                    appearance = value
                    AppAppearance.apply(AppAppearance(rawValue: value))
                }), options: [
                    (AppAppearance.system.rawValue, L10n.t("Zoals macOS", "Same as macOS")),
                    (AppAppearance.light.rawValue, L10n.t("Licht", "Light")),
                    (AppAppearance.dark.rawValue, L10n.t("Donker", "Dark")),
                ], height: 36, icons: ["circle.lefthalf.filled", "sun.max", "moon"])
            }
            .padding(8)
        }
    }

    @ViewBuilder
    private var syncSection: some View {
        KSubheading(L10n.t("Sync", "Sync")).padding(.top, 12)
        KCard(padding: 4) {
            settingRow(L10n.t("Sync pauzeren", "Pause syncing"), isOn: $coordinator.paused)
            divider
            settingRow(L10n.t("Starten bij inloggen", "Launch at login"),
                       detail: L10n.t("Typesetter start dan in de menubalk; het venster blijft dicht.",
                                      "Typesetter then starts in the menu bar; the window stays closed."),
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
        if !LoginItem.isAvailable {
            Text(L10n.t("Starten bij inloggen en meldingen werken alleen als Typesetter als app is gebouwd (scripts/build-app.sh).",
                        "Launch at login and notifications only work when Typesetter is built as an app (scripts/build-app.sh)."))
                .kText(.caption, KColor.inkMuted)
                .padding(.horizontal, 4)
        }
    }

    @ViewBuilder
    private var collectionsSection: some View {
        KSubheading(L10n.t("Collecties", "Collections")).padding(.top, twoColumns ? 0 : 12)
        CollectionsCard()
    }

    @ViewBuilder
    private var syncModeSection: some View {
        KSubheading(L10n.t("Sync-modus", "Sync mode")).padding(.top, 12)
        KCard { SyncModeView() }
    }

    @ViewBuilder
    private var updatesSection: some View {
        KSubheading(L10n.t("Updates", "Updates")).padding(.top, 12)
        UpdatesCard()
    }

    @ViewBuilder
    private var macSection: some View {
        KSubheading(L10n.t("Deze Mac", "This Mac")).padding(.top, 12)
        KCard(padding: 4) {
            infoRow(L10n.t("Naam", "Name"), coordinator.deviceName)
            if let names = coordinator.report?.deviceNames, !names.isEmpty {
                divider
                infoRow(L10n.t("Macs", "Macs"), names.joined(separator: ", "))
            }
            divider
            buttonRow(L10n.t("Je Fonts-map", "Your Fonts folder")) {
                NSWorkspace.shared.open(URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Fonts"))
            }
            divider
            buttonRow(L10n.t("Bibliotheek", "Library")) { coordinator.revealLibrary() }
            divider
            buttonRow(L10n.t("Logboek", "Log")) { coordinator.revealLog() }
        }
    }

    private var footer: some View {
        HStack {
            Text(appVersion).kText(.caption, KColor.inkMuted)
            Spacer()
            Button(L10n.t("Stop Typesetter", "Quit Typesetter")) { NSApplication.shared.terminate(nil) }
                .buttonStyle(.kinsmen(.outline, .sm))
        }
        .padding(.horizontal, 4)
        .padding(.top, 12)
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
