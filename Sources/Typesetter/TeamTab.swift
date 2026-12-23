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
            VStack(alignment: .leading, spacing: 8) {
                if teams.count > 1 {
                    let picker = Picker(L10n.t("Team", "Team"), selection: Binding(get: { team.teamID }, set: { selected = $0 })) {
                        ForEach(teams) { Text($0.name).tag($0.teamID) }
                    }
                    .labelsHidden()
                    if teams.count <= 3 { picker.pickerStyle(.segmented) } else { picker.pickerStyle(.menu) }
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
        VStack(alignment: .leading, spacing: 12) {
            Text(L10n.t("Deel fonts met je team", "Share fonts with your team"))
                .font(.headline)
            Text(L10n.t("Een teambibliotheek is een gedeelde map in iCloud Drive. Fonts die je erin zet, komen vanzelf bij iedereen in het team.",
                        "A team library is a shared folder in iCloud Drive. Fonts you put in it reach everyone on the team automatically."))
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            VStack(alignment: .leading, spacing: 8) {
                step(1, L10n.t("Maak hieronder een nieuwe, lege map, bijvoorbeeld in iCloud Drive/Typesetter, en geef het team een naam.",
                               "Create a new, empty folder below, for example in iCloud Drive/Typesetter, and name the team."))
                step(2, L10n.t("Deel die map in de Finder met je collega's: rechtsklik → Deel. Kies of ze mogen wijzigen of alleen kijken.",
                               "Share that folder with your colleagues in Finder: right-click → Share. Choose whether they can make changes or only view."))
                step(3, L10n.t("Collega's installeren Typesetter en kiezen hier dezelfde map.",
                               "Colleagues install Typesetter and choose the same folder here."))
            }

            Button(L10n.t("Kies teammap…", "Choose team folder…")) { coordinator.chooseTeamFolder() }
                .buttonStyle(.borderedProminent)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func step(_ n: Int, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text("\(n)")
                .font(.caption.bold())
                .frame(width: 18, height: 18)
                .background(.quaternary, in: Circle())
            Text(text)
                .font(.callout)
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
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(team.name).font(.headline)
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
                Spacer()
                Menu {
                    Button(L10n.t("Toon map in Finder", "Show folder in Finder")) { coordinator.revealTeam(team) }
                    Button(L10n.t("Nog een team toevoegen…", "Add another team…")) { coordinator.chooseTeamFolder() }
                    Divider()
                    Button(L10n.t("Verlaat team…", "Leave team…"), role: .destructive) { coordinator.leaveTeam(team) }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
            }

            if !team.available {
                Callout(systemImage: "folder.badge.questionmark",
                        text: L10n.t("De teammap is niet bereikbaar. Is hij nog met je gedeeld? Je teamfonts blijven gewoon staan.",
                                     "The team folder can't be reached. Is it still shared with you? Your team fonts stay installed.")) {
                    EmptyView()
                }
            } else if team.canWrite {
                dropZone
            }

            if team.fonts.count > 8 {
                TextField(L10n.t("Zoeken in team", "Search team"), text: $search)
                    .textFieldStyle(.roundedBorder)
            }

            if groups.isEmpty {
                ContentUnavailableView(L10n.t("Nog geen teamfonts", "No team fonts yet"), systemImage: "person.2",
                                       description: Text(team.canWrite
                                                         ? L10n.t("Sleep fonts hierboven in het vak, of klik onder Fonts met rechts op een font.",
                                                                  "Drag fonts into the box above, or right-click a font under Fonts.")
                                                         : L10n.t("Zodra iemand iets deelt, verschijnt het hier.",
                                                                  "Once someone shares something, it shows up here.")))
                    .frame(maxHeight: .infinity)
            } else {
                List {
                    ForEach(groups) { group in
                        if group.fonts.count == 1, let only = group.fonts.first {
                            TeamFontRow(font: only, team: team, title: only.displayName)
                        } else {
                            DisclosureGroup(isExpanded: isExpanded(group.name)) {
                                ForEach(group.fonts) { font in
                                    TeamFontRow(font: font, team: team, title: font.displayName)
                                }
                            } label: {
                                TeamFamilyRow(group: group, team: team)
                            }
                        }
                    }
                }
                .listStyle(.plain)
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
        HStack(spacing: 8) {
            Image(systemName: "square.and.arrow.down")
            Text(L10n.t("Sleep fontbestanden of mappen hierheen om ze met \(team.name) te delen",
                        "Drop font files or folders here to share them with \(team.name)"))
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(dropTargeted ? Color.accentColor : .secondary)
        .frame(maxWidth: .infinity)
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .strokeBorder(style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                .foregroundStyle(dropTargeted ? Color.accentColor : Color.secondary.opacity(0.5))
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

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 1) {
                Text(group.name).fontWeight(.medium).lineLimit(1)
                Text(L10n.t("\(group.fonts.count) stijlen", "\(group.fonts.count) styles"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if team.canWrite {
                RemoveButton {
                    coordinator.remove(group.fonts.map(\.key), from: team, displayName: group.name)
                }
            }
        }
    }
}

struct TeamFontRow: View {
    @EnvironmentObject private var coordinator: SyncCoordinator
    let font: FontSummary
    let team: TeamSummary
    let title: String

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 1) {
                Text(title).lineLimit(1)
                Text(details)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            if team.canWrite {
                RemoveButton {
                    coordinator.remove([font.key], from: team, displayName: font.displayName)
                }
            }
        }
        .opacity(font.excluded ? 0.6 : 1)
    }

    private var details: String {
        var parts: [String] = []
        if !font.versionString.isEmpty { parts.append(font.versionString) }
        if font.excluded { parts.append(L10n.t("niet syncen op deze Mac", "not synced on this Mac")) }
        if font.inPersonal { parts.append(L10n.t("ook persoonlijk", "also personal")) }
        return parts.joined(separator: " · ")
    }
}

struct RemoveButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "minus.circle")
        }
        .buttonStyle(.borderless)
        .foregroundStyle(.secondary)
        .help(L10n.t("Haal uit het team", "Remove from the team"))
    }
}
#endif
