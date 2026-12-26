#if os(macOS)
import AppKit
import SwiftUI
import TypesetterCore

// Het hoofdscherm volgens kinsmen-ui `app-frame.tsx` (thema "Signal"): een donker frame met de zijbalk, en de pagina
// op een afgerond paneel. Het frame is in licht en donker gelijk; licht of donker verandert de pagina.
// Uitzondering voor Typesetter: geen lichte rand (backdrop) om het frame; het frame loopt tot de rand van het venster.

/// Kleuren van het frame (`--frame`, `--frame-raise`, `--frame-ink`, `--frame-muted`).
enum KChrome {
    static let frame = Color(nsColor: color(0x0B0B0C))
    static let nsFrame = color(0x0B0B0C)
    static let raise = dynamic(light: 0x232326, dark: 0x1F1F22)
    static let ink = Color(nsColor: color(0xF4F4F1))
    static let muted = dynamic(light: 0xA1A1A6, dark: 0x9A9A9F)
    static let warning = Color(nsColor: color(0xFFCB6B))

    /// `--radius-panel`.
    static let panelRadius: CGFloat = 28
    /// Onder deze vensterbreedte toont de zijbalk alleen pictogrammen.
    static let compactWidth: CGFloat = 1040

    private static func color(_ hex: UInt32) -> NSColor {
        NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }

    private static func dynamicNS(light: UInt32, dark: UInt32) -> NSColor {
        NSColor(name: nil) { $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? color(dark) : color(light) }
    }

    private static func dynamic(light: UInt32, dark: UInt32) -> Color {
        Color(nsColor: dynamicNS(light: light, dark: dark))
    }
}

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

/// Smalle zijbalk (alleen pictogrammen) in een klein venster.
private struct SidebarCompactKey: EnvironmentKey { static let defaultValue = false }

extension EnvironmentValues {
    var sidebarCompact: Bool {
        get { self[SidebarCompactKey.self] }
        set { self[SidebarCompactKey.self] = newValue }
    }
}

/// Frame, zijbalk en paneel. De pagina komt in `content`. In een smal venster wordt de zijbalk smal.
struct AppFrameView<Sidebar: View, Content: View>: View {
    @ViewBuilder let sidebar: Sidebar
    @ViewBuilder let content: Content

    var body: some View {
        GeometryReader { geometry in
            let compact = geometry.size.width < KChrome.compactWidth
            HStack(spacing: 0) {
                sidebar
                    .frame(width: compact ? 72 : 236)
                    .environment(\.sidebarCompact, compact)
                content
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(RoundedRectangle(cornerRadius: KChrome.panelRadius, style: .continuous).fill(KColor.page))
                    .clipShape(RoundedRectangle(cornerRadius: KChrome.panelRadius, style: .continuous))
                    .padding([.top, .bottom, .trailing], 10)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(KChrome.frame)
        .ignoresSafeArea()
    }
}

/// Bovenaan de zijbalk: het icoon en de naam (`SidebarBrand`).
struct SidebarBrand: View {
    @Environment(\.sidebarCompact) private var compact

    var body: some View {
        HStack(spacing: 12) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .interpolation(.high)
                .frame(width: 40, height: 40)
            if !compact {
                Text("Typesetter")
                    .font(KFont.display(17, weight: 700))
                    .tracking(-0.3)
                    .foregroundStyle(KChrome.ink)
                Spacer(minLength: 0)
            }
        }
        .frame(maxWidth: .infinity, alignment: compact ? .center : .leading)
        .padding(.horizontal, compact ? 0 : 8)
        .padding(.vertical, 8)
    }
}

/// Een menugroep die je met zijn kopje open- en dichtklapt (`NavSection`). Onthouden onder `key`;
/// gaat vanzelf open als een van zijn pagina's gekozen wordt.
struct NavSection<Content: View>: View {
    let key: String
    let title: String
    let containsActive: Bool
    @ViewBuilder let content: Content
    @AppStorage private var closed: Bool
    @State private var hovering = false
    @Environment(\.sidebarCompact) private var compact

    init(key: String, title: String, containsActive: Bool, @ViewBuilder content: () -> Content) {
        self.key = key
        self.title = title
        self.containsActive = containsActive
        self.content = content()
        _closed = AppStorage(wrappedValue: false, "nav.closed." + key)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Button {
                withAnimation(.easeOut(duration: 0.15)) { closed.toggle() }
            } label: {
                HStack(spacing: 8) {
                    if compact {
                        Rectangle().fill(KChrome.raise).frame(height: 1)
                    } else {
                        Text(title).font(KFont.body(12, weight: 500)).lineLimit(1)
                        Spacer(minLength: 4)
                    }
                    Image(systemName: "chevron.down")
                        .font(.system(size: 10, weight: .semibold))
                        .rotationEffect(.degrees(closed ? -90 : 0))
                }
                .foregroundStyle(hovering ? KChrome.ink : KChrome.muted)
                .padding(.horizontal, 8)
                .frame(height: 32)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { hovering = $0 }
            .help(compact ? title : closed ? L10n.t("Uitklappen", "Expand") : L10n.t("Inklappen", "Collapse"))
            if !closed {
                VStack(alignment: .leading, spacing: 2) { content }
            }
        }
        .onChange(of: containsActive) { if containsActive { closed = false } }
    }
}

/// Een regel in de zijbalk (`SidebarMenuButton`): gekozen is een lichter vlak, vet, met een stip in de accentkleur.
struct SidebarItem: View {
    let icon: String
    let title: String
    var count: Int?
    let isSelected: Bool
    /// Telling in een waarschuwingskleur (bij Problemen).
    var warning = false
    let action: () -> Void
    @State private var hovering = false
    @Environment(\.sidebarCompact) private var compact

    var body: some View {
        if compact { compactBody } else { fullBody }
    }

    /// Smalle zijbalk: alleen het pictogram; de naam staat in de tooltip.
    private var compactBody: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(KChrome.ink)
                .frame(maxWidth: .infinity)
                .frame(height: 40)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(isSelected || hovering ? KChrome.raise : .clear))
                .overlay(alignment: .topTrailing) {
                    if isSelected || (warning && (count ?? 0) > 0) {
                        Circle().fill(isSelected ? KColor.signal : KChrome.warning).frame(width: 7, height: 7).padding(6)
                    }
                }
                .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(count.map { "\(title) (\($0))" } ?? title)
    }

    private var fullBody: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .font(.system(size: 14, weight: .medium))
                    .frame(width: 18)
                Text(title)
                    .font(KFont.body(15, weight: isSelected ? 600 : 500))
                    .lineLimit(1)
                Spacer(minLength: 4)
                if let count, warning, count > 0 {
                    Text(count.formatted()).font(KFont.body(12, weight: 600)).monospacedDigit()
                        .foregroundStyle(KChrome.frame)
                        .padding(.horizontal, 7)
                        .frame(minWidth: 22, minHeight: 20)
                        .background(Capsule().fill(KChrome.warning))
                } else if let count {
                    Text(count.formatted()).font(KFont.body(12, weight: 500)).monospacedDigit()
                        .foregroundStyle(KChrome.muted)
                }
                if isSelected {
                    Circle().fill(KColor.signal).frame(width: 8, height: 8)
                }
            }
            .foregroundStyle(KChrome.ink)
            .padding(.horizontal, 12)
            .frame(height: 40)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(isSelected || hovering ? KChrome.raise : .clear))
            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

/// Schakelaar met een schuivend bolletje op het frame (`SegmentedSwitch`, tone "frame"): licht, donker, zoals macOS.
struct FrameThemeSwitch: View {
    @AppStorage(AppAppearance.key) private var stored = AppAppearance.system.rawValue
    @Namespace private var knob
    @Environment(\.sidebarCompact) private var compact

    private let options: [(AppAppearance, String, String)] = [
        (.system, "circle.lefthalf.filled", L10n.t("Zoals macOS", "Same as macOS")),
        (.light, "sun.max", L10n.t("Licht", "Light")),
        (.dark, "moon", L10n.t("Donker", "Dark")),
    ]

    var body: some View {
        let layout = compact ? AnyLayout(VStackLayout(spacing: 4)) : AnyLayout(HStackLayout(spacing: 4))
        layout {
            ForEach(options, id: \.0) { value, icon, label in
                let active = stored == value.rawValue
                Button {
                    withAnimation(.easeOut(duration: 0.18)) { stored = value.rawValue }
                    AppAppearance.apply(value)
                } label: {
                    Image(systemName: icon)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(active ? KChrome.frame : KChrome.muted)
                        .frame(width: 32, height: 32)
                        .background {
                            if active { Capsule().fill(KChrome.ink).matchedGeometryEffect(id: "knob", in: knob) }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .help(label)
            }
        }
        .padding(4)
        .background(Capsule().fill(KChrome.raise))
    }
}

/// De balk boven de pagina: zoeken, en of alles gesynct is.
struct PageBar: View {
    @EnvironmentObject private var coordinator: SyncCoordinator
    @EnvironmentObject private var catalog: FontCatalog
    @Binding var search: String

    var body: some View {
        HStack(spacing: 12) {
            KSearchField(placeholder: L10n.t("Zoek op naam, familie of klant", "Search name, family or client"), text: $search)
                .frame(maxWidth: 380)
            Spacer(minLength: 12)
            TimelineView(.periodic(from: .now, by: 30)) { _ in
                HStack(spacing: 6) {
                    Circle()
                        .fill(coordinator.statusIsBad ? KColor.danger : coordinator.phase == .syncing ? KColor.inkMuted : KColor.successInk)
                        .frame(width: 7, height: 7)
                    Text(coordinator.statusText)
                        .kText(.small, coordinator.statusIsBad ? KColor.dangerInk : KColor.inkMuted)
                        .lineLimit(1)
                }
            }
            .layoutPriority(-1)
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
            .buttonStyle(.kinsmen(.outline, .sm, iconOnly: true))
            .disabled(coordinator.phase == .noICloud)
            .help(L10n.t("Sync nu en lees de fonts opnieuw in", "Sync now and read fonts again"))
        }
    }
}

/// De zijbalk: merk, inklapbare groepen, en onderaan instellingen, prullenbak en licht/donker.
struct LibrarySidebar: View {
    @EnvironmentObject private var coordinator: SyncCoordinator
    @EnvironmentObject private var catalog: FontCatalog
    @Environment(\.sidebarCompact) private var compact
    @Binding var filter: CatalogFilter
    @Binding var page: AppPage

    private var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Ruimte voor de knoppen van het venster (sluiten, verkleinen, vergroten).
            SidebarBrand()
                .padding(.horizontal, 10)
                .padding(.top, 38)
                .padding(.bottom, 6)
            ScrollView { sections.padding(.horizontal, 10).padding(.bottom, 12) }
                .scrollIndicators(.never)
            VStack(alignment: .leading, spacing: 2) {
                Rectangle().fill(KChrome.raise).frame(height: 1).padding(.horizontal, 8).padding(.bottom, 8)
                pageItem(.settings, "gearshape", L10n.t("Instellingen", "Settings"))
                pageItem(.trash, "trash", L10n.t("Prullenbak", "Trash"), count: coordinator.trash.count)
                HStack {
                    FrameThemeSwitch()
                    if !compact {
                        Spacer()
                        Text("v\(version)").font(KFont.body(12, weight: 500)).foregroundStyle(KChrome.muted)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.horizontal, compact ? 0 : 6)
                .padding(.top, 10)
            }
            .padding(.horizontal, 10)
            .padding(.bottom, 14)
        }
    }

    private var sections: some View {
        VStack(alignment: .leading, spacing: 8) {
            let libraryScopes: [CatalogFilter.Scope] = [.all, .source(.mine), .team(nil), .source(.system), .source(.adobe), .source(.other)]
            NavSection(key: "library", title: L10n.t("Bibliotheek", "Library"),
                       containsActive: page == .library && libraryScopes.contains(filter.scope)) {
                item(.all, "textformat", L10n.t("Alle fonts", "All fonts"), catalog.fonts.count)
                item(.source(.mine), "person", L10n.t("Mijn fonts", "My fonts"), count { $0.source == .mine })
                if !coordinator.teams.isEmpty {
                    item(.team(nil), "person.2", L10n.t("Teamfonts", "Team fonts"), count { !$0.teamIDs.isEmpty })
                }
                item(.source(.system), "apple.logo", L10n.t("Systeem", "System"), count { $0.source == .system })
                item(.source(.adobe), "a.square", "Adobe Fonts", count { $0.source == .adobe })
                item(.source(.other), "tray", L10n.t("Overig", "Other"), count { $0.source == .other })
            }

            NavSection(key: "discover", title: L10n.t("Ontdekken", "Discover"), containsActive: page == .googleFonts) {
                pageItem(.googleFonts, "globe", "Google Fonts")
            }

            NavSection(key: "upkeep", title: L10n.t("Onderhoud", "Upkeep"),
                       containsActive: page == .library && (filter.scope == .disabled || filter.scope == .problems)) {
                item(.disabled, "moon", L10n.t("Uitgezet", "Turned off"), count { !$0.active })
                SidebarItem(icon: "exclamationmark.triangle", title: L10n.t("Problemen", "Problems"),
                            count: catalog.issues.count, isSelected: page == .library && filter.scope == .problems,
                            warning: !catalog.issues.isEmpty) {
                    filter.scope = .problems
                    page = .library
                }
            }

            NavSection(key: "teams", title: L10n.t("Teams", "Teams"), containsActive: isTeamPage) {
                ForEach(coordinator.teams) { team in
                    pageItem(.team(team.teamID), team.available ? "person.2.fill" : "folder.badge.questionmark", team.name,
                             count: team.fonts.count)
                }
                pageItem(.addTeam, "plus", coordinator.teams.isEmpty ? L10n.t("Team toevoegen", "Add a team")
                                                                     : L10n.t("Nog een team", "Another team"))
            }

            let clients = Array(Set(catalog.fonts.compactMap(\.client))).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
            if !clients.isEmpty {
                NavSection(key: "clients", title: L10n.t("Klanten", "Clients"),
                           containsActive: page == .library && clients.contains { filter.scope == .client($0) }) {
                    ForEach(clients, id: \.self) { client in
                        item(.client(client), "folder", client, count { $0.client == client })
                    }
                }
            }

            let collections = (coordinator.report?.collections ?? [:]).sorted { $0.key.localizedStandardCompare($1.key) == .orderedAscending }
            if !collections.isEmpty {
                NavSection(key: "collections", title: L10n.t("Collecties", "Collections"),
                           containsActive: page == .library && collections.contains { filter.scope == .collection(name: $0.key, members: $0.value) }) {
                    ForEach(collections, id: \.key) { entry in
                        let scope = CatalogFilter.Scope.collection(name: entry.key, members: entry.value)
                        item(scope, "square.stack", entry.key, count { CatalogFilter(scope: scope).matches($0) })
                    }
                }
            }
        }
    }

    private var isTeamPage: Bool {
        if case .team = page { return true }
        return page == .addTeam
    }

    private func pageItem(_ target: AppPage, _ icon: String, _ title: String, count: Int? = nil) -> some View {
        SidebarItem(icon: icon, title: title, count: count, isSelected: page == target) {
            if target == .addTeam && !coordinator.teams.isEmpty {
                coordinator.chooseTeamFolder()
            } else {
                page = target
            }
        }
    }

    private func count(_ predicate: (CatalogFont) -> Bool) -> Int { catalog.fonts.filter(predicate).count }

    private func item(_ scope: CatalogFilter.Scope, _ icon: String, _ title: String, _ count: Int) -> some View {
        SidebarItem(icon: icon, title: title, count: count, isSelected: page == .library && filter.scope == scope) {
            filter.scope = scope
            page = .library
        }
    }
}
#endif
