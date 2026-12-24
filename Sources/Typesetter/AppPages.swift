#if os(macOS)
import AppKit
import SwiftUI
import TypesetterCore

/// Wat er in de kaart van het grote venster staat.
enum AppPage: Hashable {
    /// De bibliotheek met fonts (bron, klant, collectie, uitgezet, problemen: zie `CatalogFilter`).
    case library
    /// Een team beheren: klanten, fonts toevoegen, verlaten.
    case team(String)
    /// Nog geen team: uitleg en een team toevoegen.
    case addTeam
    case settings
    case trash
}

extension SyncCoordinator {
    /// Eén regel over hoe de sync ervoor staat.
    var statusText: String {
        switch phase {
        case .starting: return L10n.t("Bezig met opstarten…", "Starting…")
        case .noICloud: return L10n.t("iCloud Drive staat niet aan", "iCloud Drive is off")
        case .awaitingFirstSync: return L10n.t("Wacht op je akkoord voor de eerste sync", "Waiting for you to approve the first sync")
        case .syncing: return L10n.t("Bezig met syncen…", "Syncing…")
        case .failed: return L10n.t("Er ging iets mis", "Something went wrong")
        case .idle:
            if paused { return L10n.t("Sync gepauzeerd", "Sync paused") }
            guard let last = lastSync else { return L10n.t("Klaar", "Ready") }
            var text = L10n.t("Gesynct \(L10n.relative(last))", "Synced \(L10n.relative(last))")
            if let waiting = report?.waiting, !waiting.isEmpty {
                text += L10n.t(" · \(L10n.fonts(waiting.count)) onderweg", " · \(L10n.fonts(waiting.count)) on the way")
            }
            return text
        }
    }

    var statusIsBad: Bool {
        switch phase {
        case .noICloud, .failed: return true
        default: return false
        }
    }
}

/// Meldingen: iCloud uit, eerste sync, fouten, berichten, aandachtspunten. In het grote venster en in de menubalk.
struct SyncBanners: View {
    @EnvironmentObject private var coordinator: SyncCoordinator
    @EnvironmentObject private var updater: Updater
    /// In het grote venster: ook fonts die alleen op deze Mac staan (bij een hoofd-Mac).
    var showLocalOnly = false
    /// Ruimte eronder, alleen als er iets te melden is.
    var bottomPadding: CGFloat = 0

    private var hasContent: Bool {
        if updater.available != nil && [.available, .downloading, .installing].contains(updater.state) { return true }
        switch coordinator.phase {
        case .noICloud, .awaitingFirstSync, .failed: return true
        default: break
        }
        if coordinator.message != nil || !(coordinator.report?.problems ?? []).isEmpty { return true }
        return showLocalOnly && coordinator.isFollower && !coordinator.localOnlyFonts.isEmpty
    }

    var body: some View {
        if hasContent {
            content.padding(.bottom, bottomPadding)
        }
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 10) {
            UpdateBanner()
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
            if showLocalOnly, coordinator.isFollower, !coordinator.localOnlyFonts.isEmpty {
                let count = coordinator.localOnlyFonts.count
                let primary = coordinator.mode?.primaryName ?? L10n.t("de hoofd-Mac", "the main Mac")
                KCallout(tone: .warning, systemImage: "laptopcomputer",
                         text: L10n.t("\(L10n.fonts(count)) alleen op deze Mac, niet op \(primary).",
                                      "\(L10n.fonts(count)) only on this Mac, not on \(primary).")) {
                    Button(L10n.t("Opschonen…", "Clean up…")) { coordinator.removeLocalOnlyFonts() }
                        .buttonStyle(.kinsmen(.outline, .sm))
                }
            }
        }
    }
}

/// Een pagina in de kaart: titel en inhoud, met een prettige leesbreedte.
struct PageCard<Content: View>: View {
    let title: String
    var subtitle: String?
    var maxWidth: CGFloat = 760
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(KFont.display(28, weight: 600))
                    .tracking(-0.6)
                    .foregroundStyle(KColor.ink)
                    .lineLimit(1)
                if let subtitle { Text(subtitle).kText(.small, KColor.inkMuted).lineLimit(2) }
            }
            content
                .frame(maxWidth: maxWidth, maxHeight: .infinity, alignment: .topLeading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

/// Instellingen in het grote venster.
struct SettingsPage: View {
    @EnvironmentObject private var coordinator: SyncCoordinator
    @AppStorage(AppAppearance.key) private var appearance = AppAppearance.system.rawValue

    var body: some View {
        PageCard(title: L10n.t("Instellingen", "Settings"), maxWidth: 640) {
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    KSubheading(L10n.t("Weergave", "Appearance"))
                    KCard {
                        HStack(spacing: 12) {
                            Text(L10n.t("Licht of donker", "Light or dark")).kText(.body)
                            Spacer(minLength: 8)
                            KSegmented(selection: Binding(get: { appearance }, set: { value in
                                appearance = value
                                AppAppearance.apply(AppAppearance(rawValue: value))
                            }), options: [
                                (AppAppearance.system.rawValue, L10n.t("Zoals macOS", "Same as macOS")),
                                (AppAppearance.light.rawValue, L10n.t("Licht", "Light")),
                                (AppAppearance.dark.rawValue, L10n.t("Donker", "Dark")),
                            ], height: 32)
                            .frame(width: 380)
                        }
                    }
                    SettingsTab()
                }
                .padding(.bottom, 8)
            }
            .scrollIndicators(.automatic)
        }
    }
}

struct TeamPage: View {
    @EnvironmentObject private var coordinator: SyncCoordinator
    let teamID: String

    var body: some View {
        if let team = coordinator.teams.first(where: { $0.teamID == teamID }) {
            TeamDetail(team: team)
                .id(team.teamID)
                .frame(maxWidth: 760, maxHeight: .infinity, alignment: .topLeading)
                .frame(maxWidth: .infinity, alignment: .topLeading)
        } else {
            KEmptyState(systemImage: "person.2", title: L10n.t("Team niet gevonden", "Team not found"))
        }
    }
}

struct TrashPage: View {
    var body: some View {
        PageCard(title: L10n.t("Prullenbak", "Trash"),
                 subtitle: L10n.t("Verwijderde en vervangen fonts. Ze blijven hier 30 dagen.",
                                  "Removed and replaced fonts. They stay here for 30 days.")) {
            TrashTab()
        }
    }
}

struct AddTeamPage: View {
    var body: some View {
        NoTeamView()
            .frame(maxWidth: 640, maxHeight: .infinity, alignment: .topLeading)
            .frame(maxWidth: .infinity, alignment: .topLeading)
    }
}
#endif
