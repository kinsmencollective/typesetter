#if os(macOS)
import AppKit
import SwiftUI
import TypesetterCore

// Het hoofdscherm in Typesetters eigen look (richting B, "rustig licht"): geen zijbalk maar bovenin het logo en de
// hoofdonderdelen als pillen; daaronder de onderdelen van dat deel (ook pillen), zoeken en de sync.
// Het logo is het app-icoon (Aa in Space Grotesk met de lime stip) met "Typesetter" in Space Grotesk.

/// Licht, donker of zoals macOS. Geldt voor de hele app.
enum AppAppearance: String {
    case system, light, dark
    static let key = "appearance"

    static var current: AppAppearance {
        AppAppearance(rawValue: UserDefaults.standard.string(forKey: key) ?? "") ?? .system
    }

    @MainActor
    static func apply(_ value: AppAppearance? = nil, remember: Bool = true) {
        let value = value ?? current
        if remember { UserDefaults.standard.set(value.rawValue, forKey: key) }
        switch value {
        case .system: NSApp.appearance = nil
        case .light: NSApp.appearance = NSAppearance(named: .aqua)
        case .dark: NSApp.appearance = NSAppearance(named: .darkAqua)
        }
    }
}

/// De hoofdonderdelen bovenin.
enum NavArea: Hashable {
    case library, teams, clients, collections, google, upkeep, settings

    static func of(page: AppPage, scope: CatalogFilter.Scope) -> NavArea {
        switch page {
        case .team, .addTeam: return .teams
        case .settings: return .settings
        case .trash: return .upkeep
        case .googleFonts: return .google
        case .library:
            switch scope {
            case .client: return .clients
            case .collection: return .collections
            case .problems, .disabled: return .upkeep
            default: return .library
            }
        }
    }
}

/// Bovenbalk, onderdelenbalk en de pagina.
struct AppFrameView<Content: View>: View {
    @Binding var filter: CatalogFilter
    @Binding var page: AppPage
    @ViewBuilder let content: Content

    // Elke rij krijgt precies de breedte van het venster. Zo kan niets het scherm breder maken dan het venster
    // (dan schoof alles naar links en rechts buiten beeld); wat niet past, valt rechts weg binnen die rij.
    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            VStack(spacing: 0) {
                // Links ruimte voor de knoppen van het venster (sluiten, verkleinen, vergroten).
                TopBar(filter: $filter, page: $page)
                    .padding(.leading, 86)
                    .padding(.trailing, 24)
                    .padding(.top, 12)
                    .frame(width: width, height: 70, alignment: .leading)
                SubBar(filter: $filter, page: $page, wide: width >= 1100)
                    .padding(.horizontal, 24)
                    .padding(.top, 4)
                    .padding(.bottom, 14)
                    .frame(width: width, alignment: .leading)
                content
                    .frame(width: width, alignment: .topLeading)
                    .frame(maxHeight: .infinity)
            }
            .frame(width: width, height: geometry.size.height, alignment: .topLeading)
            .clipped()
        }
        .background(KColor.page)
        .ignoresSafeArea()
    }
}

/// Het logo: het app-icoon en "Typesetter".
struct AppBrand: View {
    var showName = true

    var body: some View {
        HStack(spacing: 11) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .interpolation(.high)
                .frame(width: 42, height: 42)
            if showName {
                Text("Typesetter")
                    .font(KFont.display(20, weight: 700))
                    .tracking(-0.4)
                    .foregroundStyle(KColor.ink)
                    .lineLimit(1)
                    .fixedSize()
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Typesetter")
    }
}

/// Bovenin: logo, de hoofdonderdelen als pillen, en instellingen. Is er te weinig plek, dan eerst zonder de naam
/// naast het logo, daarna alleen pictogrammen.
struct TopBar: View {
    @EnvironmentObject private var coordinator: SyncCoordinator
    @EnvironmentObject private var catalog: FontCatalog
    @Binding var filter: CatalogFilter
    @Binding var page: AppPage

    private var area: NavArea { NavArea.of(page: page, scope: filter.scope) }

    var body: some View {
        HStack(spacing: 8) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 14) {
                    AppBrand()
                    Spacer(minLength: 16)
                    pills(labels: true)
                }
                HStack(spacing: 14) {
                    AppBrand(showName: false)
                    Spacer(minLength: 12)
                    pills(labels: true)
                }
                HStack(spacing: 14) {
                    AppBrand(showName: false)
                    Spacer(minLength: 12)
                    pills(labels: false)
                }
            }
            NavPill(icon: "gearshape", title: L10n.t("Instellingen", "Settings"), isOn: area == .settings, showLabel: false) {
                page = .settings
            }
        }
    }

    private var clients: [String] {
        Array(Set(catalog.fonts.compactMap(\.client))).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    private var collections: [(key: String, value: [String])] {
        (coordinator.report?.collections ?? [:]).sorted { $0.key.localizedStandardCompare($1.key) == .orderedAscending }
    }

    private func pills(labels: Bool) -> some View {
        HStack(spacing: 8) {
            NavPill(icon: "textformat", title: L10n.t("Bibliotheek", "Library"), isOn: area == .library, showLabel: labels) {
                if area != .library { filter.scope = .all }
                page = .library
            }
            NavPill(icon: "person.2", title: L10n.t("Teams", "Teams"), isOn: area == .teams, showLabel: labels) {
                page = coordinator.teams.first.map { .team($0.teamID) } ?? .addTeam
            }
            if let first = clients.first {
                NavPill(icon: "folder", title: L10n.t("Klanten", "Clients"), isOn: area == .clients, showLabel: labels) {
                    filter.scope = .client(first)
                    page = .library
                }
            }
            if let first = collections.first {
                NavPill(icon: "square.stack", title: L10n.t("Collecties", "Collections"), isOn: area == .collections, showLabel: labels) {
                    filter.scope = .collection(name: first.key, members: first.value)
                    page = .library
                }
            }
            NavPill(icon: "globe", title: "Google Fonts", isOn: area == .google, showLabel: labels) {
                page = .googleFonts
            }
            NavPill(icon: "wrench.adjustable", title: L10n.t("Onderhoud", "Upkeep"), isOn: area == .upkeep, showLabel: labels,
                    dot: catalog.issues.isEmpty ? nil : KColor.warning) {
                filter.scope = catalog.issues.isEmpty ? .disabled : .problems
                page = .library
            }
        }
        .fixedSize()
    }
}

/// Een pil bovenin. Gekozen: wit met een zachte schaduw; anders grijs.
struct NavPill: View {
    let icon: String
    let title: String
    let isOn: Bool
    var showLabel = true
    var dot: Color?
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: icon).font(.system(size: 14, weight: .medium))
                if showLabel {
                    Text(title).font(KFont.body(14, weight: isOn ? 600 : 500)).lineLimit(1)
                }
            }
            .foregroundStyle(KColor.ink)
            .padding(.horizontal, showLabel ? 18 : 0)
            .frame(width: showLabel ? nil : 44, height: 44)
            .background(Capsule().fill(isOn ? KColor.card : hovering ? KColor.surfaceHover : KColor.pill))
            .shadow(color: .black.opacity(isOn ? 0.07 : 0), radius: 8, y: 3)
            .overlay(alignment: .topTrailing) {
                if let dot { Circle().fill(dot).frame(width: 8, height: 8).offset(x: -6, y: 6) }
            }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(title)
        .accessibilityLabel(title)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// Een onderdeel binnen een hoofdonderdeel (Alle fonts, Mijn fonts…). Gekozen: inkt; anders wit.
struct SubPill: View {
    let title: String
    var icon: String?
    var count: Int?
    let isOn: Bool
    var warning = false
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                if let icon { Image(systemName: icon).font(.system(size: 12, weight: .semibold)) }
                Text(title).font(KFont.body(13, weight: isOn ? 600 : 500)).lineLimit(1)
                if let count {
                    Text(count.formatted())
                        .font(KFont.body(12, weight: 500))
                        .monospacedDigit()
                        .foregroundStyle(warning && count > 0 ? (isOn ? KColor.signal : KColor.warningInk)
                                         : isOn ? KColor.page.opacity(0.75) : KColor.inkMuted)
                }
            }
            .foregroundStyle(isOn ? KColor.page : KColor.ink)
            .padding(.horizontal, 16)
            .frame(height: 38)
            .background(Capsule().fill(isOn ? KColor.ink : hovering ? KColor.surfaceHover : KColor.card))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// Onder de bovenbalk: de onderdelen van het gekozen hoofdonderdeel, zoeken en de sync.
struct SubBar: View {
    @EnvironmentObject private var coordinator: SyncCoordinator
    @EnvironmentObject private var catalog: FontCatalog
    @Binding var filter: CatalogFilter
    @Binding var page: AppPage
    /// Breed venster: zoekveld breder en de sync-status met tekst.
    var wide = true

    private var area: NavArea { NavArea.of(page: page, scope: filter.scope) }

    var body: some View {
        HStack(spacing: 12) {
            // De onderdelen schuiven als ze niet passen; ze maken de rij nooit breder.
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) { items }
                    .padding(.vertical, 2)
            }
            .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
            KSearchField(placeholder: L10n.t("Zoek op naam, familie of klant", "Search name, family or client"), text: $filter.search)
                .frame(width: wide ? 260 : 200)
            SyncStatus(showText: wide)
                .fixedSize()
        }
        .frame(height: 42)
    }

    @ViewBuilder
    private var items: some View {
        switch area {
        case .library:
            scope(.all, L10n.t("Alle fonts", "All fonts"), catalog.fonts.count)
            scope(.source(.mine), L10n.t("Mijn fonts", "My fonts"), count { $0.source == .mine })
            if !coordinator.teams.isEmpty {
                scope(.team(nil), L10n.t("Teamfonts", "Team fonts"), count { !$0.teamIDs.isEmpty })
            }
            scope(.source(.system), L10n.t("Systeem", "System"), count { $0.source == .system })
            scope(.source(.adobe), "Adobe Fonts", count { $0.source == .adobe })
            scope(.source(.other), L10n.t("Overig", "Other"), count { $0.source == .other })
        case .teams:
            ForEach(coordinator.teams) { team in
                SubPill(title: team.name, icon: team.available ? nil : "folder.badge.questionmark", count: team.fonts.count,
                        isOn: page == .team(team.teamID)) { page = .team(team.teamID) }
            }
            SubPill(title: coordinator.teams.isEmpty ? L10n.t("Team toevoegen", "Add a team") : L10n.t("Nog een team", "Another team"),
                    icon: "plus", isOn: page == .addTeam) {
                if coordinator.teams.isEmpty { page = .addTeam } else { coordinator.chooseTeamFolder() }
            }
        case .clients:
            let clients = Array(Set(catalog.fonts.compactMap(\.client))).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
            ForEach(clients, id: \.self) { client in
                scope(.client(client), client, count { $0.client == client }, icon: "folder")
            }
        case .collections:
            let collections = (coordinator.report?.collections ?? [:]).sorted { $0.key.localizedStandardCompare($1.key) == .orderedAscending }
            ForEach(collections, id: \.key) { entry in
                let value = CatalogFilter.Scope.collection(name: entry.key, members: entry.value)
                scope(value, entry.key, count { CatalogFilter(scope: value).matches($0) }, icon: "square.stack")
            }
        case .upkeep:
            SubPill(title: L10n.t("Problemen", "Problems"), icon: "exclamationmark.triangle", count: catalog.issues.count,
                    isOn: page == .library && filter.scope == .problems, warning: true) {
                filter.scope = .problems
                page = .library
            }
            scope(.disabled, L10n.t("Uitgezet", "Turned off"), count { !$0.active }, icon: "moon")
            SubPill(title: L10n.t("Prullenbak", "Trash"), icon: "trash", count: coordinator.trash.count, isOn: page == .trash) {
                page = .trash
            }
        case .google:
            Text(L10n.t("Gratis fonts van Google, met één klik in je bibliotheek", "Free fonts from Google, one click into your library"))
                .kText(.small, KColor.inkMuted)
                .lineLimit(1)
        case .settings:
            Text(L10n.t("Hoe Typesetter werkt op deze Mac", "How Typesetter works on this Mac"))
                .kText(.small, KColor.inkMuted)
                .lineLimit(1)
        }
    }

    private func count(_ predicate: (CatalogFont) -> Bool) -> Int { catalog.fonts.filter(predicate).count }

    private func scope(_ value: CatalogFilter.Scope, _ title: String, _ count: Int, icon: String? = nil) -> some View {
        SubPill(title: title, icon: icon, count: count, isOn: page == .library && filter.scope == value) {
            filter.scope = value
            page = .library
        }
    }
}

/// Hoe de sync ervoor staat, met de knop om nu te syncen. De tekst valt als eerste weg als er geen plek is.
struct SyncStatus: View {
    @EnvironmentObject private var coordinator: SyncCoordinator
    @EnvironmentObject private var catalog: FontCatalog
    /// Zonder tekst staat de status in de tooltip van het bolletje.
    var showText = true

    var body: some View {
        HStack(spacing: 10) {
            TimelineView(.periodic(from: .now, by: 30)) { _ in
                HStack(spacing: 6) {
                    Circle()
                        .fill(coordinator.statusIsBad ? KColor.danger : coordinator.phase == .syncing ? KColor.inkMuted : KColor.successInk)
                        .frame(width: 7, height: 7)
                        .help(coordinator.statusText)
                    if showText {
                        Text(coordinator.statusText)
                            .kText(.small, coordinator.statusIsBad ? KColor.dangerInk : KColor.inkMuted)
                            .lineLimit(1)
                            .frame(maxWidth: 180, alignment: .leading)
                    }
                }
            }
            Button {
                coordinator.syncNow(manual: true)
                catalog.reload()
            } label: {
                if coordinator.phase == .syncing || catalog.loading {
                    ProgressView().controlSize(.small)
                } else {
                    Image(systemName: "arrow.triangle.2.circlepath")
                }
            }
            .buttonStyle(.kinsmen(.outline, .md, iconOnly: true))
            .disabled(coordinator.phase == .noICloud)
            .help(L10n.t("Sync nu en lees de fonts opnieuw in", "Sync now and read fonts again"))
        }
    }
}
#endif
