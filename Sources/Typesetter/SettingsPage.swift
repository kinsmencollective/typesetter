#if os(macOS)
import AppKit
import SwiftUI
import TypesetterCore

// Instellingen (richting J): bovenaan drie kaarten met hoe het ervoor staat (sync, versie, deze Mac),
// daaronder dezelfde indeling als de fonts: links de onderwerpen, rechts het paneel met de knoppen.

/// De onderwerpen links.
enum SettingsTopic: String, CaseIterable, Identifiable {
    case looks, sync, macs, updates, folders
    var id: String { rawValue }

    var title: String {
        switch self {
        case .looks: return L10n.t("Weergave", "Looks")
        case .sync: return L10n.t("Sync", "Sync")
        case .macs: return L10n.t("Je Macs", "Your Macs")
        case .updates: return L10n.t("Updates", "Updates")
        case .folders: return L10n.t("Mappen", "Folders")
        }
    }

    var subtitle: String {
        switch self {
        case .looks: return L10n.t("Licht of donker, en hoe de namen eruitzien.", "Light or dark, and how names look.")
        case .sync: return L10n.t("Hoe je fonts tussen je Macs reizen.", "How your fonts travel between your Macs.")
        case .macs: return L10n.t("Wie bepaalt wat er op je Macs staat.", "Who decides what's on your Macs.")
        case .updates: return L10n.t("Nieuwe versies van Typesetter.", "New versions of Typesetter.")
        case .folders: return L10n.t("Waar Typesetter dingen bewaart.", "Where Typesetter keeps things.")
        }
    }
}

extension Updater {
    /// Eén regel over de updates.
    var statusText: String {
        switch state {
        case .idle: return autoCheck ? L10n.t("Zoekt zelf elke dag naar updates.", "Checks for updates every day.")
                                     : L10n.t("Zoek zelf naar updates.", "Check for updates yourself.")
        case .checking: return L10n.t("Zoeken…", "Checking…")
        case .upToDate: return L10n.t("Je hebt de nieuwste versie.", "You're up to date.")
        case .available: return L10n.t("Versie \(available?.version ?? "") staat klaar.", "Version \(available?.version ?? "") is available.")
        case .downloading: return L10n.t("Downloaden…", "Downloading…")
        case .installing: return L10n.t("Installeren; Typesetter start zo opnieuw.", "Installing; Typesetter will restart.")
        case .failed(let text): return text
        }
    }

    var isBusy: Bool { state == .checking || state == .downloading || state == .installing }
}

struct SettingsPage: View {
    @EnvironmentObject private var coordinator: SyncCoordinator
    @EnvironmentObject private var catalog: FontCatalog
    @EnvironmentObject private var updater: Updater
    @AppStorage("showFontPreviews") private var showPreviews = true
    @AppStorage(AppAppearance.key) private var appearance = AppAppearance.system.rawValue
    @State private var topic: SettingsTopic = SettingsTopic(rawValue: ProcessInfo.processInfo.environment["TYPESETTER_SETTINGS_TOPIC"] ?? "") ?? .sync

    var body: some View {
        GeometryReader { outer in
            let inner = max(0, outer.size.width - 56)
            let wide = inner >= 700
            let panelWidth: CGFloat = inner >= 1040 ? 380 : 330
            Group {
                if wide {
                    VStack(alignment: .leading, spacing: 0) {
                        header.padding(.bottom, 18)
                        tiles(stacked: false).padding(.bottom, 20)
                        HStack(alignment: .top, spacing: 0) {
                            ScrollView { topicList.padding(.trailing, 24) }
                                .scrollIndicators(.never)
                                .frame(width: max(0, inner - panelWidth - 1))
                            Rectangle().fill(KColor.line).frame(width: 1)
                            ScrollView { panel.padding(.leading, 26).padding(.bottom, 20) }
                                .scrollIndicators(.never)
                                .frame(width: panelWidth)
                        }
                        .frame(maxHeight: .infinity, alignment: .top)
                    }
                } else {
                    // Smal: alles onder elkaar, het paneel onder de onderwerpen.
                    ScrollView {
                        VStack(alignment: .leading, spacing: 0) {
                            header.padding(.bottom, 18)
                            tiles(stacked: inner < 540).padding(.bottom, 20)
                            topicList.padding(.bottom, 24)
                            panel.padding(.bottom, 24)
                        }
                    }
                    .scrollIndicators(.never)
                }
            }
            .frame(width: inner, alignment: .topLeading)
            .padding(.horizontal, 28)
            .padding(.top, 22)
            .frame(width: outer.size.width, height: outer.size.height, alignment: .topLeading)
        }
    }

    // MARK: Kop en kaarten

    private var header: some View {
        HStack(alignment: .center, spacing: 12) {
            Text(L10n.t("Instellingen", "Settings"))
                .font(KFont.display(26, weight: 600))
                .tracking(-0.6)
                .foregroundStyle(KColor.ink)
                .lineLimit(1)
            Spacer(minLength: 12)
            Button(L10n.t("Stop Typesetter", "Quit Typesetter")) { NSApplication.shared.terminate(nil) }
                .buttonStyle(.kinsmen(.outline, .sm))
                .help(L10n.t("Stopt de app en de sync, ook in de menubalk.", "Quits the app and syncing, also in the menu bar."))
        }
        .frame(height: 36)
    }

    @ViewBuilder
    private func tiles(stacked: Bool) -> some View {
        let layout = stacked ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout(alignment: .top, spacing: 14))
        layout {
            syncTile
            versionTile
            macTile
        }
        // Even hoog als de inhoud, niet uitgerekt over de pagina.
        .fixedSize(horizontal: false, vertical: true)
    }

    private var otherMacs: [String] {
        (coordinator.report?.deviceNames ?? []).filter { $0 != coordinator.deviceName }
    }

    private var syncTile: some View {
        let bad = coordinator.statusIsBad
        let busy = coordinator.phase == .syncing
        let value = bad ? L10n.t("Let op", "Attention")
            : coordinator.paused ? L10n.t("Gepauzeerd", "Paused")
            : busy ? L10n.t("Bezig…", "Syncing…")
            : coordinator.phase == .idle ? L10n.t("In sync", "In sync") : L10n.t("Even wachten", "One moment")
        var detail = coordinator.statusText
        if !bad, !coordinator.paused, !otherMacs.isEmpty {
            detail = L10n.t("Met \(L10n.list(otherMacs)). ", "With \(L10n.list(otherMacs)). ") + detail
        }
        return SettingsTile(label: L10n.t("Sync", "Sync"), detail: detail, isOn: topic == .sync, select: { topic = .sync }) {
            HStack(spacing: 8) {
                Circle()
                    .fill(bad ? KColor.danger : coordinator.paused || busy ? KColor.inkMuted : KColor.successInk)
                    .frame(width: 10, height: 10)
                Text(value)
            }
        } actions: {
            // Past "Sync nu" niet, dan alleen het pictogram.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    syncNowButton(iconOnly: false)
                    pauseButton
                }
                HStack(spacing: 8) {
                    syncNowButton(iconOnly: true)
                    pauseButton
                }
            }
        }
    }

    private func syncNowButton(iconOnly: Bool) -> some View {
        Button {
            coordinator.syncNow(manual: true)
            catalog.reload()
        } label: {
            if iconOnly {
                Image(systemName: "arrow.triangle.2.circlepath")
            } else {
                Label(L10n.t("Sync nu", "Sync now"), systemImage: "arrow.triangle.2.circlepath")
            }
        }
        .buttonStyle(.kinsmen(.outline, .sm, iconOnly: iconOnly))
        .fixedSize()
        .help(L10n.t("Sync nu", "Sync now"))
        .disabled(coordinator.phase == .noICloud || coordinator.paused)
    }

    private var pauseButton: some View {
        Button(coordinator.paused ? L10n.t("Hervat", "Resume") : L10n.t("Pauzeer", "Pause")) { coordinator.paused.toggle() }
            .buttonStyle(.kinsmen(.outline, .sm))
            .fixedSize()
    }

    private var versionTile: some View {
        SettingsTile(label: L10n.t("Versie", "Version"), detail: updater.statusText, isOn: topic == .updates, select: { topic = .updates }) {
            Text(updater.currentVersion)
        } actions: {
            if updater.state == .available {
                Button(L10n.t("Installeer en herstart", "Install and restart")) { Task { await updater.install() } }
                    .buttonStyle(.kinsmen(.primary, .sm))
            } else if updater.isBusy {
                ProgressView().controlSize(.small).frame(height: 32)
            } else {
                Button(L10n.t("Zoek nu", "Check now")) { Task { await updater.check(manual: true) } }
                    .buttonStyle(.kinsmen(.outline, .sm))
            }
        }
    }

    private var macTile: some View {
        SettingsTile(label: L10n.t("Deze Mac", "This Mac"), detail: modeSummary, isOn: topic == .macs, select: { topic = .macs }) {
            Text(coordinator.deviceName)
        } actions: {
            KLabelMenu(help: L10n.t("Open een map in de Finder", "Open a folder in the Finder")) {
                HStack(spacing: 6) {
                    Image(systemName: "folder").font(.system(size: 12, weight: .medium))
                    Text(L10n.t("Mappen", "Folders"))
                    Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold))
                }
                .font(KFont.body(13, weight: 500))
                .foregroundStyle(KColor.ink)
                .padding(.horizontal, 14)
                .frame(height: 32)
                .background(Capsule().fill(KColor.card))
                .overlay(Capsule().strokeBorder(KColor.line, lineWidth: 1))
                .contentShape(Capsule())
            } content: {
                KMenuButton(L10n.t("Je Fonts-map", "Your Fonts folder")) { openFontsFolder() }
                KMenuButton(L10n.t("Bibliotheek", "Library")) { coordinator.revealLibrary() }
                KMenuButton(L10n.t("Logboek", "Log")) { coordinator.revealLog() }
            }
        }
    }

    private var modeSummary: String {
        if coordinator.isPrimary { return L10n.t("De hoofd-Mac: je andere Macs volgen deze.", "The main Mac: your other Macs follow this one.") }
        if coordinator.isFollower {
            return L10n.t("Volgt \(coordinator.mode?.primaryName ?? "de hoofd-Mac").", "Follows \(coordinator.mode?.primaryName ?? "the main Mac").")
        }
        return L10n.t("Voegt samen met je andere Macs.", "Merges with your other Macs.")
    }

    // MARK: Onderwerpen

    private var topicList: some View {
        VStack(spacing: 0) {
            ForEach(SettingsTopic.allCases) { item in
                TopicRow(title: item.title, summary: summary(item), isOn: topic == item) { topic = item }
            }
        }
    }

    private func summary(_ item: SettingsTopic) -> String {
        switch item {
        case .looks:
            let mode: String
            switch AppAppearance(rawValue: appearance) ?? .system {
            case .system: mode = L10n.t("Zoals macOS", "Same as macOS")
            case .light: mode = L10n.t("Licht", "Light")
            case .dark: mode = L10n.t("Donker", "Dark")
            }
            return mode + " · " + (showPreviews ? L10n.t("namen in hun eigen letter", "names in their own font")
                                                : L10n.t("namen in gewone letter", "names in plain type"))
        case .sync:
            var parts = [coordinator.paused ? L10n.t("Gepauzeerd", "Paused") : L10n.t("Aan", "On")]
            if coordinator.launchAtLogin { parts.append(L10n.t("start bij inloggen", "opens at login")) }
            parts.append(coordinator.notificationsEnabled ? L10n.t("meldingen aan", "notifications on") : L10n.t("geen meldingen", "no notifications"))
            return parts.joined(separator: " · ")
        case .macs:
            let count = max(1, coordinator.report?.deviceNames.count ?? 1)
            let mode = coordinator.isPrimary ? L10n.t("Hoofd-Mac", "Main Mac")
                : coordinator.isFollower ? L10n.t("Volgt \(coordinator.mode?.primaryName ?? "?")", "Follows \(coordinator.mode?.primaryName ?? "?")")
                : L10n.t("Samenvoegen", "Merge")
            return mode + " · " + (count == 1 ? L10n.t("1 Mac", "1 Mac") : L10n.t("\(count) Macs", "\(count) Macs"))
        case .updates:
            return updater.currentVersion + " · " + (updater.autoCheck ? L10n.t("zoekt zelf naar updates", "checks automatically")
                                                                       : L10n.t("zelf zoeken", "check by hand"))
        case .folders:
            return L10n.t("Fonts-map, bibliotheek en logboek", "Fonts folder, library and log")
        }
    }

    // MARK: Paneel

    private var panel: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(topic.title)
                .font(KFont.display(22, weight: 600))
                .tracking(-0.4)
                .foregroundStyle(KColor.ink)
            Text(topic.subtitle)
                .kText(.small, KColor.inkMuted)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.bottom, 8)
            switch topic {
            case .looks: looksPanel
            case .sync: syncPanel
            case .macs: macsPanel
            case .updates: updatesPanel
            case .folders: foldersPanel
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .id(topic)
    }

    @ViewBuilder
    private var looksPanel: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(L10n.t("Licht of donker", "Light or dark")).kText(.bodyMedium)
            KSegmented(selection: Binding(get: { appearance }, set: { value in
                appearance = value
                AppAppearance.apply(AppAppearance(rawValue: value))
            }), options: [
                (AppAppearance.system.rawValue, L10n.t("Zoals macOS", "Same as macOS")),
                (AppAppearance.light.rawValue, L10n.t("Licht", "Light")),
                (AppAppearance.dark.rawValue, L10n.t("Donker", "Dark")),
            ], height: 34, icons: ["circle.lefthalf.filled", "sun.max", "moon"])
        }
        .padding(.vertical, 13)
        .overlay(alignment: .bottom) { Rectangle().fill(KColor.line).frame(height: 1) }
        SettingRow(title: L10n.t("Namen tonen in het font zelf", "Show names in the font itself"),
                   detail: L10n.t("In de lijst staat elke naam in zijn eigen letter.", "In the list every name is shown in its own font."),
                   last: true) { KSwitch(isOn: $showPreviews) }
    }

    @ViewBuilder
    private var syncPanel: some View {
        SettingRow(title: L10n.t("Sync pauzeren", "Pause syncing"),
                   detail: L10n.t("Er gaat niets naar je andere Macs en er komt niets binnen tot je dit weer uitzet.",
                                  "Nothing goes to or comes from your other Macs until you turn this off.")) {
            KSwitch(isOn: $coordinator.paused)
        }
        SettingRow(title: L10n.t("Starten bij inloggen", "Open at login"),
                   detail: LoginItem.isAvailable
                    ? L10n.t("Typesetter start in de menubalk; het venster blijft dicht.", "Typesetter starts in the menu bar; the window stays closed.")
                    : L10n.t("Werkt alleen als Typesetter als app is gebouwd.", "Only works when Typesetter is built as an app.")) {
            KSwitch(isOn: Binding(get: { coordinator.launchAtLogin }, set: { coordinator.setLaunchAtLogin($0) }))
                .disabled(!LoginItem.isAvailable)
        }
        SettingRow(title: L10n.t("Meldingen", "Notifications"),
                   detail: L10n.t("Als er fonts van een andere Mac binnenkomen of verdwijnen.", "When fonts arrive from another Mac or disappear."),
                   last: true) {
            KSwitch(isOn: $coordinator.notificationsEnabled)
        }
    }

    @ViewBuilder
    private var macsPanel: some View {
        SyncModeView()
            .padding(.vertical, 13)
            .overlay(alignment: .bottom) { Rectangle().fill(KColor.line).frame(height: 1) }
        SettingRow(title: L10n.t("Deze Mac", "This Mac"), detail: nil, last: otherMacs.isEmpty) {
            Text(coordinator.deviceName).kText(.small, KColor.inkMuted)
                .lineLimit(1)
                .truncationMode(.middle)
                .help(coordinator.deviceName)
        }
        if !otherMacs.isEmpty {
            SettingRow(title: L10n.t("Andere Macs", "Other Macs"), detail: nil, last: true) {
                Text(otherMacs.joined(separator: ", ")).kText(.small, KColor.inkMuted)
                    .multilineTextAlignment(.trailing)
                    .lineLimit(2)
            }
        }
    }

    @ViewBuilder
    private var updatesPanel: some View {
        SettingRow(title: L10n.t("Versie \(updater.currentVersion)", "Version \(updater.currentVersion)"), detail: updater.statusText) {
            if updater.state == .available {
                Button(L10n.t("Installeer", "Install")) { Task { await updater.install() } }
                    .buttonStyle(.kinsmen(.primary, .sm))
            } else if updater.isBusy {
                ProgressView().controlSize(.small)
            } else {
                Button(L10n.t("Zoek nu", "Check now")) { Task { await updater.check(manual: true) } }
                    .buttonStyle(.kinsmen(.outline, .sm))
            }
        }
        SettingRow(title: L10n.t("Automatisch zoeken", "Check automatically"),
                   detail: L10n.t("Typesetter kijkt elke dag of er een nieuwe versie is.", "Typesetter checks every day for a new version."),
                   last: true) {
            KSwitch(isOn: $updater.autoCheck)
        }
    }

    @ViewBuilder
    private var foldersPanel: some View {
        SettingRow(title: L10n.t("Je Fonts-map", "Your Fonts folder"), detail: "~/Library/Fonts") {
            finderButton { openFontsFolder() }
        }
        SettingRow(title: L10n.t("Bibliotheek", "Library"),
                   detail: L10n.t("In iCloud Drive; hier staan de fonts voor je andere Macs.", "In iCloud Drive; this is where fonts for your other Macs live.")) {
            finderButton { coordinator.revealLibrary() }
        }
        SettingRow(title: L10n.t("Logboek", "Log"),
                   detail: L10n.t("Wat Typesetter deed, handig als er iets misgaat.", "What Typesetter did; handy if something goes wrong."),
                   last: true) {
            finderButton { coordinator.revealLog() }
        }
    }

    private func finderButton(_ action: @escaping () -> Void) -> some View {
        Button(L10n.t("Toon", "Show"), action: action)
            .buttonStyle(.kinsmen(.outline, .sm))
            .help(L10n.t("Toon in Finder", "Show in Finder"))
    }

    private func openFontsFolder() {
        NSWorkspace.shared.open(URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Fonts"))
    }
}

/// Een kaart bovenaan: wat het is, de stand groot, een regel uitleg en een paar knoppen.
/// Klik op de kaart om het onderwerp eronder te openen.
struct SettingsTile<Value: View, Actions: View>: View {
    let label: String
    let detail: String
    let isOn: Bool
    let select: () -> Void
    @ViewBuilder let value: () -> Value
    @ViewBuilder let actions: () -> Actions
    @State private var hovering = false

    init(label: String, detail: String, isOn: Bool, select: @escaping () -> Void,
         @ViewBuilder value: @escaping () -> Value, @ViewBuilder actions: @escaping () -> Actions) {
        self.label = label
        self.detail = detail
        self.isOn = isOn
        self.select = select
        self.value = value
        self.actions = actions
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(label).font(KFont.body(12.5, weight: 500)).foregroundStyle(KColor.inkMuted)
            value()
                .font(KFont.display(22, weight: 600))
                .tracking(-0.5)
                .foregroundStyle(KColor.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .padding(.top, 4)
            Text(detail)
                .kText(.caption, KColor.inkMuted)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 3)
            Spacer(minLength: 10)
            HStack(spacing: 8) { actions() }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 16)
        .frame(maxWidth: .infinity, minHeight: 150, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(KColor.card))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
            .strokeBorder(isOn ? KColor.ink : hovering ? KColor.ink.opacity(0.25) : KColor.line, lineWidth: isOn ? 1.5 : 1))
        .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .onTapGesture(perform: select)
        .onHover { hovering = $0 }
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// Een onderwerp links: de naam groot, eronder in één regel hoe het nu staat.
struct TopicRow: View {
    let title: String
    let summary: String
    let isOn: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(KFont.display(19, weight: isOn ? 600 : 500))
                        .tracking(-0.3)
                        .foregroundStyle(KColor.ink)
                    Text(summary).kText(.small, KColor.inkMuted).lineLimit(1)
                }
                Spacer(minLength: 8)
                Image(systemName: "chevron.right").font(.system(size: 12, weight: .medium)).foregroundStyle(KColor.inkMuted)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .background {
                if isOn { RoundedRectangle(cornerRadius: 14, style: .continuous).fill(KColor.raise) }
                else if hovering { RoundedRectangle(cornerRadius: 14, style: .continuous).fill(KColor.hover.opacity(0.6)) }
            }
            .overlay(alignment: .bottom) {
                if !isOn { Rectangle().fill(KColor.line).frame(height: 1).padding(.horizontal, 14) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// Een regel in het paneel: naam, een regel uitleg, en rechts de knop of schakelaar.
struct SettingRow<Control: View>: View {
    let title: String
    let detail: String?
    var last = false
    @ViewBuilder let control: () -> Control

    init(title: String, detail: String?, last: Bool = false, @ViewBuilder control: @escaping () -> Control) {
        self.title = title
        self.detail = detail
        self.last = last
        self.control = control
    }

    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).kText(.bodyMedium)
                if let detail {
                    Text(detail).kText(.caption, KColor.inkMuted).fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 8)
            control()
        }
        .padding(.vertical, 13)
        .overlay(alignment: .bottom) {
            if !last { Rectangle().fill(KColor.line).frame(height: 1) }
        }
    }
}
#endif
