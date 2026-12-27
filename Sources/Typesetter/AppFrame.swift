#if os(macOS)
import AppKit
import SwiftUI
import TypesetterCore

// Het hoofdscherm in Typesetters eigen look (richting F, "werkbank"): links een zachte zijbalk met één lijst
// (pictogram, naam, aantal), rechts de pagina op warm wit. Het logo is het app-icoon (Aa in Space Grotesk met de
// lime stip) met "Typesetter" in Space Grotesk.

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

/// Zijbalk en pagina. Elk deel krijgt een vaste breedte, zodat niets het scherm breder kan maken dan het venster.
struct AppFrameView<Content: View>: View {
    @Binding var filter: CatalogFilter
    @Binding var page: AppPage
    @ViewBuilder let content: Content

    static var sidebarWidth: CGFloat { 228 }

    var body: some View {
        GeometryReader { geometry in
            let side = Self.sidebarWidth
            HStack(spacing: 0) {
                Sidebar(filter: $filter, page: $page)
                    .frame(width: side, height: geometry.size.height)
                    .background(KColor.sidebar)
                content
                    .frame(width: max(0, geometry.size.width - side), height: geometry.size.height, alignment: .topLeading)
                    .clipped()
            }
            .frame(width: geometry.size.width, height: geometry.size.height, alignment: .topLeading)
        }
        .background(KColor.page)
        .ignoresSafeArea()
    }
}

/// Het logo: het app-icoon en "Typesetter".
struct AppBrand: View {
    var body: some View {
        HStack(spacing: 10) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .interpolation(.high)
                .frame(width: 34, height: 34)
            Text("Typesetter")
                .font(KFont.display(17, weight: 700))
                .tracking(-0.3)
                .foregroundStyle(KColor.ink)
                .lineLimit(1)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Typesetter")
    }
}

/// De zijbalk: één lijst met de bibliotheek, Google Fonts, teams, klanten en collecties; onderaan onderhoud,
/// instellingen en de sync.
struct Sidebar: View {
    @EnvironmentObject private var coordinator: SyncCoordinator
    @EnvironmentObject private var catalog: FontCatalog
    @Binding var filter: CatalogFilter
    @Binding var page: AppPage

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Ruimte voor de knoppen van het venster (sluiten, verkleinen, vergroten).
            AppBrand()
                .padding(.leading, 6)
                .padding(.top, 46)
                .padding(.bottom, 14)
            // Alles schuift mee, zodat een kopje nooit los boven iets anders blijft hangen; alleen de sync staat vast.
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    sections
                    Spacer(minLength: 0).frame(height: 18)
                    upkeep
                }
                .padding(.bottom, 12)
            }
            .scrollIndicators(.never)
            SyncFooter()
                .padding(.top, 4)
        }
        .padding(.horizontal, 14)
        .padding(.bottom, 14)
    }

    @ViewBuilder
    private var upkeep: some View {
                if !catalog.issues.isEmpty {
                    SidebarRow(icon: "exclamationmark.triangle", title: L10n.t("Problemen", "Problems"), count: catalog.issues.count,
                               isOn: isScope(.problems), warning: true) { show(.problems) }
                }
                let off = count { !$0.active }
                if off > 0 {
                    SidebarRow(icon: "moon", title: L10n.t("Uitgezet", "Turned off"), count: off, isOn: isScope(.disabled)) { show(.disabled) }
                }
                SidebarRow(icon: "trash", title: L10n.t("Prullenbak", "Trash"),
                           count: coordinator.trash.isEmpty ? nil : coordinator.trash.count, isOn: page == .trash) { page = .trash }
                SidebarRow(icon: "gearshape", title: L10n.t("Instellingen", "Settings"), isOn: page == .settings) { page = .settings }
    }

    @ViewBuilder
    private var sections: some View {
        SidebarRow(icon: "textformat", title: L10n.t("Alle fonts", "All fonts"), count: catalog.fonts.count, isOn: isScope(.all)) { show(.all) }
        SidebarRow(icon: "person", title: L10n.t("Mijn fonts", "My fonts"), count: count { $0.source == .mine },
                   isOn: isScope(.source(.mine))) { show(.source(.mine)) }
        if !coordinator.teams.isEmpty {
            SidebarRow(icon: "person.2", title: L10n.t("Teamfonts", "Team fonts"), count: count { !$0.teamIDs.isEmpty },
                       isOn: isScope(.team(nil))) { show(.team(nil)) }
        }
        SidebarRow(icon: "apple.logo", title: L10n.t("Systeem", "System"), count: count { $0.source == .system },
                   isOn: isScope(.source(.system))) { show(.source(.system)) }
        let adobe = count { $0.source == .adobe }
        if adobe > 0 {
            SidebarRow(icon: "a.square", title: "Adobe Fonts", count: adobe, isOn: isScope(.source(.adobe))) { show(.source(.adobe)) }
        }
        let other = count { $0.source == .other }
        if other > 0 {
            SidebarRow(icon: "tray", title: L10n.t("Overig", "Other"), count: other, isOn: isScope(.source(.other))) { show(.source(.other)) }
        }
        SidebarRow(icon: "globe", title: "Google Fonts", isOn: page == .googleFonts) { page = .googleFonts }

        SidebarHeading(L10n.t("Teams", "Teams"))
        ForEach(coordinator.teams) { team in
            SidebarRow(icon: team.available ? "person.2" : "folder.badge.questionmark", title: team.name, count: team.fonts.count,
                       isOn: page == .team(team.teamID)) { page = .team(team.teamID) }
        }
        SidebarRow(icon: "plus", title: coordinator.teams.isEmpty ? L10n.t("Team toevoegen", "Add a team") : L10n.t("Nog een team", "Another team"),
                   isOn: page == .addTeam, quiet: true) {
            if coordinator.teams.isEmpty { page = .addTeam } else { coordinator.chooseTeamFolder() }
        }

        let clients = Array(Set(catalog.fonts.compactMap(\.client))).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        if !clients.isEmpty {
            SidebarHeading(L10n.t("Klanten", "Clients"))
            ForEach(clients, id: \.self) { client in
                SidebarRow(icon: "folder", title: client, count: count { $0.client == client }, isOn: isScope(.client(client))) {
                    show(.client(client))
                }
            }
        }

        let collections = (coordinator.report?.collections ?? [:]).sorted { $0.key.localizedStandardCompare($1.key) == .orderedAscending }
        if !collections.isEmpty {
            SidebarHeading(L10n.t("Collecties", "Collections"))
            ForEach(collections, id: \.key) { entry in
                let scope = CatalogFilter.Scope.collection(name: entry.key, members: entry.value)
                SidebarRow(icon: "square.stack", title: entry.key, count: count { CatalogFilter(scope: scope).matches($0) },
                           isOn: isScope(scope)) { show(scope) }
            }
        }
    }

    private func isScope(_ scope: CatalogFilter.Scope) -> Bool { page == .library && filter.scope == scope }

    private func show(_ scope: CatalogFilter.Scope) {
        filter.scope = scope
        page = .library
    }

    private func count(_ predicate: (CatalogFont) -> Bool) -> Int { catalog.fonts.filter(predicate).count }
}

/// Een kopje in de zijbalk.
struct SidebarHeading: View {
    let title: String
    init(_ title: String) { self.title = title }

    var body: some View {
        Text(title)
            .font(KFont.body(12, weight: 500))
            .foregroundStyle(KColor.inkMuted)
            .padding(.horizontal, 10)
            .padding(.top, 18)
            .padding(.bottom, 4)
    }
}

/// Een regel in de zijbalk. Gekozen: een wit vlak met een zachte schaduw en vette tekst.
struct SidebarRow: View {
    let icon: String
    let title: String
    var count: Int?
    let isOn: Bool
    /// Telling in een waarschuwingskleur (bij Problemen).
    var warning = false
    /// Lichter, voor "Team toevoegen".
    var quiet = false
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .font(.system(size: 13, weight: .medium))
                    .frame(width: 18)
                    .foregroundStyle(quiet ? KColor.inkMuted : KColor.ink.opacity(isOn ? 1 : 0.8))
                Text(title)
                    .font(KFont.body(14, weight: isOn ? 600 : 400))
                    .foregroundStyle(quiet ? KColor.inkMuted : KColor.ink)
                    .lineLimit(1)
                Spacer(minLength: 4)
                if let count {
                    Text(count.formatted())
                        .font(KFont.body(12, weight: warning ? 600 : 400))
                        .monospacedDigit()
                        .foregroundStyle(warning ? KColor.warningInk : KColor.inkMuted)
                }
            }
            .padding(.horizontal, 10)
            .frame(height: 30)
            .background {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(isOn ? KColor.card : hovering ? KColor.hover : .clear)
                    .shadow(color: .black.opacity(isOn ? 0.06 : 0), radius: 1.5, y: 1)
            }
            .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(title)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// Onderaan de zijbalk: of alles gesynct is, met de knop om nu te syncen.
struct SyncFooter: View {
    @EnvironmentObject private var coordinator: SyncCoordinator
    @EnvironmentObject private var catalog: FontCatalog

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Rectangle().fill(KColor.line).frame(height: 1).padding(.bottom, 10)
            HStack(spacing: 8) {
                TimelineView(.periodic(from: .now, by: 30)) { _ in
                    HStack(spacing: 7) {
                        Circle()
                            .fill(coordinator.statusIsBad ? KColor.danger : coordinator.phase == .syncing ? KColor.inkMuted : KColor.successInk)
                            .frame(width: 7, height: 7)
                        Text(coordinator.statusText)
                            .font(KFont.body(12))
                            .foregroundStyle(coordinator.statusIsBad ? KColor.dangerInk : KColor.inkMuted)
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 4)
                Button {
                    coordinator.syncNow(manual: true)
                    catalog.reload()
                } label: {
                    Group {
                        if coordinator.phase == .syncing || catalog.loading {
                            ProgressView().controlSize(.mini)
                        } else {
                            Image(systemName: "arrow.triangle.2.circlepath").font(.system(size: 12, weight: .medium))
                        }
                    }
                    .foregroundStyle(KColor.ink)
                    .frame(width: 26, height: 26)
                    .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .disabled(coordinator.phase == .noICloud)
                .help(L10n.t("Sync nu en lees de fonts opnieuw in", "Sync now and read fonts again"))
            }
            .padding(.horizontal, 10)
        }
    }
}

/// Een knop met eigen inhoud (bijvoorbeeld "Elke soort ▾") die een Kinsmen-menu opent.
struct KLabelMenu<Label: View, Content: View>: View {
    let help: String
    @ViewBuilder let label: () -> Label
    @ViewBuilder let content: () -> Content
    @State private var open = false

    init(help: String, @ViewBuilder label: @escaping () -> Label, @ViewBuilder content: @escaping () -> Content) {
        self.help = help
        self.label = label
        self.content = content
    }

    var body: some View {
        Button { open.toggle() } label: { label() }
            .buttonStyle(.plain)
            .help(help)
            .popover(isPresented: $open, arrowEdge: .bottom) {
                KMenuPanel(close: { open = false }, content: content)
            }
    }
}

/// Een veld op de pagina (zoeken, voorbeeldtekst): een zacht vlak zonder rand; met focus een dunne lijn.
struct KField: View {
    let systemImage: String
    let placeholder: String
    @Binding var text: String
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: systemImage)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(KColor.inkMuted)
            TextField("", text: $text, prompt: Text(placeholder).foregroundStyle(KColor.inkMuted))
                .textFieldStyle(.plain)
                .font(KFont.body(14))
                .foregroundStyle(KColor.ink)
                .focused($focused)
            if !text.isEmpty {
                Button { text = "" } label: { Image(systemName: "xmark.circle.fill") }
                    .buttonStyle(.plain)
                    .foregroundStyle(KColor.inkMuted)
                    .help(L10n.t("Leegmaken", "Clear"))
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 38)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(KColor.field))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
            .strokeBorder(focused ? KColor.ink.opacity(0.35) : .clear, lineWidth: 1))
    }
}

/// "Elke soort ▾": kies welke soort fonts je ziet.
struct KindMenu: View {
    @Binding var kind: FontKind?
    var kinds: [FontKind] = [.sans, .serif, .mono, .script, .display, .symbol]

    var body: some View {
        KLabelMenu(help: L10n.t("Kies een soort", "Choose a kind")) {
            MenuLabel(text: kind.map(KindChips.title) ?? L10n.t("Elke soort", "Every kind"), isActive: kind != nil)
        } content: {
            KMenuButton(L10n.t("Elke soort", "Every kind")) { kind = nil }
            KMenuDivider()
            ForEach(kinds, id: \.self) { value in
                KMenuButton(KindChips.title(value)) { kind = value }
            }
        }
    }
}

/// "32 pt ▾": hoe groot de voorbeelden zijn.
struct SizeMenu: View {
    @Binding var size: Double
    var sizes: [Double] = [18, 24, 32, 40, 56, 72, 96]

    var body: some View {
        KLabelMenu(help: L10n.t("Grootte van de voorbeelden", "Size of the samples")) {
            MenuLabel(text: "\(Int(size)) pt", isActive: false)
        } content: {
            ForEach(sizes, id: \.self) { value in
                KMenuButton("\(Int(value)) pt") { size = value }
            }
        }
    }
}

/// Wat er op een menuknop staat: tekst en een pijltje, op een zacht vlak.
struct MenuLabel: View {
    let text: String
    var isActive = false
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 6) {
            Text(text).font(KFont.body(13, weight: isActive ? 600 : 500)).lineLimit(1)
            Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold)).foregroundStyle(KColor.inkMuted)
        }
        .foregroundStyle(KColor.ink)
        .padding(.horizontal, 12)
        .frame(height: 38)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(hovering ? KColor.field.opacity(0.7) : KColor.field))
        .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .fixedSize()
        .onHover { hovering = $0 }
    }
}
#endif
