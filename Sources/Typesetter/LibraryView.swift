#if os(macOS)
import AppKit
import SwiftUI
import TypesetterCore

/// De donkere rand om het venster, zoals bij KC Plugin Manager: in licht en donker gelijk.
enum KChrome {
    // Donker: zoals KC Plugin Manager. Licht: witte rand om de beige kaart.
    static let background = dynamic(light: 0xFFFFFF, dark: 0x0B0B0C)
    static let raised = dynamic(light: 0xEFEFEA, dark: 0x1F1F22)
    static let raisedHover = dynamic(light: 0xE4E4DE, dark: 0x2C2C30)
    static let line = dynamic(light: 0xD6D6D0, dark: 0x34343A)
    static let text = dynamic(light: 0x0B0B0C, dark: 0xF4F4F1)
    static let muted = dynamic(light: 0x5F5F66, dark: 0xA1A1A6)
    static let warning = Color(nsColor: color(0xFFCB6B))
    static let nsBackground = dynamicNS(light: 0xFFFFFF, dark: 0x0B0B0C)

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

/// Het venster met alle fonts op deze Mac.
@MainActor
final class LibraryWindow: NSObject, NSWindowDelegate {
    static let shared = LibraryWindow()
    private var window: NSWindow?
    let catalog = FontCatalog()

    private weak var coordinator: SyncCoordinator?
    private weak var updater: Updater?

    /// Opnieuw openen met wat er al bekend is (Dock-icoon, app nog eens openen).
    func reopen() {
        guard let coordinator, let updater else { return }
        show(coordinator: coordinator, updater: updater)
    }

    func show(coordinator: SyncCoordinator, updater: Updater) {
        self.coordinator = coordinator
        self.updater = updater
        if window == nil {
            let host = NSHostingView(rootView: LibraryView()
                .environmentObject(coordinator)
                .environmentObject(updater)
                .environmentObject(catalog))
            // De inhoud bepaalt niet hoe groot het venster is: dat doe jij (ook niet bij Alle tekens of Vergelijken).
            host.sizingOptions = []
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1280, height: 820),
                             styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                             backing: .buffered, defer: false)
            w.contentView = host
            w.title = "Typesetter"
            w.titleVisibility = .hidden
            w.titlebarAppearsTransparent = true
            w.backgroundColor = KChrome.nsBackground
            let screen = NSScreen.main?.visibleFrame.size ?? NSSize(width: 1440, height: 900)
            w.setContentSize(NSSize(width: min(1280, screen.width - 40), height: min(820, screen.height - 40)))
            w.minSize = NSSize(width: 980, height: 600)
            w.isReleasedWhenClosed = false
            w.setFrameAutosaveName("TypesetterLibrary2")
            w.delegate = self
            if w.frame.origin == .zero { w.center() }
            window = w
            catalog.reload()
        }
        catalog.update(localFonts: coordinator.localFonts)
        catalog.update(report: coordinator.report)
        // Zolang het venster open is: met icoon in het Dock en in ⌘-Tab.
        NSApp.setActivationPolicy(.regular)
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }

    func windowWillClose(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
    }
}

enum LibraryMode: Hashable { case fonts, compare, glyphs }

struct LibraryView: View {
    @EnvironmentObject private var coordinator: SyncCoordinator
    @EnvironmentObject private var catalog: FontCatalog
    @State private var filter = CatalogFilter()
    @State private var sample = ""
    @State private var size: Double = 32
    @State private var selected: CatalogFont?
    @State private var expanded: Set<String> = []
    @State private var mode: LibraryMode = .fonts
    @State private var compare = CompareList()
    @State private var page: AppPage = .library
    @State private var didApplyEnvironment = false

    var body: some View {
        VStack(spacing: 0) {
            LibraryHeader(search: $filter.search)
                .padding(.horizontal, 28)
                .padding(.top, 40)
                .padding(.bottom, 20)
            HStack(alignment: .top, spacing: 12) {
                LibrarySidebar(filter: $filter, page: $page)
                    .frame(width: 210)
                VStack(spacing: 0) {
                    SyncBanners(showLocalOnly: true, bottomPadding: 12)
                    card
                }
            }
            .padding(.horizontal, 16)
            LibraryFooter()
                .padding(.horizontal, 28)
                .frame(height: 48)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(KChrome.background)
        .ignoresSafeArea()
        .tint(KColor.ink)
        .onChange(of: coordinator.report) {
            catalog.update(localFonts: coordinator.localFonts)
            catalog.update(report: coordinator.report)
        }
        .onChange(of: catalog.fonts) { applyEnvironmentOnce() }
        .onChange(of: filter.search) { if !filter.search.isEmpty { mode = .fonts; page = .library } }
        .onChange(of: filter.scope) { mode = .fonts }
        .onChange(of: catalog.request) { handleRequest() }
        .onAppear { handleRequest() }
    }

    /// Wat de menubalk vraagt: een font, een lijst of een pagina.
    private func handleRequest() {
        guard let request = catalog.request else { return }
        catalog.request = nil
        mode = .fonts
        switch request {
        case .family(let name):
            page = .library
            filter = CatalogFilter()
            filter.search = name
            if let family = CatalogFamily.group(catalog.fonts.filter { $0.family == name }).first {
                selected = family.representative
            }
        case .filter(let value):
            page = .library
            filter = value
        case .page(let value):
            page = value
        }
    }

    // MARK: Kaart

    @ViewBuilder
    private var card: some View {
        switch page {
        case .library where filter.scope == .problems: pageCard { ProblemsView() }
        case .library: fontsCard
        case .team(let id): pageCard { TeamPage(teamID: id) }
        case .addTeam: pageCard { AddTeamPage() }
        case .settings: pageCard { SettingsPage() }
        case .trash: pageCard { TrashPage() }
        }
    }

    private func pageCard<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        content()
            .padding(24)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .background(RoundedRectangle(cornerRadius: 28, style: .continuous).fill(KColor.page))
            .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
    }

    private var fontsCard: some View {
        let families = filter.apply(catalog.fonts)
        return VStack(alignment: .leading, spacing: 18) {
            cardHeader(families)
            switch mode {
            case .fonts:
                if let message = catalog.message {
                    KCallout(tone: .danger, systemImage: "exclamationmark.triangle", text: message) {
                        Button(L10n.t("Oké", "OK")) { catalog.message = nil }.buttonStyle(.kinsmen(.ghost, .sm))
                    }
                }
                toolbar(kinds: true)
                HStack(alignment: .top, spacing: 16) {
                    VStack(spacing: 12) {
                        fontList(families)
                            .frame(maxHeight: .infinity)
                        if !compare.ids.isEmpty { compareBar }
                    }
                    .frame(minWidth: 340, maxWidth: .infinity, maxHeight: .infinity)
                    detail
                        .frame(width: 310)
                        .frame(maxHeight: .infinity)
                }
            case .compare:
                toolbar(kinds: false)
                CompareView(fonts: comparedFonts, sample: sample, size: size,
                            remove: {
                                compare.remove($0.id)
                                if compare.ids.isEmpty { mode = .fonts }
                            },
                            clear: { compare.removeAll(); mode = .fonts },
                            showDetails: { selected = $0; mode = .fonts })
            case .glyphs:
                GlyphView(font: selected, family: selected.map { f in catalog.fonts.filter { $0.family == f.family } } ?? [],
                          selected: $selected)
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(RoundedRectangle(cornerRadius: 28, style: .continuous).fill(KColor.page))
        .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
    }

    /// Onder de lijst, zodra je fonts met + hebt gekozen.
    private var compareBar: some View {
        HStack(spacing: 12) {
            Image(systemName: "square.split.2x1").foregroundStyle(KColor.inkMuted)
            VStack(alignment: .leading, spacing: 1) {
                Text(L10n.t("\(L10n.fonts(compare.ids.count)) gekozen om te vergelijken",
                            "\(L10n.fonts(compare.ids.count)) chosen to compare")).kText(.bodyMedium)
                Text(comparedFonts.map(\.family).joined(separator: ", ")).kText(.caption, KColor.inkMuted).lineLimit(1)
            }
            Spacer(minLength: 8)
            Button(L10n.t("Leegmaken", "Clear")) { compare.removeAll() }
                .buttonStyle(.kinsmen(.ghost, .sm))
            Button(L10n.t("Vergelijk", "Compare")) { mode = .compare }
                .buttonStyle(.kinsmen(.primary, .sm))
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(KColor.card))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(KColor.line, lineWidth: 1))
    }

    @ViewBuilder
    private func cardHeader(_ families: [CatalogFamily]) -> some View {
        if mode == .fonts {
            listHeader(families)
        } else {
            HStack(alignment: .center, spacing: 14) {
                Button { mode = .fonts } label: {
                    Label(L10n.t("Terug", "Back"), systemImage: "chevron.left")
                }
                .buttonStyle(.kinsmen(.outline, .sm))
                .keyboardShortcut(.cancelAction)
                .help(L10n.t("Terug naar de lijst (Esc)", "Back to the list (Esc)"))
                Text(mode == .compare ? L10n.t("Vergelijken", "Compare")
                     : L10n.t("Alle tekens", "All characters") + (selected.map { " · " + $0.family } ?? ""))
                    .font(KFont.display(28, weight: 600))
                    .tracking(-0.6)
                    .foregroundStyle(KColor.ink)
                    .lineLimit(1)
                Spacer(minLength: 12)
            }
            .frame(height: 36)
        }
    }

    private func listHeader(_ families: [CatalogFamily]) -> some View {
        HStack(alignment: .center, spacing: 12) {
            Text(scopeTitle)
                .font(KFont.display(28, weight: 600))
                .tracking(-0.6)
                .foregroundStyle(KColor.ink)
                .lineLimit(1)
                .layoutPriority(1)
            KCountPill(text: countText(families))
            let keys = families.flatMap(\.managedKeys)
            if !keys.isEmpty && filter.scope != .all {
                KIconMenu(systemImage: "power", help: L10n.t("Alles aan- of uitzetten", "Turn all on or off"), bordered: true) {
                    KMenuButton(L10n.t("Zet alles aan (\(L10n.fonts(keys.count)))", "Turn all on (\(L10n.fonts(keys.count)))")) {
                        Task { await catalog.setActive(keys, true, coordinator: coordinator) }
                    }
                    KMenuButton(L10n.t("Zet alles uit (\(L10n.fonts(keys.count)))", "Turn all off (\(L10n.fonts(keys.count)))")) {
                        Task { await catalog.setActive(keys, false, coordinator: coordinator) }
                    }
                    KMenuNote(L10n.t("Uit: weg uit je apps op deze Mac. Blijft in je bibliotheek en op je andere Mac.",
                                     "Off: gone from your apps on this Mac. Stays in your library and on your other Mac."))
                }
            }
            Spacer(minLength: 12)
        }
        .frame(height: 36)
    }

    private var scopeTitle: String {
        switch filter.scope {
        case .all: return L10n.t("Alle fonts", "All fonts")
        case .source(let source): return SourcePill.title(source)
        case .team(let id): return id.map(coordinator.teamName) ?? L10n.t("Team", "Team")
        case .client(let name): return name
        case .collection(let name, _): return name
        case .problems: return L10n.t("Problemen", "Problems")
        case .disabled: return L10n.t("Uitgezet", "Turned off")
        }
    }

    private func countText(_ families: [CatalogFamily]) -> String {
        let fonts = families.reduce(0) { $0 + $1.fonts.count }
        let familyText = families.count == 1 ? L10n.t("1 familie", "1 family") : L10n.t("\(families.count) families", "\(families.count) families")
        return "\(L10n.fonts(fonts)) · \(familyText)"
    }

    // MARK: Werkbalk

    private func toolbar(kinds: Bool) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                HStack(spacing: 8) {
                    Image(systemName: "character.cursor.ibeam").foregroundStyle(KColor.inkMuted)
                    TextField("", text: $sample)
                        .textFieldStyle(.plain)
                        .font(KFont.body(14))
                        .foregroundStyle(KColor.ink)
                        .background(alignment: .leading) {
                            if sample.isEmpty {
                                Text(L10n.t("Typ je eigen voorbeeldtekst", "Type your own sample text"))
                                    .font(KFont.body(14)).foregroundStyle(KColor.inkMuted).lineLimit(1).allowsHitTesting(false)
                            }
                        }
                    if !sample.isEmpty {
                        Button { sample = "" } label: { Image(systemName: "xmark.circle.fill") }
                            .buttonStyle(.plain)
                            .foregroundStyle(KColor.inkMuted)
                    }
                }
                .padding(.horizontal, 16)
                .frame(height: 40)
                .background(Capsule().fill(KColor.card))
                .overlay(Capsule().strokeBorder(KColor.line, lineWidth: 1))
                HStack(spacing: 8) {
                    Image(systemName: "textformat.size").foregroundStyle(KColor.inkMuted)
                    Slider(value: $size, in: 12...120)
                        .frame(width: 120)
                        .controlSize(.small)
                    Text("\(Int(size)) pt").kText(.caption, KColor.inkMuted).monospacedDigit().frame(width: 44, alignment: .trailing)
                }
                .padding(.horizontal, 16)
                .frame(height: 40)
                .background(Capsule().fill(KColor.card))
                .overlay(Capsule().strokeBorder(KColor.line, lineWidth: 1))
                .fixedSize()
            }
            if kinds {
                ScrollView(.horizontal, showsIndicators: false) {
                    KindChips(kind: $filter.kind)
                }
            }
        }
    }

    // MARK: Lijst

    @ViewBuilder
    private func fontList(_ families: [CatalogFamily]) -> some View {
        Group {
            if catalog.fonts.isEmpty && catalog.loading {
                VStack(spacing: 10) {
                    ProgressView().controlSize(.small)
                    Text(L10n.t("Fonts inlezen…", "Reading fonts…")).kText(.small, KColor.inkMuted)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if families.isEmpty {
                KEmptyState(systemImage: "magnifyingglass", title: L10n.t("Niets gevonden", "Nothing found"),
                            text: L10n.t("Probeer een andere zoekterm, soort of bron.", "Try another search, kind or source."))
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(families.enumerated()), id: \.element.id) { index, family in
                            if index > 0 { Rectangle().fill(KColor.line).frame(height: 1) }
                            LibraryFamilyRow(family: family, sample: sample, size: size,
                                             isExpanded: expandedBinding(family.name),
                                             selected: $selected, compare: $compare)
                            if expanded.contains(family.name) && family.fonts.count > 1 {
                                ForEach(family.fonts) { font in
                                    LibraryFontRow(font: font, sample: sample, size: size, selected: $selected, compare: $compare)
                                }
                            }
                        }
                    }
                }
            }
        }
        .background(KColor.card)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(KColor.line, lineWidth: 1))
    }

    @ViewBuilder
    private var detail: some View {
        Group {
            if let selected {
                FontDetailPanel(font: selected, sample: sample,
                                isCompared: compare.contains(selected.id),
                                compareFull: compare.isFull,
                                toggleCompare: { compare.toggle(selected.id) },
                                showCharacters: { mode = .glyphs })
                    .id(selected.id)
            } else {
                KEmptyState(systemImage: "textformat", title: L10n.t("Kies een font", "Choose a font"),
                            text: L10n.t("Klik op een font om alles erover te zien. Met + zet je fonts naast elkaar om te vergelijken.",
                                         "Click a font to see everything about it. Use + to put fonts side by side."))
            }
        }
        .background(KColor.card)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(KColor.line, lineWidth: 1))
    }

    private var comparedFonts: [CatalogFont] {
        compare.ids.compactMap { id in catalog.fonts.first { $0.id == id } }
    }

    private func expandedBinding(_ name: String) -> Binding<Bool> {
        Binding(get: { expanded.contains(name) },
                set: { if $0 { expanded.insert(name) } else { expanded.remove(name) } })
    }

    /// Alleen voor schermafbeeldingen in de automatische test: een font kiezen, fonts vergelijken, een weergave openen.
    private func applyEnvironmentOnce() {
        let env = ProcessInfo.processInfo.environment
        guard !didApplyEnvironment, !catalog.fonts.isEmpty, env["TYPESETTER_LIBRARY"] == "1" else { return }
        didApplyEnvironment = true
        let families = CatalogFamily.group(catalog.fonts)
        if let name = env["TYPESETTER_LIBRARY_SELECT"], let family = families.first(where: { $0.name == name }) {
            selected = family.representative
            expanded.insert(name)
        }
        for name in (env["TYPESETTER_LIBRARY_COMPARE"] ?? "").split(separator: ",") {
            if let family = families.first(where: { $0.name == String(name) }) { compare.toggle(family.representative.id) }
        }
        if let text = env["TYPESETTER_LIBRARY_SAMPLE"] { sample = text }
        switch env["TYPESETTER_LIBRARY_MODE"] {
        case "compare": mode = .compare
        case "glyphs":
            if selected == nil { selected = families.first?.representative }
            mode = .glyphs
        case "problems": filter.scope = .problems
        case "disabled": filter.scope = .disabled
        default: break
        }
        switch env["TYPESETTER_LIBRARY_PAGE"] {
        case "team": page = coordinator.teams.first.map { .team($0.teamID) } ?? .addTeam
        case "settings": page = .settings
        case "trash": page = .trash
        default: break
        }
    }
}

extension View {
    /// Scrollt alleen als de inhoud niet past; anders bovenaan.
    func scrollOnOverflow() -> some View {
        ViewThatFits(in: .vertical) {
            self.frame(maxHeight: .infinity, alignment: .top)
            ScrollView(.vertical, showsIndicators: false) { self }
        }
    }
}

// MARK: - Rand: kop, voet, zijbalk

struct LibraryHeader: View {
    @EnvironmentObject private var catalog: FontCatalog
    @EnvironmentObject private var coordinator: SyncCoordinator
    @Binding var search: String

    var body: some View {
        HStack(spacing: 14) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .interpolation(.high)
                .frame(width: 48, height: 48)
            Text("Typesetter").font(KFont.display(22, weight: 600)).tracking(-0.4).foregroundStyle(KChrome.text)
            Spacer(minLength: 16)
            TimelineView(.periodic(from: .now, by: 30)) { _ in
                Text(coordinator.statusText)
                    .font(KFont.body(13, weight: 500))
                    .foregroundStyle(coordinator.statusIsBad ? KChrome.warning : KChrome.muted)
                    .lineLimit(1)
            }
            .layoutPriority(-1)
            ChromeSearchField(placeholder: L10n.t("Zoek op naam, familie of klant", "Search name, family or client"), text: $search)
                .frame(width: 300)
            Button {
                coordinator.syncNow(manual: true)
                catalog.reload()
            } label: {
                if coordinator.phase == .syncing || catalog.loading {
                    ProgressView().controlSize(.small).tint(KChrome.text)
                } else {
                    Image(systemName: "arrow.triangle.2.circlepath")
                }
            }
            .buttonStyle(ChromeButtonStyle(iconOnly: true))
            .disabled(coordinator.phase == .noICloud)
            .help(L10n.t("Sync nu en lees de fonts opnieuw in", "Sync now and read fonts again"))
            AppearanceButton()
        }
    }
}

/// Wissel tussen licht en donker. Rechtsklik: weer zoals macOS.
struct AppearanceButton: View {
    @Environment(\.colorScheme) private var scheme
    @AppStorage(AppAppearance.key) private var stored = AppAppearance.system.rawValue

    var body: some View {
        Button {
            AppAppearance.apply(scheme == .dark ? .light : .dark)
            stored = AppAppearance.current.rawValue
        } label: {
            Image(systemName: scheme == .dark ? "sun.max" : "moon")
        }
        .buttonStyle(ChromeButtonStyle(iconOnly: true))
        .help(scheme == .dark ? L10n.t("Licht", "Light") : L10n.t("Donker", "Dark"))
        .contextMenu {
            Button(L10n.t("Licht", "Light")) { AppAppearance.apply(.light); stored = "light" }
            Button(L10n.t("Donker", "Dark")) { AppAppearance.apply(.dark); stored = "dark" }
            Button(L10n.t("Zoals macOS", "Same as macOS")) { AppAppearance.apply(.system); stored = "system" }
        }
    }
}

struct LibraryFooter: View {
    @EnvironmentObject private var catalog: FontCatalog
    @State private var hovering = false

    private var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
    }

    var body: some View {
        HStack(spacing: 8) {
            Button {
                NSWorkspace.shared.open(URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Fonts"))
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "folder")
                    Text(L10n.t("Mijn fonts-map", "My fonts folder"))
                }
                .font(KFont.body(13, weight: 500))
                .foregroundStyle(hovering ? KChrome.text : KChrome.muted)
            }
            .buttonStyle(.plain)
            .onHover { hovering = $0 }
            Text("·").foregroundStyle(KChrome.muted)
            let active = catalog.fonts.filter(\.active).count
            Text(L10n.t("\(active) fonts actief op deze Mac", "\(active) fonts active on this Mac"))
                .font(KFont.body(13, weight: 500))
                .foregroundStyle(KChrome.muted)
            Spacer()
            Text("v\(version)").font(KFont.body(13, weight: 500)).foregroundStyle(KChrome.muted)
        }
    }
}

/// Knop op de donkere rand ("Wijzig map" bij KC Plugin Manager).
struct ChromeButtonStyle: ButtonStyle {
    var iconOnly = false

    func makeBody(configuration: Configuration) -> some View {
        ChromeButtonBody(configuration: configuration, iconOnly: iconOnly)
    }
}

private struct ChromeButtonBody: View {
    let configuration: ButtonStyle.Configuration
    let iconOnly: Bool
    @State private var hovering = false

    var body: some View {
        configuration.label
            .font(KFont.body(14, weight: 500))
            .foregroundStyle(KChrome.text)
            .padding(.horizontal, iconOnly ? 0 : 20)
            .frame(width: iconOnly ? 44 : nil, height: 44)
            .background(Capsule().fill(configuration.isPressed ? KChrome.line : hovering ? KChrome.raisedHover : KChrome.raised))
            .contentShape(Capsule())
            .onHover { hovering = $0 }
    }
}

struct ChromeSearchField: View {
    let placeholder: String
    @Binding var text: String
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(KChrome.muted)
            // Eigen grijze tekst: die van macOS is op de donkere rand onleesbaar.
            TextField("", text: $text)
                .textFieldStyle(.plain)
                .font(KFont.body(14))
                .foregroundStyle(KChrome.text)
                .focused($focused)
                .background(alignment: .leading) {
                    if text.isEmpty {
                        Text(placeholder).font(KFont.body(14)).foregroundStyle(KChrome.muted).lineLimit(1)
                            .allowsHitTesting(false)
                    }
                }
            if !text.isEmpty {
                Button { text = "" } label: { Image(systemName: "xmark.circle.fill") }
                    .buttonStyle(.plain)
                    .foregroundStyle(KChrome.muted)
            }
        }
        .padding(.horizontal, 18)
        .frame(height: 44)
        .background(Capsule().fill(KChrome.raised))
        .overlay(Capsule().strokeBorder(focused ? KChrome.muted : .clear, lineWidth: 1))
        .contentShape(Capsule())
        .onTapGesture { focused = true }
    }
}

struct LibrarySidebar: View {
    @EnvironmentObject private var coordinator: SyncCoordinator
    @EnvironmentObject private var catalog: FontCatalog
    @Binding var filter: CatalogFilter
    @Binding var page: AppPage

    var body: some View {
        VStack(spacing: 0) {
            ScrollView { list }
                .scrollIndicators(.never)
            VStack(spacing: 2) {
                Rectangle().fill(KChrome.line).frame(height: 1).padding(.horizontal, 14).padding(.bottom, 8)
                pageItem(.settings, "gearshape", L10n.t("Instellingen", "Settings"))
                pageItem(.trash, "trash", L10n.t("Prullenbak", "Trash"), count: coordinator.trash.count)
            }
            .padding(.horizontal, 6)
            .padding(.bottom, 8)
        }
    }

    private var list: some View {
            VStack(alignment: .leading, spacing: 2) {
                item(.all, "textformat", L10n.t("Alle fonts", "All fonts"), catalog.fonts.count)
                item(.source(.mine), "person", L10n.t("Mijn fonts", "My fonts"), count { $0.source == .mine })
                if !coordinator.teams.isEmpty {
                    item(.team(nil), "person.2", L10n.t("Teamfonts", "Team fonts"), count { !$0.teamIDs.isEmpty })
                }
                item(.source(.system), "apple.logo", L10n.t("Systeem", "System"), count { $0.source == .system })
                item(.source(.adobe), "a.square", "Adobe Fonts", count { $0.source == .adobe })
                item(.source(.other), "tray", L10n.t("Overig", "Other"), count { $0.source == .other })
                item(.disabled, "moon", L10n.t("Uitgezet", "Turned off"), count { !$0.active })
                    .padding(.top, 10)
                SidebarItem(icon: "exclamationmark.triangle", title: L10n.t("Problemen", "Problems"),
                            count: catalog.issues.count, isSelected: page == .library && filter.scope == .problems,
                            warning: !catalog.issues.isEmpty) {
                    filter.scope = .problems
                    page = .library
                }

                heading(L10n.t("Teams", "Teams"))
                ForEach(coordinator.teams) { team in
                    pageItem(.team(team.teamID), team.available ? "person.2.fill" : "folder.badge.questionmark", team.name,
                             count: team.fonts.count)
                }
                pageItem(.addTeam, "plus", coordinator.teams.isEmpty ? L10n.t("Team toevoegen", "Add a team")
                                                                     : L10n.t("Nog een team", "Another team"))

                let clients = Array(Set(catalog.fonts.compactMap(\.client))).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
                if !clients.isEmpty {
                    heading(L10n.t("Klanten", "Clients"))
                    ForEach(clients, id: \.self) { client in
                        item(.client(client), "folder", client, count { $0.client == client })
                    }
                }

                let collections = (coordinator.report?.collections ?? [:]).sorted { $0.key.localizedStandardCompare($1.key) == .orderedAscending }
                if !collections.isEmpty {
                    heading(L10n.t("Collecties", "Collections"))
                    ForEach(collections, id: \.key) { entry in
                        let scope = CatalogFilter.Scope.collection(name: entry.key, members: entry.value)
                        item(scope, "square.stack", entry.key, count { CatalogFilter(scope: scope).matches($0) })
                    }
                }
            }
            .padding(.horizontal, 6)
            .padding(.bottom, 16)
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

    private func heading(_ text: String) -> some View {
        Text(text)
            .font(KFont.body(13, weight: 600))
            .foregroundStyle(KChrome.muted)
            .padding(.horizontal, 14)
            .padding(.top, 18)
            .padding(.bottom, 6)
    }

    private func count(_ predicate: (CatalogFont) -> Bool) -> Int { catalog.fonts.filter(predicate).count }

    private func item(_ scope: CatalogFilter.Scope, _ icon: String, _ title: String, _ count: Int) -> some View {
        SidebarItem(icon: icon, title: title, count: count, isSelected: page == .library && filter.scope == scope) {
            filter.scope = scope
            page = .library
        }
    }
}

/// Regel in de zijbalk: wit op zwart, de gekozen als witte pil.
struct SidebarItem: View {
    let icon: String
    let title: String
    let count: Int?
    let isSelected: Bool
    /// Telling in een waarschuwingskleur (bij Problemen).
    var warning = false
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .font(.system(size: 13, weight: .medium))
                    .frame(width: 18)
                Text(title).font(KFont.body(14, weight: 500)).lineLimit(1)
                Spacer(minLength: 4)
                if let count, warning {
                    Text(count.formatted()).font(KFont.body(12, weight: 600)).monospacedDigit()
                        .foregroundStyle(KChrome.background)
                        .padding(.horizontal, 7)
                        .frame(minWidth: 22, minHeight: 20)
                        .background(Capsule().fill(KChrome.warning))
                } else if let count {
                    Text(count.formatted()).font(KFont.body(12, weight: 500)).monospacedDigit()
                        .foregroundStyle(isSelected ? KChrome.background.opacity(0.6) : KChrome.muted)
                }
            }
            .foregroundStyle(isSelected ? KChrome.background : KChrome.text)
            .padding(.horizontal, 14)
            .frame(height: 38)
            .background(Capsule().fill(isSelected ? KChrome.text : hovering ? KChrome.raised : .clear))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

// MARK: - Kleine onderdelen

/// Telling naast de titel ("6 beschikbaar" bij KC Plugin Manager).
struct KCountPill: View {
    let text: String

    var body: some View {
        Text(text)
            .font(KFont.body(13, weight: 500))
            .foregroundStyle(KColor.inkMuted)
            .padding(.horizontal, 12)
            .frame(height: 28)
            .background(Capsule().fill(KColor.card))
            .fixedSize()
    }
}

/// Filter op soort letter: een rij pillen, de gekozen in inkt.
struct KindChips: View {
    @Binding var kind: FontKind?

    private let options: [(FontKind?, String)] = [
        (nil, L10n.t("Alle soorten", "All kinds")),
        (.sans, L10n.t("Schreefloos", "Sans")),
        (.serif, L10n.t("Schreef", "Serif")),
        (.mono, L10n.t("Monospace", "Mono")),
        (.script, L10n.t("Script", "Script")),
        (.display, L10n.t("Display", "Display")),
        (.symbol, L10n.t("Symbolen", "Symbols")),
    ]

    var body: some View {
        HStack(spacing: 6) {
            ForEach(options.indices, id: \.self) { i in
                let (value, title) = options[i]
                KChip(title: title, isOn: kind == value) { kind = value }
            }
        }
    }
}

struct KChip: View {
    let title: String
    let isOn: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(KFont.body(13, weight: 500))
                .fixedSize()
                .foregroundStyle(isOn ? KColor.page : KColor.ink)
                .padding(.horizontal, 14)
                .frame(height: 32)
                .background(Capsule().fill(isOn ? KColor.ink : hovering ? KColor.surfaceHover : KColor.card))
                .overlay(Capsule().strokeBorder(isOn ? KColor.ink : KColor.line, lineWidth: 1))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

/// Label bij een font: bron, klant of "Variabel". Eigen fonts en teamfonts groen, zoals "v1.2.1" bij KC Plugin Manager.
struct SourcePill: View {
    enum Tone { case neutral, success, outline }
    let text: String
    var tone: Tone = .neutral
    var icon: String?

    var body: some View {
        HStack(spacing: 4) {
            if let icon { Image(systemName: icon).font(.system(size: 9, weight: .semibold)) }
            Text(text).font(KFont.body(12, weight: 500)).lineLimit(1)
        }
        .foregroundStyle(tone == .success ? KColor.successInk : KColor.inkMuted)
        .padding(.horizontal, 10)
        .frame(height: 24)
        .background(Capsule().fill(tone == .success ? KColor.successSoft : tone == .neutral ? KColor.raise : .clear))
        .overlay(Capsule().strokeBorder(tone == .outline ? KColor.line : .clear, lineWidth: 1))
        .fixedSize()
    }

    static func title(_ source: FontSource) -> String {
        switch source {
        case .mine: return L10n.t("Mijn fonts", "My fonts")
        case .system: return L10n.t("Systeem", "System")
        case .adobe: return "Adobe Fonts"
        case .other: return L10n.t("Overig", "Other")
        }
    }

    static func tone(_ source: FontSource) -> Tone { source == .mine ? .success : .neutral }
}

/// Rond knopje om een font in de vergelijking te zetten; aan is inkt met een vinkje.
struct CompareToggle: View {
    let isOn: Bool
    var disabled = false
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: isOn ? "checkmark" : "plus")
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(isOn ? KColor.page : KColor.ink)
                .frame(width: 30, height: 30)
                .background(Circle().fill(isOn ? KColor.ink : hovering ? KColor.surfaceHover : KColor.card))
                .overlay(Circle().strokeBorder(isOn ? KColor.ink : KColor.line, lineWidth: 1))
                .contentShape(Circle())
                .opacity(disabled && !isOn ? 0.4 : 1)
        }
        .buttonStyle(.plain)
        .disabled(disabled && !isOn)
        .onHover { hovering = $0 }
        .help(isOn ? L10n.t("Haal uit de vergelijking", "Remove from comparison")
              : disabled ? L10n.t("Je kunt maximaal \(CompareList.limit) fonts vergelijken", "You can compare up to \(CompareList.limit) fonts")
              : L10n.t("Zet in de vergelijking", "Add to comparison"))
    }
}

/// Voorbeeldregel in het font zelf; valt terug op de gewone letter als het font de tekens niet heeft.
struct SpecimenText: View {
    let text: String
    let font: CatalogFont
    let size: Double
    var lines = 1
    var dimmed = false

    var body: some View {
        if let ns = FontPreview.font(postScriptName: font.postScriptName, family: font.family, covering: text, size: CGFloat(size)) {
            Text(text).font(Font(ns)).foregroundStyle(dimmed ? KColor.inkMuted.opacity(0.6) : KColor.ink).lineLimit(lines)
        } else {
            HStack(spacing: 6) {
                Text(text).font(KFont.body(min(size, 20))).foregroundStyle(KColor.inkMuted).lineLimit(1)
                Text(L10n.t("geen voorbeeld", "no preview"))
                    .kText(.caption, KColor.inkMuted)
                    .lineLimit(1)
                    .fixedSize()
                    .help(L10n.t("Dit font heeft de tekens van deze tekst niet. Typ een tekst in zijn eigen schrift.",
                                 "This font doesn't have the characters of this text. Type text in its own script."))
            }
        }
    }
}

/// Aan/uit op deze Mac voor fonts die Typesetter beheert.
struct ActiveSwitch: View {
    @EnvironmentObject private var coordinator: SyncCoordinator
    @EnvironmentObject private var catalog: FontCatalog
    let isOn: Bool
    let keys: [String]

    var body: some View {
        KSwitch(isOn: Binding(get: { isOn }, set: { on in
            Task { await catalog.setActive(keys, on, coordinator: coordinator) }
        }))
        .help(isOn ? L10n.t("Aan: staat in je apps. Klik om uit te zetten op deze Mac.", "On: in your apps. Click to turn off on this Mac.")
              : L10n.t("Uit op deze Mac. Klik om weer aan te zetten.", "Off on this Mac. Click to turn back on."))
    }
}

// MARK: - Regels in de lijst

struct LibraryFamilyRow: View {
    @EnvironmentObject private var coordinator: SyncCoordinator
    let family: CatalogFamily
    let sample: String
    let size: Double
    @Binding var isExpanded: Bool
    @Binding var selected: CatalogFont?
    @Binding var compare: CompareList
    @State private var hovering = false

    @EnvironmentObject private var catalog: FontCatalog

    var body: some View {
        let isSelected = selected?.family == family.name
        let representative = family.representative
        let active = catalog.isActive(family)
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                if family.fonts.count > 1 {
                    KDisclosureButton(isExpanded: $isExpanded)
                } else {
                    Color.clear.frame(width: 20, height: 20)
                }
                Text(family.name).font(KFont.body(15, weight: 600)).foregroundStyle(KColor.ink).lineLimit(1)
                    .frame(minWidth: 60, alignment: .leading)
                    .layoutPriority(2)
                Text(family.fonts.count == 1 ? family.fonts[0].style
                     : L10n.t("\(family.fonts.count) stijlen", "\(family.fonts.count) styles"))
                    .kText(.small, KColor.inkMuted)
                    .lineLimit(1)
                    .layoutPriority(1)
                Spacer(minLength: 8)
                // Labels alleen als er plek is.
                ViewThatFits(in: .horizontal) {
                    pills(all: true)
                    pills(all: false)
                    EmptyView()
                }
                CompareToggle(isOn: compare.contains(representative.id), disabled: compare.isFull) {
                    compare.toggle(representative.id)
                }
                if !family.managedKeys.isEmpty {
                    ActiveSwitch(isOn: active, keys: family.managedKeys)
                }
            }
            SpecimenText(text: sample.isEmpty ? family.name : sample, font: representative, size: size, dimmed: !active)
                .padding(.leading, 28)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
        .background(isSelected ? KColor.raise : hovering ? KColor.surfaceHover : KColor.card)
        .overlay(alignment: .leading) {
            if isSelected { Rectangle().fill(KColor.ink).frame(width: 3) }
        }
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture { selected = representative }
        .contextMenu { contextItems }
    }

    /// Rechtsklik: exporteren, delen, syncen, Finder.
    @ViewBuilder
    private var contextItems: some View {
        let keys = family.managedKeys
        if !keys.isEmpty {
            let summaries = coordinator.localFonts.filter { keys.contains($0.key) }
            Button(L10n.t("Exporteer…", "Export…")) { coordinator.export(keys, name: family.name, asZip: false) }
            Button(L10n.t("Exporteer als zip…", "Export as zip…")) { coordinator.export(keys, name: family.name, asZip: true) }
            Divider()
            if coordinator.teams.contains(where: { $0.available && $0.canWrite }) {
                TeamMenuItems(keys: keys,
                              inTeams: Set(summaries.first?.teamIDs ?? []).filter { id in summaries.allSatisfy { $0.teamIDs.contains(id) } },
                              displayName: family.name)
                Divider()
            }
            let excluded = !summaries.isEmpty && summaries.allSatisfy(\.excluded)
            Button(excluded ? L10n.t("Wel syncen", "Sync again") : L10n.t("Niet syncen", "Don't sync")) {
                coordinator.setExcluded(keys, !excluded)
            }
        }
        if !family.representative.path.isEmpty {
            Button(L10n.t("Toon in Finder", "Show in Finder")) {
                NSWorkspace.shared.activateFileViewerSelecting(family.fonts.map { URL(fileURLWithPath: $0.path) }.filter { !$0.path.isEmpty })
            }
        }
    }
    /// Bron, klant of team, en "Variabel". Zonder `all` alleen de klant of het team.
    private func pills(all: Bool) -> some View {
        HStack(spacing: 6) {
            if all {
                ForEach(family.sources, id: \.self) { SourcePill(text: SourcePill.title($0), tone: SourcePill.tone($0)) }
            }
            if let client = family.fonts.compactMap(\.client).first {
                SourcePill(text: client, tone: .success, icon: "folder.fill")
            } else if let team = family.fonts.flatMap(\.teamIDs).first {
                SourcePill(text: coordinator.teamName(team), tone: .success, icon: "person.2.fill")
            } else if !all {
                ForEach(family.sources, id: \.self) { SourcePill(text: SourcePill.title($0), tone: SourcePill.tone($0)) }
            }
            if all && family.fonts.contains(where: \.variable) { SourcePill(text: L10n.t("Variabel", "Variable"), tone: .outline) }
        }
    }
}

struct LibraryFontRow: View {
    @EnvironmentObject private var catalog: FontCatalog
    let font: CatalogFont
    let sample: String
    let size: Double
    @Binding var selected: CatalogFont?
    @Binding var compare: CompareList
    @State private var hovering = false

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(font.style.isEmpty ? font.displayName : font.style).kText(.caption, KColor.inkMuted)
                SpecimenText(text: sample.isEmpty ? font.displayName : sample, font: font, size: max(12, size * 0.75),
                             dimmed: !catalog.isActive(font))
            }
            Spacer(minLength: 8)
            CompareToggle(isOn: compare.contains(font.id), disabled: compare.isFull) { compare.toggle(font.id) }
            if let key = font.managedKey {
                ActiveSwitch(isOn: catalog.isActive(font), keys: [key])
            }
        }
        .padding(.leading, 48)
        .padding(.trailing, 20)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(selected == font ? KColor.raise : hovering ? KColor.surfaceHover : KColor.card)
        .overlay(alignment: .leading) {
            if selected == font { Rectangle().fill(KColor.ink).frame(width: 3) }
        }
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture { selected = font }
    }
}

// MARK: - Vergelijken

struct CompareView: View {
    let fonts: [CatalogFont]
    let sample: String
    let size: Double
    let remove: (CatalogFont) -> Void
    let clear: () -> Void
    let showDetails: (CatalogFont) -> Void

    private var text: String {
        sample.isEmpty ? L10n.t("Pa's wijze lynx bezag vroom het fikse aquaduct", "The quick brown fox jumps over the lazy dog") : sample
    }

    var body: some View {
        if fonts.isEmpty {
            KEmptyState(systemImage: "square.split.1x2", title: L10n.t("Nog niets om te vergelijken", "Nothing to compare yet"),
                        text: L10n.t("Klik in de lijst op + bij een font. Je kunt er tot \(CompareList.limit) onder elkaar zetten, met dezelfde tekst en grootte.",
                                     "Click + next to a font in the list. You can stack up to \(CompareList.limit), with the same text and size."))
                .background(KColor.card)
                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(KColor.line, lineWidth: 1))
        } else {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text(L10n.t("\(fonts.count) van \(CompareList.limit) fonts", "\(fonts.count) of \(CompareList.limit) fonts"))
                        .kText(.small, KColor.inkMuted)
                    Spacer()
                    Button(L10n.t("Wis alles", "Clear all"), action: clear)
                        .buttonStyle(.kinsmen(.ghost, .sm))
                }
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(Array(fonts.enumerated()), id: \.element.id) { index, font in
                            if index > 0 { Rectangle().fill(KColor.line).frame(height: 1) }
                            CompareRow(font: font, text: text, size: size,
                                       remove: { remove(font) }, showDetails: { showDetails(font) })
                        }
                    }
                }
                .background(KColor.card)
                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(KColor.line, lineWidth: 1))
            }
        }
    }
}

struct CompareRow: View {
    let font: CatalogFont
    let text: String
    let size: Double
    let remove: () -> Void
    let showDetails: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text(font.family).font(KFont.body(15, weight: 600)).foregroundStyle(KColor.ink).lineLimit(1)
                Text(font.style).kText(.small, KColor.inkMuted).lineLimit(1)
                SourcePill(text: SourcePill.title(font.source), tone: SourcePill.tone(font.source))
                Spacer(minLength: 8)
                Button(L10n.t("Details", "Details"), action: showDetails)
                    .buttonStyle(.kinsmen(.outline, .sm))
                Button(action: remove) { Image(systemName: "xmark") }
                    .buttonStyle(.kinsmen(.ghost, .sm, iconOnly: true))
                    .help(L10n.t("Haal uit de vergelijking", "Remove from comparison"))
            }
            SpecimenText(text: text, font: font, size: size, lines: 3)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 16)
    }
}

// MARK: - Tekens

struct GlyphView: View {
    let font: CatalogFont?
    let family: [CatalogFont]
    @Binding var selected: CatalogFont?
    @State private var sections: [CharacterSection] = []
    @State private var loadedFor = ""
    @State private var glyph: Unicode.Scalar?
    @State private var copied = false

    var body: some View {
        if let font {
            HStack(alignment: .top, spacing: 16) {
                grid(font)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(KColor.card)
                    .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(KColor.line, lineWidth: 1))
                inspector(font)
                    .frame(width: 310)
                    .frame(maxHeight: .infinity, alignment: .top)
                    .background(KColor.card)
                    .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(KColor.line, lineWidth: 1))
            }
            .task(id: font.id) {
                let ps = font.postScriptName
                let result = await Task.detached(priority: .userInitiated) { FontCharacters.sections(of: ps) }.value
                sections = result
                loadedFor = font.id
                glyph = result.first?.scalars.first
                copied = false
            }
        } else {
            KEmptyState(systemImage: "character.textbox", title: L10n.t("Kies eerst een font", "Choose a font first"),
                        text: L10n.t("Klik in de weergave Fonts op een font; hier zie je dan al zijn tekens.",
                                     "Click a font in the Fonts view; you'll see all its characters here."))
                .background(KColor.card)
                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(KColor.line, lineWidth: 1))
        }
    }

    @ViewBuilder
    private func grid(_ font: CatalogFont) -> some View {
        if loadedFor != font.id {
            ProgressView().controlSize(.small).frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if sections.isEmpty {
            KEmptyState(systemImage: "character", title: L10n.t("Geen tekens gevonden", "No characters found"))
        } else {
            let cellFont = Font(NSFont(name: font.postScriptName, size: 26) ?? .systemFont(ofSize: 26))
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 10) {
                    ForEach(sections) { section in
                        Text("\(title(section.group)) (\(section.scalars.count))")
                            .kText(.subheading, KColor.inkMuted)
                            .padding(.top, section.id == sections.first?.id ? 0 : 12)
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 52, maximum: 72), spacing: 6)], spacing: 6) {
                            ForEach(section.scalars, id: \.value) { scalar in
                                GlyphCell(scalar: scalar, font: cellFont, isMark: section.group == .marks,
                                          isSelected: glyph == scalar) {
                                    glyph = scalar
                                    copied = false
                                }
                            }
                        }
                    }
                }
                .padding(20)
            }
        }
    }

    private func inspector(_ font: CatalogFont) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 6) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(font.family).kText(.heading).lineLimit(2)
                    Text(font.style).kText(.small, KColor.inkMuted)
                }
                Spacer(minLength: 4)
                if family.count > 1 {
                    KIconMenu(systemImage: "chevron.down", help: L10n.t("Andere stijl", "Other style"), bordered: true) {
                        ForEach(family) { style in
                            KMenuButton(style.style.isEmpty ? style.displayName : style.style) { selected = style }
                        }
                    }
                }
            }
            if loadedFor == font.id {
                let total = sections.reduce(0) { $0 + $1.scalars.count }
                Text(L10n.t("\(total) tekens", "\(total) characters")).kText(.caption, KColor.inkMuted)
            }
            ZStack {
                RoundedRectangle(cornerRadius: 16, style: .continuous).fill(KColor.raise)
                if let glyph, let ns = NSFont(name: font.postScriptName, size: 140) {
                    Text(display(glyph)).font(Font(ns)).foregroundStyle(KColor.ink)
                        .minimumScaleFactor(0.3)
                        .lineLimit(1)
                        .padding(12)
                }
            }
            .frame(minHeight: 110, idealHeight: 220, maxHeight: 220)
            if let glyph {
                VStack(alignment: .leading, spacing: 4) {
                    Text(CharacterSections.name(glyph)).kText(.bodyMedium).fixedSize(horizontal: false, vertical: true)
                    Text(CharacterSections.code(glyph)).font(KFont.body(13, weight: 500)).monospacedDigit()
                        .foregroundStyle(KColor.inkMuted)
                        .textSelection(.enabled)
                }
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(String(Character(glyph)), forType: .string)
                    copied = true
                } label: {
                    Label(copied ? L10n.t("Gekopieerd", "Copied") : L10n.t("Kopieer teken", "Copy character"),
                          systemImage: copied ? "checkmark" : "doc.on.doc")
                }
                .buttonStyle(.kinsmen(.outline, .sm))
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .scrollOnOverflow()
    }

    private func display(_ scalar: Unicode.Scalar) -> String {
        CharacterSections.classify(scalar) == .marks ? "\u{25CC}" + String(Character(scalar)) : String(Character(scalar))
    }

    private func title(_ group: CharacterGroup) -> String {
        switch group {
        case .uppercase: return L10n.t("Hoofdletters", "Uppercase")
        case .lowercase: return L10n.t("Kleine letters", "Lowercase")
        case .otherLetters: return L10n.t("Andere letters", "Other letters")
        case .digits: return L10n.t("Cijfers", "Numbers")
        case .punctuation: return L10n.t("Leestekens", "Punctuation")
        case .symbols: return L10n.t("Symbolen", "Symbols")
        case .marks: return L10n.t("Accenten", "Marks")
        case .other: return L10n.t("Overig", "Other")
        }
    }
}

struct GlyphCell: View {
    let scalar: Unicode.Scalar
    let font: Font
    let isMark: Bool
    let isSelected: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Text(isMark ? "\u{25CC}" + String(Character(scalar)) : String(Character(scalar)))
                .font(font)
                .foregroundStyle(KColor.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .frame(maxWidth: .infinity)
                .frame(height: 56)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(isSelected ? KColor.raise : hovering ? KColor.surfaceHover : KColor.card))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(isSelected ? KColor.ink : KColor.line, lineWidth: isSelected ? 1.5 : 1))
                .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(CharacterSections.code(scalar) + "  " + CharacterSections.name(scalar))
    }
}

// MARK: - Details

struct FontDetailPanel: View {
    @EnvironmentObject private var coordinator: SyncCoordinator
    @EnvironmentObject private var catalog: FontCatalog
    let font: CatalogFont
    let sample: String
    let isCompared: Bool
    let compareFull: Bool
    let toggleCompare: () -> Void
    let showCharacters: () -> Void
    @State private var details: FontDetails?
    @State private var showAllLanguages = false

    private var specimen: String {
        sample.isEmpty ? "Aa Bb Cc Dd Ee\nabcdefghijklm\nnopqrstuvwxyz\n0123456789 &?!" : sample
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(font.displayName).kText(.section).fixedSize(horizontal: false, vertical: true)
                    Text("\(font.family) · \(font.style)").kText(.small, KColor.inkMuted)
                }

                HStack(spacing: 6) {
                    SourcePill(text: SourcePill.title(font.source), tone: SourcePill.tone(font.source))
                    if let client = font.client { SourcePill(text: client, tone: .success, icon: "folder.fill") }
                    if font.variable { SourcePill(text: L10n.t("Variabel", "Variable"), tone: .outline) }
                }

                specimenBox

                if let key = font.managedKey { activeCard(key) }

                actions

                if let d = details {
                    infoRows(d)
                    languages(d)
                    license(d)
                } else {
                    ProgressView().controlSize(.small)
                }
            }
            .padding(20)
        }
        .task {
            let font = self.font
            details = await Task.detached { FontDetails.read(font) }.value
        }
    }

    private func activeCard(_ key: String) -> some View {
        let on = catalog.isActive(font)
        let summary = coordinator.localFonts.first { $0.key == key }
        return VStack(alignment: .leading, spacing: 12) {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(on ? L10n.t("Aan op deze Mac", "On on this Mac") : L10n.t("Uit op deze Mac", "Off on this Mac")).kText(.bodyMedium)
                Text(on ? L10n.t("Staat in al je apps.", "Available in all your apps.")
                        : L10n.t("Alleen hier te zien. Blijft in je bibliotheek en op je andere Mac.",
                                 "Only visible here. Stays in your library and on your other Mac."))
                    .kText(.caption, KColor.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            ActiveSwitch(isOn: on, keys: [key])
        }
        if let summary {
            Rectangle().fill(KColor.line).frame(height: 1)
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L10n.t("Syncen", "Sync")).kText(.bodyMedium)
                    Text(summary.excluded ? L10n.t("Niet syncen: Typesetter laat dit font met rust.", "Not synced: Typesetter leaves this font alone.")
                                          : L10n.t("Gaat mee naar je andere Mac.", "Goes to your other Mac."))
                        .kText(.caption, KColor.inkMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                KSwitch(isOn: Binding(get: { !summary.excluded }, set: { coordinator.setExcluded(key, !$0) }))
            }
        }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(KColor.line, lineWidth: 1))
    }

    private var specimenBox: some View {
        Group {
            if let ns = FontPreview.font(postScriptName: font.postScriptName, family: font.family,
                                         covering: specimen.replacingOccurrences(of: "\n", with: ""), size: 32) {
                Text(specimen).font(Font(ns)).foregroundStyle(KColor.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            } else {
                Text(L10n.t("Dit font heeft niet alle tekens voor een voorbeeld (bijvoorbeeld een symboolfont). Kijk bij Alle tekens.",
                            "This font doesn't have all characters for a preview (for example a symbol font). See All characters."))
                    .kText(.small, KColor.inkMuted)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(KColor.raise))
    }

    private func infoRows(_ d: FontDetails) -> some View {
        VStack(spacing: 0) {
            row(L10n.t("PostScript-naam", "PostScript name"), font.postScriptName)
            row(L10n.t("Versie", "Version"), d.version)
            row(L10n.t("Maker", "Foundry"), d.manufacturer)
            row(L10n.t("Ontwerper", "Designer"), d.designer)
            row(L10n.t("Soort", "Kind"), kindTitle)
            row(L10n.t("Variabel", "Variable"), d.axes.joined(separator: ", "))
            row(L10n.t("Tekens", "Glyphs"), d.glyphCount > 0 ? "\(d.glyphCount)" : "")
            row(L10n.t("Formaat", "Format"), d.format)
            row(L10n.t("Grootte", "Size"), d.fileSize.map { ByteCountFormatter.string(fromByteCount: $0, countStyle: .file) } ?? "")
            row(L10n.t("Bestand", "File"), font.source == .adobe ? L10n.t("verborgen (Adobe)", "hidden (Adobe)") : font.path, last: true)
        }
    }

    @ViewBuilder
    private func languages(_ d: FontDetails) -> some View {
        if !d.languages.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text(L10n.t("Talen (\(d.languages.count))", "Languages (\(d.languages.count))")).kText(.subheading)
                Text((showAllLanguages ? d.languages : Array(d.languages.prefix(12))).joined(separator: ", ")
                     + (d.languages.count > 12 && !showAllLanguages ? " …" : ""))
                    .kText(.small, KColor.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
                if d.languages.count > 12 {
                    Button(showAllLanguages ? L10n.t("Minder", "Less") : L10n.t("Alle talen", "All languages")) {
                        showAllLanguages.toggle()
                    }
                    .buttonStyle(.kinsmen(.ghost, .sm))
                }
            }
        }
    }

    @ViewBuilder
    private func license(_ d: FontDetails) -> some View {
        if !d.license.isEmpty || d.licenseURL != nil || !d.copyright.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text(L10n.t("Licentie", "License")).kText(.subheading)
                if !d.copyright.isEmpty {
                    Text(d.copyright).kText(.caption, KColor.inkMuted).fixedSize(horizontal: false, vertical: true)
                }
                if !d.license.isEmpty {
                    Text(d.license).kText(.caption, KColor.inkMuted).lineLimit(8).fixedSize(horizontal: false, vertical: true)
                }
                if let url = d.licenseURL { Link(url.absoluteString, destination: url).font(KFont.body(12)) }
            }
        }
    }

    /// Exporteren kan bij fonts die Typesetter beheert (eigen fonts en teamfonts).
    private var exportKey: String? {
        coordinator.localFonts.first { $0.key.split(separator: "+").contains { $0 == font.postScriptName } }?.key
    }

    private var actions: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Button(action: showCharacters) {
                    Label(L10n.t("Alle tekens", "All characters"), systemImage: "character.textbox")
                }
                .buttonStyle(.kinsmen(.outline, .sm))
                Button(action: toggleCompare) {
                    Label(isCompared ? L10n.t("Vergeleken", "Comparing") : L10n.t("Vergelijk", "Compare"),
                          systemImage: isCompared ? "checkmark" : "plus")
                }
                .buttonStyle(.kinsmen(isCompared ? .secondary : .outline, .sm))
                .disabled(compareFull && !isCompared)
            }
            HStack(spacing: 8) {
                if let key = exportKey, coordinator.teams.contains(where: { $0.available && $0.canWrite }) {
                    let summary = coordinator.localFonts.first { $0.key == key }
                    let family = coordinator.localFonts.filter { $0.family == font.family }
                    KIconMenu(systemImage: (summary?.teamIDs.isEmpty ?? true) ? "person.2" : "person.2.fill",
                              help: L10n.t("Delen met je team", "Share with your team"), bordered: true) {
                        TeamMenuItems(keys: family.map(\.key),
                                      inTeams: Set(family.first?.teamIDs ?? []).filter { id in family.allSatisfy { $0.teamIDs.contains(id) } },
                                      displayName: font.family)
                    }
                }
                if let key = exportKey {
                    KIconMenu(systemImage: "square.and.arrow.up", help: L10n.t("Exporteren", "Export"), bordered: true) {
                        ExportMenuItems(keys: [key], name: font.displayName)
                        let family = coordinator.localFonts.filter { $0.family == font.family }.map(\.key)
                        if family.count > 1 {
                            KMenuDivider()
                            KMenuButton(L10n.t("Hele familie exporteren…", "Export whole family…")) {
                                coordinator.export(family, name: font.family, asZip: false)
                            }
                        }
                    }
                }
                if font.source == .adobe {
                    Button(L10n.t("Open Creative Cloud", "Open Creative Cloud")) {
                        if let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.adobe.acc.AdobeCreativeCloud") {
                            NSWorkspace.shared.openApplication(at: app, configuration: .init())
                        }
                    }
                    .buttonStyle(.kinsmen(.outline, .sm))
                } else if !font.path.isEmpty {
                    Button(L10n.t("Toon in Finder", "Show in Finder")) {
                        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: font.path)])
                    }
                    .buttonStyle(.kinsmen(.outline, .sm))
                }
            }
        }
    }

    private var kindTitle: String {
        switch font.kind {
        case .serif: return L10n.t("Schreef", "Serif")
        case .sans: return L10n.t("Schreefloos", "Sans serif")
        case .mono: return "Monospace"
        case .script: return "Script"
        case .display: return "Display"
        case .symbol: return L10n.t("Symbolen", "Symbols")
        case .unknown: return L10n.t("Onbekend", "Unknown")
        }
    }

    @ViewBuilder
    private func row(_ label: String, _ value: String, last: Bool = false) -> some View {
        if !value.isEmpty {
            VStack(spacing: 0) {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(label).kText(.small, KColor.inkMuted).frame(width: 104, alignment: .leading)
                    Text(value).kText(.small).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }
                .padding(.vertical, 9)
                if !last { Rectangle().fill(KColor.line).frame(height: 1) }
            }
        }
    }
}
#endif
