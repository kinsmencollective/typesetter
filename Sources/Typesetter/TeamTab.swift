#if os(macOS)
import SwiftUI
import TypesetterCore

struct TeamTab: View {
    @EnvironmentObject private var coordinator: SyncCoordinator
    @State private var selected: String?

    var body: some View {
        let teams = coordinator.teams
        if let first = teams.first {
            let team = teams.first { $0.teamID == selected } ?? first
            VStack(alignment: .leading, spacing: 12) {
                if teams.count > 1 {
                    if teams.count <= 3 {
                        KSegmented(selection: Binding(get: { team.teamID }, set: { selected = $0 }),
                                   options: teams.map { (value: $0.teamID, title: $0.name) }, height: 36)
                    } else {
                        Picker(L10n.t("Team", "Team"), selection: Binding(get: { team.teamID }, set: { selected = $0 })) {
                            ForEach(teams) { Text($0.name).tag($0.teamID) }
                        }
                        .labelsHidden()
                        .pickerStyle(.menu)
                    }
                }
                TeamDetail(team: team).id(team.teamID)
            }
        } else {
            NoTeamView()
        }
    }
}

/// Uitleg en de knop om een team te maken of er lid van te worden.
struct NoTeamView: View {
    @EnvironmentObject private var coordinator: SyncCoordinator

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(L10n.t("Deel fonts met je team", "Share fonts with your team"))
                .kText(.heading)
            Text(L10n.t("Een teambibliotheek is een gedeelde map in iCloud Drive. Fonts die je erin zet, komen vanzelf bij iedereen in het team.",
                        "A team library is a shared folder in iCloud Drive. Fonts you put in it reach everyone on the team automatically."))
                .kText(.small, KColor.inkMuted)
                .fixedSize(horizontal: false, vertical: true)

            KCard {
                VStack(alignment: .leading, spacing: 12) {
                    step(1, L10n.t("Maak hieronder een nieuwe, lege map, bijvoorbeeld in iCloud Drive/Typesetter, en geef het team een naam.",
                                   "Create a new, empty folder below, for example in iCloud Drive/Typesetter, and name the team."))
                    step(2, L10n.t("Deel die map in de Finder met je collega's: rechtsklik → Deel. Kies of ze mogen wijzigen of alleen kijken.",
                                   "Share that folder with your colleagues in Finder: right-click → Share. Choose whether they can make changes or only view."))
                    step(3, L10n.t("Collega's installeren Typesetter en kiezen hier dezelfde map.",
                                   "Colleagues install Typesetter and choose the same folder here."))
                }
            }

            Button(L10n.t("Kies teammap…", "Choose team folder…")) { coordinator.chooseTeamFolder() }
                .buttonStyle(.kinsmen(.primary, .md))
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func step(_ n: Int, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text("\(n)")
                .font(KFont.body(12, weight: 600))
                .foregroundStyle(KColor.page)
                .frame(width: 20, height: 20)
                .background(Circle().fill(KColor.ink))
            Text(text)
                .kText(.small)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

struct TeamDetail: View {
    @EnvironmentObject private var coordinator: SyncCoordinator
    let team: TeamSummary
    @State private var search = ""
    /// Opengeklapte families, per klant: "klant\tfamilie".
    @State private var expanded: Set<String> = []
    @State private var openClients: Set<String> = []
    @State private var dropTargeted = false

    /// Klantmappen, inclusief nieuwe lege klanten; gefilterd op de zoekterm.
    private var clientGroups: [ClientGroup] {
        var groups = ClientGroup.group(team.fonts)
        let empty = coordinator.emptyClients(in: team).map { ClientGroup(name: $0, fonts: []) }
        if !empty.isEmpty {
            let loose = groups.filter { $0.name == nil }
            groups = (groups.filter { $0.name != nil } + empty)
                .sorted { ($0.name ?? "").localizedStandardCompare($1.name ?? "") == .orderedAscending } + loose
        }
        return ClientGroup.filter(groups, search: search)
    }

    /// Het team werkt met klanten zodra er één bestaat.
    private var usesClients: Bool {
        team.fonts.contains { $0.client != nil } || !coordinator.emptyClients(in: team).isEmpty
    }

    var body: some View {
        let groups = clientGroups
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(team.name).kText(.heading)
                    Text(subtitle)
                        .kText(.small, KColor.inkMuted)
                        .lineLimit(2)
                }
                Spacer()
                KIconMenu(systemImage: "ellipsis", help: L10n.t("Meer", "More"), bordered: true,
                          startOpen: ProcessInfo.processInfo.environment["TYPESETTER_DEMO_MENU"] == "1") {
                    if team.available && team.canWrite {
                        KMenuButton(L10n.t("Nieuwe klant…", "New client…")) { coordinator.newClient(in: team) }
                        KMenuDivider()
                    }
                    KMenuButton(L10n.t("Toon map in Finder", "Show folder in Finder")) { coordinator.revealTeam(team) }
                        .disabled(!team.available)
                    KMenuButton(L10n.t("Kies map opnieuw…", "Choose folder again…")) { coordinator.relocateTeam(team) }
                    KMenuButton(L10n.t("Nog een team toevoegen…", "Add another team…")) { coordinator.chooseTeamFolder() }
                    KMenuDivider()
                    KMenuButton(L10n.t("Verlaat team…", "Leave team…"), role: .destructive) { coordinator.leaveTeam(team) }
                }
            }

            if !team.available {
                KCallout(tone: .warning, systemImage: "folder.badge.questionmark",
                         text: L10n.t("De teammap is niet bereikbaar. Hernoemd of verplaatst? Kies hem opnieuw. Je teamfonts blijven gewoon staan.",
                                      "The team folder can't be reached. Renamed or moved? Choose it again. Your team fonts stay installed.")) {
                    Button(L10n.t("Kies map opnieuw…", "Choose folder again…")) { coordinator.relocateTeam(team) }
                        .buttonStyle(.kinsmen(.outline, .sm))
                }
            } else if team.canWrite {
                dropZone
            }

            if team.fonts.count > 8 || usesClients {
                KSearchField(placeholder: usesClients ? L10n.t("Zoek op klant of font", "Search client or font")
                                                      : L10n.t("Zoeken in team", "Search team"),
                             text: $search)
            }

            if team.fonts.isEmpty && !usesClients {
                KEmptyState(systemImage: "person.2",
                            title: L10n.t("Nog geen teamfonts", "No team fonts yet"),
                            text: team.canWrite
                                ? L10n.t("Sleep fonts hierboven in het vak, of deel ze onder Fonts met het team-knopje.",
                                         "Drag fonts into the box above, or share them under Fonts with the team button.")
                                : L10n.t("Zodra iemand iets deelt, verschijnt het hier.",
                                         "Once someone shares something, it shows up here."))
            } else if groups.isEmpty {
                KEmptyState(systemImage: "magnifyingglass", title: L10n.t("Niets gevonden", "Nothing found"), text: "")
            } else {
                KCard(padding: 4) {
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 0) {
                            if usesClients {
                                ForEach(groups) { group in
                                    ClientRow(group: group, team: team, isExpanded: clientOpen(group.id))
                                    if clientOpen(group.id).wrappedValue {
                                        if group.fonts.isEmpty {
                                            HStack(spacing: 10) {
                                                Text(L10n.t("Nog leeg.", "Empty."))
                                                    .kText(.caption, KColor.inkMuted)
                                                if team.canWrite, let name = group.name {
                                                    Button(L10n.t("Voeg fonts toe…", "Add fonts…")) { coordinator.addFonts(to: team, client: name) }
                                                        .buttonStyle(.kinsmen(.outline, .sm))
                                                }
                                            }
                                            .padding(.leading, 48)
                                            .padding(.vertical, 6)
                                        }
                                        familyRows(group.fonts, client: group.name, indent: 18)
                                    }
                                }
                            } else {
                                familyRows(groups.flatMap(\.fonts), client: nil, indent: 0)
                            }
                        }
                    }
                }
                .frame(maxHeight: .infinity)
            }
        }
        .onAppear {
            expanded = Set(coordinator.initiallyExpandedFamilies.map { "\(coordinator.initiallyOpenClients.first ?? "")\t\($0)" })
            openClients = coordinator.initiallyOpenClients
        }
    }

    @ViewBuilder
    private func familyRows(_ fonts: [FontSummary], client: String?, indent: CGFloat) -> some View {
        ForEach(FontFamilyGroup.group(fonts)) { family in
            if family.fonts.count == 1, let only = family.fonts.first {
                TeamFontRow(font: only, team: team, title: only.displayName, client: client, indent: indent)
            } else {
                let open = familyOpen(client, family.name)
                TeamFamilyRow(group: family, team: team, client: client, indent: indent, isExpanded: open)
                if open.wrappedValue {
                    ForEach(family.fonts) { font in
                        TeamFontRow(font: font, team: team, title: font.displayName, client: client, indent: indent, inFamily: true)
                    }
                }
            }
        }
    }

    /// Tijdens zoeken staan alle gevonden klanten open.
    private func clientOpen(_ id: String) -> Binding<Bool> {
        Binding(get: { !search.isEmpty || openClients.contains(id) },
                set: { open in
                    if open { openClients.insert(id) } else { openClients.remove(id) }
                })
    }

    private func familyOpen(_ client: String?, _ family: String) -> Binding<Bool> {
        let id = "\(client ?? "")\t\(family)"
        return Binding(get: { expanded.contains(id) },
                       set: { open in
                           if open { expanded.insert(id) } else { expanded.remove(id) }
                       })
    }

    private var subtitle: String {
        var parts = [L10n.fonts(team.fonts.count)]
        let clients = Set(team.fonts.compactMap(\.client)).count
        if clients > 0 { parts.append(clients == 1 ? L10n.t("1 klant", "1 client") : L10n.t("\(clients) klanten", "\(clients) clients")) }
        if !team.memberNames.isEmpty {
            parts.append(L10n.t("\(team.memberNames.count) Macs: ", "\(team.memberNames.count) Macs: ") + team.memberNames.joined(separator: ", "))
        }
        if team.available && !team.canWrite { parts.append(L10n.t("alleen kijken", "view only")) }
        return parts.joined(separator: " · ")
    }

    private var dropZone: some View {
        HStack(spacing: 10) {
            Image(systemName: "square.and.arrow.down")
                .font(.system(size: 14, weight: .medium))
            Text(L10n.t("Klik om fonts te kiezen en met \(team.name) te delen, of sleep ze hierheen",
                        "Click to choose fonts to share with \(team.name), or drop them here"))
                .font(KText.small.font)
                .fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(dropTargeted ? KColor.ink : KColor.inkMuted)
        .frame(maxWidth: .infinity)
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(dropTargeted ? KColor.hover : Color.clear)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                .foregroundStyle(dropTargeted ? KColor.ink : KColor.line)
        )
        .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .onTapGesture { coordinator.addFonts(to: team, client: nil) }
        .onHover { dropTargeted = $0 }
        .help(L10n.t("Fonts kiezen", "Choose fonts"))
        .dropDestination(for: URL.self) { urls, _ in
            coordinator.shareFiles(urls, with: team)
            return true
        } isTargeted: { targeted in
            dropTargeted = targeted
        }
    }
}

/// Een klantmap in een team: alles van die klant in één keer exporteren, aan/uit zetten of weghalen.
struct ClientRow: View {
    @EnvironmentObject private var coordinator: SyncCoordinator
    let group: ClientGroup
    let team: TeamSummary
    @Binding var isExpanded: Bool
    @State private var dropTargeted = false

    private var keys: [String] { group.fonts.map(\.key) }
    private var title: String { group.name ?? L10n.t("Zonder klant", "No client") }

    var body: some View {
        HStack(spacing: 6) {
            KDisclosureButton(isExpanded: $isExpanded)
            Image(systemName: group.name == nil ? "tray" : (dropTargeted ? "folder.fill.badge.plus" : "folder.fill"))
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(group.name == nil ? KColor.inkMuted : KColor.ink)
                .frame(width: 20)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).kText(.bodyMedium).lineLimit(1)
                Text(details).kText(.caption, KColor.inkMuted).lineLimit(1)
            }
            Spacer(minLength: 4)
            if !keys.isEmpty {
                KIconMenu(systemImage: "square.and.arrow.up", help: L10n.t("Alles van \(title) exporteren", "Export all of \(title)")) {
                    ExportMenuItems(keys: keys, name: title)
                }
            }
            if team.canWrite, team.available, let name = group.name {
                KIconMenu(systemImage: "ellipsis", help: L10n.t("Klant", "Client")) {
                    KMenuButton(L10n.t("Voeg fonts toe…", "Add fonts…")) { coordinator.addFonts(to: team, client: name) }
                    KMenuDivider()
                    KMenuButton(L10n.t("Hernoem klant…", "Rename client…")) { coordinator.renameClient(name, keys: keys, in: team) }
                    if keys.isEmpty {
                        KMenuButton(L10n.t("Verwijder lege klant", "Delete empty client")) { coordinator.forgetEmptyClient(name, in: team) }
                    } else {
                        KMenuButton(L10n.t("Fonts uit de klantmap halen", "Take fonts out of the client folder")) {
                            coordinator.setClient(nil, keys: keys, in: team)
                        }
                        KMenuDivider()
                        KMenuButton(L10n.t("Haal \(name) uit het team…", "Remove \(name) from the team…"), role: .destructive) {
                            coordinator.remove(keys, from: team, displayName: name)
                        }
                    }
                }
            }
            if !keys.isEmpty {
                KSwitch(isOn: Binding(get: { group.fonts.contains { !$0.excluded } },
                                      set: { coordinator.setExcluded(keys, !$0) }))
                    .help(L10n.t("Alle fonts van \(title) op deze Mac syncen of niet", "Sync all of \(title)'s fonts on this Mac or not"))
            }
        }
        .kRow()
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(dropTargeted ? KColor.hover : .clear))
        .opacity(!keys.isEmpty && group.fonts.allSatisfy(\.excluded) ? 0.6 : 1)
        .onTapGesture { withAnimation(.easeOut(duration: 0.15)) { isExpanded.toggle() } }
        .contextMenu {
            if !keys.isEmpty { ExportMenuItems(keys: keys, name: title) }
        }
        .dropDestination(for: URL.self) { urls, _ in
            guard team.canWrite, team.available else { return false }
            coordinator.shareFiles(urls, with: team, client: group.name)
            return true
        } isTargeted: { targeted in
            dropTargeted = targeted && team.canWrite
        }
    }

    private var details: String {
        guard !group.fonts.isEmpty else { return L10n.t("leeg", "empty") }
        let families = Set(group.fonts.map(\.family)).count
        var text = L10n.fonts(group.fonts.count) + " · "
            + (families == 1 ? L10n.t("1 familie", "1 family") : L10n.t("\(families) families", "\(families) families"))
        let excluded = group.fonts.filter(\.excluded).count
        if excluded == group.fonts.count {
            text += L10n.t(" · niet syncen", " · not synced")
        } else if excluded > 0 {
            text += L10n.t(" · \(excluded) niet syncen", " · \(excluded) not synced")
        }
        return text
    }
}

/// Menu-items: een font of familie bij een klant zetten.
struct ClientMenuItems: View {
    @EnvironmentObject private var coordinator: SyncCoordinator
    let keys: [String]
    let team: TeamSummary
    let current: String?

    var body: some View {
        let clients = coordinator.clientNames(in: team).filter { $0 != current }
        if !clients.isEmpty {
            KMenuSection(L10n.t("Zet bij klant", "Move to client")) {
                ForEach(clients, id: \.self) { client in
                    KMenuButton(client) { coordinator.setClient(client, keys: keys, in: team) }
                }
            }
            KMenuDivider()
        }
        KMenuButton(L10n.t("Nieuwe klant…", "New client…")) { coordinator.newClient(in: team, keys: keys) }
        if current != nil {
            KMenuButton(L10n.t("Uit de klantmap halen", "Take out of the client folder")) { coordinator.setClient(nil, keys: keys, in: team) }
        }
    }
}

struct TeamFamilyRow: View {
    @EnvironmentObject private var coordinator: SyncCoordinator
    let group: FontFamilyGroup
    let team: TeamSummary
    var client: String?
    var indent: CGFloat = 0
    @Binding var isExpanded: Bool

    var body: some View {
        HStack(spacing: 6) {
            KDisclosureButton(isExpanded: $isExpanded)
            VStack(alignment: .leading, spacing: 1) {
                FontTitle(text: group.name, font: FontPreview.representative(of: group.fonts), fallback: .bodyMedium)
                Text(L10n.t("\(group.fonts.count) stijlen", "\(group.fonts.count) styles"))
                    .kText(.caption, KColor.inkMuted)
            }
            Spacer(minLength: 4)
            TeamRowActions(keys: group.fonts.map(\.key), name: group.name, team: team, client: client)
        }
        .padding(.leading, indent)
        .kRow()
        .onTapGesture { withAnimation(.easeOut(duration: 0.15)) { isExpanded.toggle() } }
        .contextMenu { ExportMenuItems(keys: group.fonts.map(\.key), name: group.name) }
    }
}

struct TeamFontRow: View {
    @EnvironmentObject private var coordinator: SyncCoordinator
    let font: FontSummary
    let team: TeamSummary
    let title: String
    var client: String?
    var indent: CGFloat = 0
    var inFamily = false

    var body: some View {
        HStack(spacing: 6) {
            VStack(alignment: .leading, spacing: 1) {
                FontTitle(text: title, font: font, fallback: inFamily ? .body : .bodyMedium)
                Text(details)
                    .kText(.caption, KColor.inkMuted)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            TeamRowActions(keys: [font.key], name: font.displayName, team: team, client: client)
        }
        .padding(.leading, indent + (inFamily ? 40 : 26))
        .kRow()
        .opacity(font.excluded ? 0.6 : 1)
        .contextMenu { ExportMenuItems(keys: [font.key], name: font.displayName) }
    }

    private var details: String {
        var parts: [String] = []
        if !font.versionString.isEmpty { parts.append(font.versionString) }
        if font.excluded { parts.append(L10n.t("niet syncen op deze Mac", "not synced on this Mac")) }
        if font.inPersonal { parts.append(L10n.t("ook persoonlijk", "also personal")) }
        return parts.joined(separator: " · ")
    }
}

/// Knopjes in een teamregel: exporteren, klant kiezen, uit het team halen.
struct TeamRowActions: View {
    @EnvironmentObject private var coordinator: SyncCoordinator
    let keys: [String]
    let name: String
    let team: TeamSummary
    let client: String?

    var body: some View {
        HStack(spacing: 0) {
            KIconMenu(systemImage: "square.and.arrow.up", help: L10n.t("Exporteren", "Export")) {
                ExportMenuItems(keys: keys, name: name)
            }
            if team.canWrite && team.available {
                KIconMenu(systemImage: "folder", help: L10n.t("Klant", "Client")) {
                    ClientMenuItems(keys: keys, team: team, current: client)
                }
                RemoveButton {
                    coordinator.remove(keys, from: team, displayName: name)
                }
            }
        }
    }
}

/// Stille knop met alleen een pictogram (ghost, 32 px).
struct RemoveButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "minus")
                .font(.system(size: 12, weight: .semibold))
        }
        .buttonStyle(.kinsmen(.ghost, .sm, iconOnly: true))
        .help(L10n.t("Haal uit het team", "Remove from the team"))
    }
}
#endif
