#if os(macOS)
import AppKit
import SwiftUI
import TypesetterCore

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
            w.backgroundColor = KColor.nsPage
            let screen = NSScreen.main?.visibleFrame.size ?? NSSize(width: 1440, height: 900)
            w.setContentSize(NSSize(width: min(1280, screen.width - 40), height: min(820, screen.height - 40)))
            w.minSize = NSSize(width: 720, height: 560)
            w.isReleasedWhenClosed = false
            w.setFrameAutosaveName("TypesetterLibrary2")
            w.delegate = self
            if w.frame.origin == .zero { w.center() }
            window = w
            catalog.reload()
            // Alleen voor schermafbeeldingen in de automatische test: een smal venster.
            if let text = ProcessInfo.processInfo.environment["TYPESETTER_DEMO_WINDOW_WIDTH"], let width = Double(text) {
                w.setContentSize(NSSize(width: width, height: 680))
                w.center()
            }
            // Alleen voor de automatische test: het venster na een paar seconden sluiten, zoals met het rode knopje.
            if let text = ProcessInfo.processInfo.environment["TYPESETTER_TEST_CLOSE_AFTER"], let seconds = Double(text) {
                DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { [weak w] in w?.performClose(nil) }
            }
        }
        catalog.update(localFonts: coordinator.localFonts)
        catalog.update(report: coordinator.report)
        // Zolang het venster open is: met icoon in het Dock en in ⌘-Tab.
        NSApp.setActivationPolicy(.regular)
        bringToFront()
        // Net na het wisselen naar een gewone app weigert macOS soms het venster naar voren te halen: nog een keer.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in self?.bringToFront() }
    }

    /// Venster vooraan en Typesetter de actieve app, ook als hij als menubalk-app gestart is.
    private func bringToFront() {
        guard let window else { return }
        if window.isMiniaturized { window.deminiaturize(nil) }
        NSApp.unhide(nil)
        NSRunningApplication.current.activate(options: [.activateAllWindows])
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        window.orderFrontRegardless()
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
        AppFrameView(filter: $filter, page: $page) {
            VStack(spacing: 0) {
                SyncBanners(showLocalOnly: true, topPadding: 16)
                    .padding(.horizontal, 28)
                card
            }
        }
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
        case .googleFonts: GoogleFontsPage(search: $filter.search)
        }
    }

    private func pageCard<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        content()
            .padding(.horizontal, 28)
            .padding(.top, 22)
            .padding(.bottom, 24)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    /// De bibliotheek: links de lijst, rechts het gekozen font groot (of wat er onlangs gebeurde).
    /// Is het venster smal, dan schuift het gekozen font als paneel over de lijst.
    private var fontsCard: some View {
        let families = filter.apply(catalog.fonts)
        return GeometryReader { outer in
            let wide = outer.size.width >= 740
            let inspectorWidth: CGFloat = outer.size.width >= 1100 ? 380 : outer.size.width >= 900 ? 340 : 300
            HStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 14) {
                    cardHeader(families)
                    switch mode {
                    case .fonts:
                        if let message = catalog.message {
                            KCallout(tone: .danger, systemImage: "exclamationmark.triangle", text: message) {
                                Button(L10n.t("Oké", "OK")) { catalog.message = nil }.buttonStyle(.kinsmen(.ghost, .sm))
                            }
                        }
                        toolbar(search: true)
                        fontList(families)
                            .frame(maxHeight: .infinity)
                        if !compare.ids.isEmpty { compareBar.padding(.bottom, 16) }
                    case .compare:
                        toolbar(search: false)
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
                .padding(.horizontal, 28)
                .padding(.top, 22)
                .padding(.bottom, mode == .fonts ? 0 : 24)
                // Vaste breedte: wat niet past wordt kleiner of valt weg, het duwt het paneel niet opzij.
                .frame(width: max(0, wide && mode == .fonts ? outer.size.width - inspectorWidth - 1 : outer.size.width), alignment: .topLeading)
                .frame(maxHeight: .infinity, alignment: .top)
                if wide && mode == .fonts {
                    Rectangle().fill(KColor.line).frame(width: 1)
                    detail
                        .frame(width: inspectorWidth)
                        .frame(maxHeight: .infinity)
                }
            }
            .overlay(alignment: .trailing) {
                if !wide, mode == .fonts, selected != nil {
                    detail
                        .frame(width: min(320, outer.size.width - 32))
                        .frame(maxHeight: .infinity)
                        .background(KColor.page)
                        .overlay(alignment: .leading) { Rectangle().fill(KColor.line).frame(width: 1) }
                        .shadow(color: .black.opacity(0.12), radius: 18, x: -4)
                        .overlay(alignment: .topTrailing) {
                            Button { selected = nil } label: { Image(systemName: "xmark") }
                                .buttonStyle(.kinsmen(.outline, .sm, iconOnly: true))
                                .help(L10n.t("Sluiten", "Close"))
                                .padding(12)
                        }
                        .transition(.move(edge: .trailing).combined(with: .opacity))
                }
            }
            .animation(.easeOut(duration: 0.18), value: selected == nil)
            .frame(width: outer.size.width, height: outer.size.height, alignment: .topLeading)
            .clipped()
        }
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
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(KColor.field))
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
                    .font(KFont.display(26, weight: 600))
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
                .font(KFont.display(26, weight: 600))
                .tracking(-0.6)
                .foregroundStyle(KColor.ink)
                .lineLimit(1)
                .layoutPriority(1)
            Text(countText(families)).kText(.small, KColor.inkMuted).lineLimit(1)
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
            KField(systemImage: "magnifyingglass", placeholder: L10n.t("Zoeken", "Search"), text: $filter.search)
                .frame(minWidth: 120, maxWidth: 240)
                .help(L10n.t("Zoek op naam, familie of klant", "Search name, family or client"))
            Button { coordinator.installFonts() } label: {
                HStack(spacing: 7) {
                    Image(systemName: "plus").font(.system(size: 11, weight: .bold)).foregroundStyle(KColor.signal)
                    Text(L10n.t("Fonts toevoegen", "Add fonts"))
                }
            }
            .buttonStyle(.kinsmen(.secondary, .sm))
            .help(L10n.t("Kies fonts of mappen; ze komen in je Fonts-map en gaan mee naar je andere Mac.",
                         "Choose fonts or folders; they go into your Fonts folder and to your other Mac."))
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

    /// Je eigen voorbeeldtekst groot, dan de soort en de grootte als losse knoppen. Past het niet op één regel,
    /// dan komen de soorten eronder.
    private func toolbar(search: Bool) -> some View {
        let sampleField = KField(systemImage: "character.cursor.ibeam",
                                 placeholder: L10n.t("Typ je eigen voorbeeldtekst", "Type your own sample text"), text: $sample)
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) {
                sampleField.frame(minWidth: 220)
                if search { KindChips(kind: $filter.kind) }
                SizeSlider(size: $size)
            }
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    sampleField.frame(minWidth: 160)
                    SizeSlider(size: $size)
                }
                if search {
                    ScrollView(.horizontal) { KindChips(kind: $filter.kind) }
                        .scrollIndicators(.never)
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
                // Een rustige lijst met dunne lijnen; het gekozen font op een zacht vlak.
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(families) { family in
                            VStack(spacing: 0) {
                                LibraryFamilyRow(family: family, sample: sample, size: size,
                                                 isExpanded: expandedBinding(family.name),
                                                 selected: $selected, compare: $compare)
                                if expanded.contains(family.name) && family.fonts.count > 1 {
                                    ForEach(family.fonts) { font in
                                        LibraryFontRow(font: font, sample: sample, size: size, selected: $selected, compare: $compare)
                                    }
                                }
                            }
                            .background {
                                if let selected, family.fonts.contains(selected) {
                                    RoundedRectangle(cornerRadius: 14, style: .continuous).fill(KColor.raise)
                                }
                            }
                            .overlay(alignment: .bottom) {
                                Rectangle().fill(KColor.line).frame(height: 1).padding(.horizontal, 14)
                            }
                        }
                    }
                    .padding(.bottom, 16)
                }
                .scrollIndicators(.automatic)
            }
        }
    }

    @ViewBuilder
    private var detail: some View {
        Group {
            if let selected {
                FontDetailPanel(font: selected, sample: sample,
                                isCompared: compare.contains(selected.id),
                                compareFull: compare.isFull,
                                toggleCompare: { compare.toggle(selected.id) },
                                showCharacters: { mode = .glyphs },
                                select: { self.selected = $0 })
                    .id(selected.family)
            } else {
                // Niets gekozen: wat er onlangs gebeurde (toegevoegd, gesynct, gedeeld).
                ActivityPanel()
            }
        }
        .background(KColor.page)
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
        case "mine": filter.scope = .source(.mine)
        default: break
        }
        switch env["TYPESETTER_LIBRARY_PAGE"] {
        case "team": page = coordinator.teams.first.map { .team($0.teamID) } ?? .addTeam
        case "settings": page = .settings
        case "trash": page = .trash
        case "google": page = .googleFonts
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

    static func title(_ kind: FontKind) -> String {
        switch kind {
        case .sans: return L10n.t("Schreefloos", "Sans")
        case .serif: return L10n.t("Schreef", "Serif")
        case .mono: return L10n.t("Monospace", "Mono")
        case .script: return L10n.t("Script", "Script")
        case .display: return L10n.t("Display", "Display")
        case .symbol: return L10n.t("Symbolen", "Symbols")
        case .unknown: return L10n.t("Overig", "Other")
        }
    }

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
                .background(Capsule().fill(isOn ? KColor.ink : hovering ? KColor.raise : KColor.field))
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
        // Rustig: gewone tekst, geen vlakje. Eigen fonts en teamfonts in groen, "Variabel" met een dunne rand.
        .foregroundStyle(tone == .success ? KColor.successInk : KColor.inkMuted)
        .padding(.horizontal, tone == .outline ? 7 : 0)
        .frame(height: 20)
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
                .background(Circle().fill(isOn ? KColor.ink : hovering ? KColor.hover : .clear))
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
        if keys.isEmpty {
            // Systeemfonts en Adobe Fonts: macOS of Creative Cloud regelt die. Het knopje staat er wel, grijs.
            KSwitch(isOn: .constant(isOn))
                .disabled(true)
                .help(L10n.t("Dit font regelt macOS of een andere app; Typesetter kan het niet uitzetten.",
                             "macOS or another app manages this font; Typesetter can't turn it off."))
        } else {
            KSwitch(isOn: Binding(get: { isOn }, set: { on in
                Task { await catalog.setActive(keys, on, coordinator: coordinator) }
            }))
            .help(isOn ? L10n.t("Aan: staat in je apps. Klik om uit te zetten op deze Mac.", "On: in your apps. Click to turn off on this Mac.")
                  : L10n.t("Uit op deze Mac. Klik om weer aan te zetten.", "Off on this Mac. Click to turn back on."))
        }
    }
}

// MARK: - Regels in de lijst

/// Een familie exporteren: losse bestanden of een zip.
struct FamilyExportItems: View {
    @EnvironmentObject private var coordinator: SyncCoordinator
    let family: CatalogFamily

    var body: some View {
        KMenuSection(L10n.t("Exporteren", "Export")) {
            KMenuButton(L10n.t("Als bestanden…", "As files…")) { coordinator.export(family.managedKeys, name: family.name, asZip: false) }
            KMenuButton(L10n.t("Als zip…", "As zip…")) { coordinator.export(family.managedKeys, name: family.name, asZip: true) }
        }
    }
}

/// Een familie delen met een team (eerst het team kiezen, dan de klant).
struct FamilyShareItems: View {
    @EnvironmentObject private var coordinator: SyncCoordinator
    let family: CatalogFamily

    var body: some View {
        let keys = family.managedKeys
        let summaries = coordinator.localFonts.filter { keys.contains($0.key) }
        TeamMenuItems(keys: keys,
                      inTeams: Set(summaries.first?.teamIDs ?? []).filter { id in summaries.allSatisfy { $0.teamIDs.contains(id) } },
                      displayName: family.name)
    }
}

/// Wat je met een familie kunt: achter ••• en onder rechtsklik (altijd allebei).
struct FamilyActionItems: View {
    @EnvironmentObject private var coordinator: SyncCoordinator
    let family: CatalogFamily
    /// Ook exporteren en delen (bij rechtsklik). Achter ••• niet: die hebben in de regel een eigen knop.
    var all = true

    var body: some View {
        let keys = family.managedKeys
        if !keys.isEmpty {
            if all {
                FamilyExportItems(family: family)
                if coordinator.teams.contains(where: { $0.available && $0.canWrite }) {
                    KMenuDivider()
                    FamilyShareItems(family: family)
                }
                KMenuDivider()
            }
            let summaries = coordinator.localFonts.filter { keys.contains($0.key) }
            let excluded = !summaries.isEmpty && summaries.allSatisfy(\.excluded)
            KMenuButton(excluded ? L10n.t("Wel syncen", "Sync again") : L10n.t("Niet syncen", "Don't sync")) {
                coordinator.setExcluded(keys, !excluded)
            }
        }
        if !family.representative.path.isEmpty {
            if !keys.isEmpty { KMenuDivider() }
            KMenuButton(L10n.t("Toon in Finder", "Show in Finder")) {
                NSWorkspace.shared.activateFileViewerSelecting(family.fonts.filter { !$0.path.isEmpty }.map { URL(fileURLWithPath: $0.path) })
            }
        }
        if keys.isEmpty {
            KMenuNote(family.representative.source == .adobe
                      ? L10n.t("Adobe Fonts beheer je in Creative Cloud.", "Adobe Fonts are managed in Creative Cloud.")
                      : L10n.t("Dit font beheert Typesetter niet; je kunt het wel bekijken.", "Typesetter doesn't manage this font; you can still view it."))
        }
    }
}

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
                Text(family.name).font(KFont.body(14, weight: isSelected ? 600 : 500)).foregroundStyle(KColor.ink).lineLimit(1)
                    .frame(minWidth: 60, alignment: .leading)
                    .layoutPriority(2)
                Text(family.fonts.count == 1 ? family.fonts[0].style
                     : L10n.t("\(family.fonts.count) stijlen", "\(family.fonts.count) styles"))
                    .kText(.small, KColor.inkMuted)
                    .lineLimit(1)
                    .layoutPriority(1)
                Spacer(minLength: 8)
                buttons(active: active)
            }
            // Het voorbeeld links; rechts, onder de knoppen, de labels (bron, klant, variabel).
            HStack(alignment: .top, spacing: 12) {
                SpecimenText(text: sample.isEmpty ? family.name : sample, font: representative, size: size, dimmed: !active)
                    .frame(minWidth: 120, alignment: .leading)
                    .padding(.leading, 28)
                Spacer(minLength: 0)
                ViewThatFits(in: .horizontal) {
                    pills(all: true)
                    pills(all: false)
                    EmptyView()
                }
                .layoutPriority(1)
                .padding(.top, 2)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background {
            if hovering && !isSelected { RoundedRectangle(cornerRadius: 14, style: .continuous).fill(KColor.hover.opacity(0.6)) }
        }
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture { selected = representative }
        .kContextMenu { FamilyActionItems(family: family) }
    }
    /// Knoppen op vaste plekken, zodat ze in elke regel onder elkaar staan. Wat bij een font niet kan, laat een lege plek.
    private func buttons(active: Bool) -> some View {
        let managed = !family.managedKeys.isEmpty
        return HStack(spacing: FamilyRowSlots.spacing) {
            if coordinator.teams.contains(where: { $0.available && $0.canWrite }) {
                FamilyRowSlots.slot {
                    if managed {
                        KIconMenu(systemImage: family.fonts.contains { !$0.teamIDs.isEmpty } ? "person.2.fill" : "person.2",
                                  help: L10n.t("Delen met team", "Share with team")) {
                            FamilyShareItems(family: family)
                        }
                    }
                }
            }
            FamilyRowSlots.slot {
                if managed {
                    KIconMenu(systemImage: "square.and.arrow.up", help: L10n.t("Exporteren", "Export")) {
                        FamilyExportItems(family: family)
                    }
                }
            }
            FamilyRowSlots.slot {
                KIconMenu(systemImage: "ellipsis", help: L10n.t("Meer", "More")) {
                    FamilyActionItems(family: family, all: false)
                }
            }
            FamilyRowSlots.trailing(compare: CompareToggle(isOn: compare.contains(family.representative.id), disabled: compare.isFull) {
                compare.toggle(family.representative.id)
            }, switch: ActiveSwitch(isOn: active, keys: family.managedKeys))
        }
    }

    /// "Variabel", klant of team, en de bron. Zonder `all` alleen de klant of het team.
    /// De bron (My fonts, System) staat altijd helemaal rechts, zodat die in elke regel op dezelfde plek staat;
    /// wat er soms bij komt, schuift er links naast.
    private func pills(all: Bool) -> some View {
        HStack(spacing: 10) {
            if all && family.fonts.contains(where: \.variable) { SourcePill(text: L10n.t("Variabel", "Variable"), tone: .outline) }
            if let client = family.fonts.compactMap(\.client).first {
                SourcePill(text: client, tone: .success, icon: "folder.fill")
            } else if let team = family.fonts.flatMap(\.teamIDs).first {
                SourcePill(text: coordinator.teamName(team), tone: .success, icon: "person.2.fill")
            } else if !all {
                ForEach(family.sources, id: \.self) { SourcePill(text: SourcePill.title($0), tone: SourcePill.tone($0)) }
            }
            if all {
                ForEach(family.sources, id: \.self) { SourcePill(text: SourcePill.title($0), tone: SourcePill.tone($0)) }
            }
        }
    }
}

/// Vaste plekken voor de knoppen rechts in de lijst, zodat ze in elke regel precies onder elkaar staan.
enum FamilyRowSlots {
    static let spacing: CGFloat = 6

    static func slot<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        content().frame(width: 32, height: 32)
    }

    /// Vergelijken en aan/uit; zonder schakelaar blijft zijn plek leeg.
    static func trailing(compare: CompareToggle, switch toggle: ActiveSwitch?) -> some View {
        HStack(spacing: spacing) {
            compare.frame(width: 32, height: 32)
            Group {
                if let toggle { toggle } else { Color.clear }
            }
            .frame(width: 40, height: 32)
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
            FamilyRowSlots.trailing(compare: CompareToggle(isOn: compare.contains(font.id), disabled: compare.isFull) { compare.toggle(font.id) },
                                    switch: ActiveSwitch(isOn: catalog.isActive(font), keys: font.managedKey.map { [$0] } ?? []))
        }
        .padding(.leading, 42)
        .padding(.trailing, 14)
        .padding(.vertical, 9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            if selected == font {
                RoundedRectangle(cornerRadius: 12, style: .continuous).fill(KColor.card.opacity(0.7)).padding(.horizontal, 6)
            } else if hovering {
                RoundedRectangle(cornerRadius: 12, style: .continuous).fill(KColor.hover.opacity(0.6)).padding(.horizontal, 6)
            }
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
    /// Een andere stijl van deze familie kiezen.
    var select: (CatalogFont) -> Void = { _ in }
    @State private var details: FontDetails?
    @State private var showAllLanguages = false
    @State private var showAllStyles = false

    private var specimen: String {
        sample.isEmpty ? "Aa Bb Cc Dd Ee\nabcdefghijklm\nnopqrstuvwxyz\n0123456789 &?!" : sample
    }

    var body: some View {
        ScrollViewReader { proxy in
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                hero
                mainButtons
                if !sample.isEmpty { specimenBox }
                styles

                section(L10n.t("Op deze Mac", "On this Mac")) { activeCard(exportKey) }

                section(L10n.t("Meer", "More")) { actions }.id("actions")

                if let d = details {
                    section(L10n.t("Over dit font", "About this font")) { infoRows(d) }
                    languages(d)
                    license(d)
                } else {
                    ProgressView().controlSize(.small)
                }
            }
            .padding(.horizontal, 26)
            .padding(.top, 26)
            .padding(.bottom, 24)
        }
        .scrollIndicators(.never)
        .onAppear {
            // Alleen voor schermafbeeldingen in de automatische test.
            if ProcessInfo.processInfo.environment["TYPESETTER_DEMO_PANEL_SCROLL"] == "1" {
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { proxy.scrollTo("actions", anchor: .top) }
            }
        }
        }
        .task(id: font.id) {
            let font = self.font
            details = nil
            details = await Task.detached { FontDetails.read(font) }.value
        }
    }

    // MARK: Bovenaan

    private var familyFonts: [CatalogFont] {
        CatalogFamily.group(catalog.fonts.filter { $0.family == font.family }).first?.fonts ?? [font]
    }

    /// De letters groot in het font zelf, de naam en in één regel wat het is.
    private var hero: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let ns = FontPreview.font(postScriptName: font.postScriptName, family: font.family, covering: "Ag", size: 120) {
                // Altijd even hoog, zodat de rest van het paneel niet verspringt als je een ander font kiest.
                Text("Ag")
                    .font(Font(ns))
                    .foregroundStyle(KColor.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.3)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .frame(height: 150, alignment: .leading)
                    .clipped()
                    .padding(.bottom, 8)
                    .accessibilityHidden(true)
            } else {
                Color.clear.frame(height: 158)
            }
            Text(font.family)
                .font(KFont.display(24, weight: 600))
                .tracking(-0.4)
                .foregroundStyle(KColor.ink)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
            Text(subtitle).kText(.small, KColor.inkMuted).fixedSize(horizontal: false, vertical: true)
        }
    }

    private var subtitle: String {
        var parts = font.kind == .unknown ? [] : [kindTitle]
        let count = familyFonts.count
        parts.append(count == 1 ? font.style : L10n.t("\(count) stijlen", "\(count) styles"))
        if familyFonts.contains(where: \.variable) { parts.append(L10n.t("variabel", "variable")) }
        if let client = font.client { parts.append(client) }
        parts.append(SourcePill.title(font.source))
        return parts.filter { !$0.isEmpty }.joined(separator: " · ")
    }

    /// Delen met team en exporteren: de twee dingen die je het vaakst doet, als knoppen bovenaan.
    @ViewBuilder
    private var mainButtons: some View {
        let familyKeys = coordinator.localFonts.filter { $0.family == font.family }
        let key = exportKey ?? ""
        // Altijd op dezelfde plek; bij fonts die Typesetter niet beheert (systeem, Adobe) grijs.
        HStack(spacing: 8) {
                if coordinator.teams.contains(where: { $0.available && $0.canWrite }) {
                    let inTeams = Set(familyKeys.first?.teamIDs ?? []).filter { id in familyKeys.allSatisfy { $0.teamIDs.contains(id) } }
                    KLabelMenu(help: inTeams.isEmpty ? L10n.t("De hele familie, voor iedereen in het team", "The whole family, for everyone in the team")
                                                     : L10n.t("Gedeeld met \(inTeams.map { coordinator.teamName($0) }.sorted().joined(separator: ", "))",
                                                              "Shared with \(inTeams.map { coordinator.teamName($0) }.sorted().joined(separator: ", "))")) {
                        InspectorButton(systemImage: inTeams.isEmpty ? "person.2" : "person.2.fill", title: L10n.t("Delen met team", "Share with team"))
                    } content: {
                        TeamMenuItems(keys: familyKeys.map(\.key), inTeams: inTeams, displayName: font.family)
                    }
                }
                KLabelMenu(help: L10n.t("Als bestanden of zip, bijvoorbeeld voor een klant", "As files or zip, for example for a client")) {
                    InspectorButton(systemImage: "square.and.arrow.up", title: L10n.t("Exporteren", "Export"))
                } content: {
                    KMenuSection(font.displayName) { ExportMenuItems(keys: [key], name: font.displayName) }
                    if familyKeys.count > 1 {
                        KMenuDivider()
                        KMenuSection(L10n.t("Hele familie (\(familyKeys.count))", "Whole family (\(familyKeys.count))")) {
                            KMenuButton(L10n.t("Als bestanden…", "As files…")) { coordinator.export(familyKeys.map(\.key), name: font.family, asZip: false) }
                            KMenuButton(L10n.t("Als zip…", "As zip…")) { coordinator.export(familyKeys.map(\.key), name: font.family, asZip: true) }
                        }
                    }
                }
        }
        .disabled(exportKey == nil)
        .opacity(exportKey == nil ? 0.45 : 1)
        .help(exportKey == nil ? L10n.t("Dit font regelt macOS of een andere app; delen en exporteren kan alleen met je eigen fonts.",
                                        "macOS or another app manages this font; you can only share and export your own fonts.") : "")
    }

    /// De stijlen van de familie, elk in zijn eigen letter. Klik om die stijl te kiezen.
    @ViewBuilder
    private var styles: some View {
        let all = familyFonts
        if all.count > 1 {
            let limit = 12
            let shown = showAllStyles ? all : Array(all.prefix(limit))
            VStack(alignment: .leading, spacing: 0) {
                Text(L10n.t("Stijlen", "Styles")).kText(.caption, KColor.inkMuted).padding(.bottom, 4)
                ForEach(shown) { style in
                    StyleRow(font: style, isSelected: style == font, isActive: catalog.isActive(style)) { select(style) }
                }
                if all.count > limit {
                    Button(showAllStyles ? L10n.t("Minder", "Less") : L10n.t("Alle \(all.count) stijlen", "All \(all.count) styles")) {
                        showAllStyles.toggle()
                    }
                    .buttonStyle(.kinsmen(.ghost, .sm))
                    .padding(.top, 6)
                }
            }
        }
    }

    private func activeCard(_ key: String?) -> some View {
        let on = catalog.isActive(font)
        let summary = key.flatMap { key in coordinator.localFonts.first { $0.key == key } }
        return VStack(alignment: .leading, spacing: 14) {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(on ? L10n.t("Aan op deze Mac", "On on this Mac") : L10n.t("Uit op deze Mac", "Off on this Mac")).kText(.bodyMedium)
                Text(key == nil ? L10n.t("Dit font regelt macOS of een andere app; Typesetter laat het met rust.",
                                         "macOS or another app manages this font; Typesetter leaves it alone.")
                     : on ? L10n.t("Staat in al je apps.", "Available in all your apps.")
                        : L10n.t("Alleen hier te zien. Blijft in je bibliotheek en op je andere Mac.",
                                 "Only visible here. Stays in your library and on your other Mac."))
                    .kText(.caption, KColor.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            ActiveSwitch(isOn: on, keys: key.map { [$0] } ?? [])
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
                KSwitch(isOn: Binding(get: { !summary.excluded }, set: { coordinator.setExcluded(summary.key, !$0) }))
            }
        }
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(KColor.card))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(KColor.line, lineWidth: 1))
    }

    /// Een blok met een klein kopje erboven.
    private func section<Content: View>(_ title: String, @ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).kText(.subheading, KColor.inkMuted).padding(.horizontal, 4)
            content()
        }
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
        font.managedKey ?? coordinator.localFonts.first { $0.key.split(separator: "+").contains { $0 == font.postScriptName } }?.key
    }

    /// Wat je met dit font kunt: elke keuze een eigen regel met uitleg, zodat het duidelijk is wat er gebeurt.
    private var actions: some View {
        KCard(padding: 6) {
            KActionRow(systemImage: "character.textbox", title: L10n.t("Alle tekens", "All characters"),
                       detail: L10n.t("Bekijk elk teken in dit font", "See every character in this font"), perform: showCharacters)
            KActionRow(systemImage: isCompared ? "checkmark" : "square.split.2x1",
                       title: isCompared ? L10n.t("Wordt vergeleken", "Being compared") : L10n.t("Vergelijken", "Compare"),
                       detail: isCompared ? L10n.t("Klik om weg te halen uit de vergelijking", "Click to remove from the comparison")
                                          : compareFull ? L10n.t("Er staan al 4 fonts klaar", "4 fonts are already chosen")
                                                        : L10n.t("Naast andere fonts zetten", "Put side by side with other fonts"),
                       perform: toggleCompare)
                .disabled(compareFull && !isCompared)
            if font.source == .adobe {
                KActionRow(systemImage: "a.square", title: L10n.t("Open Creative Cloud", "Open Creative Cloud"),
                           detail: L10n.t("Adobe Fonts beheer je daar", "Adobe Fonts are managed there"), perform: {
                    if let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.adobe.acc.AdobeCreativeCloud") {
                        NSWorkspace.shared.openApplication(at: app, configuration: .init())
                    }
                })
            } else if !font.path.isEmpty {
                KActionRow(systemImage: "folder", title: L10n.t("Toon in Finder", "Show in Finder"),
                           detail: L10n.t("Het bestand op deze Mac", "The file on this Mac"), perform: {
                    NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: font.path)])
                })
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

/// Een knop in het paneel rechts: pictogram en tekst op een witte pil met een dunne lijn.
struct InspectorButton: View {
    let systemImage: String
    let title: String
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: systemImage).font(.system(size: 12, weight: .medium))
            Text(title).font(KFont.body(13, weight: 500)).lineLimit(1).minimumScaleFactor(0.8)
        }
        .foregroundStyle(KColor.ink)
        .padding(.horizontal, 10)
        .frame(maxWidth: .infinity)
        .frame(height: 34)
        .background(Capsule().fill(hovering ? KColor.surfaceHover : KColor.card))
        .overlay(Capsule().strokeBorder(KColor.line, lineWidth: 1))
        .contentShape(Capsule())
        .onHover { hovering = $0 }
    }
}

/// Een stijl in het paneel rechts: de naam in die stijl zelf.
struct StyleRow: View {
    let font: CatalogFont
    let isSelected: Bool
    let isActive: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        let name = font.style.isEmpty ? font.displayName : font.style
        Button(action: action) {
            HStack(spacing: 8) {
                Circle().fill(isSelected ? KColor.signal : .clear).frame(width: 6, height: 6)
                Group {
                    if let ns = FontPreview.font(postScriptName: font.postScriptName, family: font.family, covering: name, size: 17) {
                        Text(name).font(Font(ns))
                    } else {
                        Text(name).font(KFont.body(14))
                    }
                }
                .foregroundStyle(isActive ? KColor.ink : KColor.inkMuted)
                .lineLimit(1)
                Spacer(minLength: 6)
                if !isActive { Text(L10n.t("uit", "off")).kText(.caption, KColor.inkMuted) }
            }
            .padding(.vertical, 7)
            .padding(.trailing, 4)
            .background(hovering ? KColor.hover.opacity(0.5) : .clear)
            .contentShape(Rectangle())
            .overlay(alignment: .bottom) { Rectangle().fill(KColor.line).frame(height: 1) }
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
#endif
