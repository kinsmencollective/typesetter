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
    @State private var expanded: Set<String> = []
    @State private var dropTargeted = false

    private var groups: [FontFamilyGroup] {
        guard !search.isEmpty else { return FontFamilyGroup.group(team.fonts) }
        return FontFamilyGroup.group(team.fonts.filter {
            $0.displayName.localizedCaseInsensitiveContains(search) || $0.family.localizedCaseInsensitiveContains(search)
        })
    }

    var body: some View {
        let groups = self.groups
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(team.name).kText(.heading)
                    Text(subtitle)
                        .kText(.small, KColor.inkMuted)
                        .lineLimit(2)
                }
                Spacer()
                Menu {
                    Button(L10n.t("Toon map in Finder", "Show folder in Finder")) { coordinator.revealTeam(team) }
                        .disabled(!team.available)
                    Button(L10n.t("Kies map opnieuw…", "Choose folder again…")) { coordinator.relocateTeam(team) }
                    Button(L10n.t("Nog een team toevoegen…", "Add another team…")) { coordinator.chooseTeamFolder() }
                    Divider()
                    Button(L10n.t("Verlaat team…", "Leave team…"), role: .destructive) { coordinator.leaveTeam(team) }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(KColor.ink)
                        .frame(width: 32, height: 32)
                        .background(Circle().fill(KColor.card))
                        .overlay(Circle().strokeBorder(KColor.line, lineWidth: 1))
                        .contentShape(Circle())
                }
                .menuStyle(.button)
                .buttonStyle(.plain)
                .menuIndicator(.hidden)
                .fixedSize()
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

            if team.fonts.count > 8 {
                KSearchField(placeholder: L10n.t("Zoeken in team", "Search team"), text: $search)
            }

            if groups.isEmpty {
                KEmptyState(systemImage: "person.2",
                            title: L10n.t("Nog geen teamfonts", "No team fonts yet"),
                            text: team.canWrite
                                ? L10n.t("Sleep fonts hierboven in het vak, of klik onder Fonts met rechts op een font.",
                                         "Drag fonts into the box above, or right-click a font under Fonts.")
                                : L10n.t("Zodra iemand iets deelt, verschijnt het hier.",
                                         "Once someone shares something, it shows up here."))
            } else {
                KCard(padding: 4) {
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 0) {
                            ForEach(groups) { group in
                                if group.fonts.count == 1, let only = group.fonts.first {
                                    TeamFontRow(font: only, team: team, title: only.displayName)
                                } else {
                                    TeamFamilyRow(group: group, team: team, isExpanded: isExpanded(group.name))
                                    if isExpanded(group.name).wrappedValue {
                                        ForEach(group.fonts) { font in
                                            TeamFontRow(font: font, team: team, title: font.displayName, inFamily: true)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
                .frame(maxHeight: .infinity)
            }
        }
        .onAppear { expanded = coordinator.initiallyExpandedFamilies }
    }

    private func isExpanded(_ family: String) -> Binding<Bool> {
        Binding(get: { !search.isEmpty || expanded.contains(family) },
                set: { open in
                    if open { expanded.insert(family) } else { expanded.remove(family) }
                })
    }

    private var subtitle: String {
        var parts = [L10n.fonts(team.fonts.count)]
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
            Text(L10n.t("Sleep fontbestanden of mappen hierheen om ze met \(team.name) te delen",
                        "Drop font files or folders here to share them with \(team.name)"))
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
        .dropDestination(for: URL.self) { urls, _ in
            coordinator.shareFiles(urls, with: team)
            return true
        } isTargeted: { targeted in
            dropTargeted = targeted
        }
    }
}

struct TeamFamilyRow: View {
    @EnvironmentObject private var coordinator: SyncCoordinator
    let group: FontFamilyGroup
    let team: TeamSummary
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
            KIconMenu(systemImage: "square.and.arrow.up", help: L10n.t("Exporteren", "Export")) {
                ExportMenuItems(keys: group.fonts.map(\.key), name: group.name)
            }
            if team.canWrite {
                RemoveButton {
                    coordinator.remove(group.fonts.map(\.key), from: team, displayName: group.name)
                }
            }
        }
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
            KIconMenu(systemImage: "square.and.arrow.up", help: L10n.t("Exporteren", "Export")) {
                ExportMenuItems(keys: [font.key], name: font.displayName)
            }
            if team.canWrite {
                RemoveButton {
                    coordinator.remove([font.key], from: team, displayName: font.displayName)
                }
            }
        }
        .padding(.leading, inFamily ? 40 : 26)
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
