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

    func show(coordinator: SyncCoordinator) {
        if window == nil {
            let host = NSHostingController(rootView: LibraryView()
                .environmentObject(coordinator)
                .environmentObject(catalog))
            let w = NSWindow(contentViewController: host)
            w.title = L10n.t("Typesetter – bibliotheek", "Typesetter – library")
            w.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
            w.titlebarAppearsTransparent = true
            let screen = NSScreen.main?.visibleFrame.size ?? NSSize(width: 1440, height: 900)
            w.setContentSize(NSSize(width: min(1120, screen.width - 40), height: min(720, screen.height - 40)))
            w.minSize = NSSize(width: 900, height: 560)
            w.isReleasedWhenClosed = false
            w.setFrameAutosaveName("TypesetterLibrary")
            w.delegate = self
            if w.frame.origin == .zero { w.center() }
            window = w
            catalog.reload()
        }
        catalog.update(localFonts: coordinator.localFonts)
        // Zolang het venster open is: met icoon in het Dock en in ⌘-Tab.
        NSApp.setActivationPolicy(.regular)
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }

    func windowWillClose(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
    }
}

struct LibraryView: View {
    @EnvironmentObject private var coordinator: SyncCoordinator
    @EnvironmentObject private var catalog: FontCatalog
    @State private var filter = CatalogFilter()
    @State private var sample = ""
    @State private var size: Double = 28
    @State private var selected: CatalogFont?
    @State private var expanded: Set<String> = []

    var body: some View {
        let families = filter.apply(catalog.fonts)
        HStack(spacing: 0) {
            LibrarySidebar(filter: $filter)
                .frame(width: 200)
            Rectangle().fill(KColor.line).frame(width: 1)
            VStack(alignment: .leading, spacing: 12) {
                toolbar
                Text(countText(families))
                    .kText(.caption, KColor.inkMuted)
                    .padding(.horizontal, 4)
                list(families)
            }
            .padding(16)
            .frame(minWidth: 380, maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .layoutPriority(1)
            Rectangle().fill(KColor.line).frame(width: 1)
            Group {
                if let selected {
                    FontDetailPanel(font: selected, sample: sample)
                        .id(selected.id)
                } else {
                    KEmptyState(systemImage: "textformat", title: L10n.t("Kies een font", "Choose a font"),
                                text: L10n.t("Klik op een font of familie om alles erover te zien.",
                                             "Click a font or family to see everything about it."))
                        .padding(24)
                }
            }
            .frame(width: 300)
            .frame(maxHeight: .infinity, alignment: .top)
            .clipped()
        }
        .background(KColor.page)
        .tint(KColor.ink)
        .onChange(of: coordinator.report) { catalog.update(localFonts: coordinator.localFonts) }
        .onChange(of: catalog.fonts) { selectFromEnvironmentOnce() }
    }

    // MARK: Werkbalk

    private var toolbar: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                KSearchField(placeholder: L10n.t("Zoek op naam, familie of klant", "Search name, family or client"),
                             text: $filter.search)
                HStack(spacing: 8) {
                    Image(systemName: "character.cursor.ibeam").foregroundStyle(KColor.inkMuted)
                    TextField("", text: $sample, prompt: Text(L10n.t("Eigen voorbeeldtekst", "Your sample text")).foregroundStyle(KColor.inkMuted))
                        .textFieldStyle(.plain)
                        .font(KFont.body(14))
                }
                .padding(.horizontal, 16)
                .frame(height: 40)
                .background(Capsule().fill(KColor.card))
                .overlay(Capsule().strokeBorder(KColor.line, lineWidth: 1))
                HStack(spacing: 6) {
                    Image(systemName: "textformat.size.smaller").foregroundStyle(KColor.inkMuted)
                    Slider(value: $size, in: 12...96)
                        .frame(width: 90)
                        .controlSize(.small)
                    Text("\(Int(size)) pt").kText(.caption, KColor.inkMuted).frame(width: 38, alignment: .trailing)
                }
                .fixedSize()
            }
            ScrollView(.horizontal, showsIndicators: false) {
                KindChips(kind: $filter.kind)
            }
        }
    }

    // MARK: Lijst

    @ViewBuilder
    private func list(_ families: [CatalogFamily]) -> some View {
        if catalog.fonts.isEmpty && catalog.loading {
            VStack(spacing: 10) {
                ProgressView().controlSize(.small)
                Text(L10n.t("Fonts inlezen…", "Reading fonts…")).kText(.small, KColor.inkMuted)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if families.isEmpty {
            KEmptyState(systemImage: "magnifyingglass", title: L10n.t("Niets gevonden", "Nothing found"), text: "")
                .frame(maxHeight: .infinity)
        } else {
            KCard(padding: 4) {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(families) { family in
                            LibraryFamilyRow(family: family, sample: sample, size: size,
                                             isExpanded: expandedBinding(family.name),
                                             selected: $selected)
                            if expanded.contains(family.name) && family.fonts.count > 1 {
                                ForEach(family.fonts) { font in
                                    LibraryFontRow(font: font, sample: sample, size: size, selected: $selected)
                                }
                            }
                            Rectangle().fill(KColor.line).frame(height: 1).padding(.horizontal, 8)
                        }
                    }
                }
            }
            .frame(maxHeight: .infinity)
        }
    }

    private func expandedBinding(_ name: String) -> Binding<Bool> {
        Binding(get: { expanded.contains(name) },
                set: { if $0 { expanded.insert(name) } else { expanded.remove(name) } })
    }

    private func countText(_ families: [CatalogFamily]) -> String {
        let fonts = families.reduce(0) { $0 + $1.fonts.count }
        let familyText = families.count == 1 ? L10n.t("1 familie", "1 family") : L10n.t("\(families.count) families", "\(families.count) families")
        return L10n.t("\(L10n.fonts(fonts)) in \(familyText)", "\(L10n.fonts(fonts)) in \(familyText)")
    }

    /// Alleen voor schermafbeeldingen in de automatische test: een familie kiezen.
    @State private var didSelectFromEnvironment = false
    private func selectFromEnvironmentOnce() {
        guard !didSelectFromEnvironment,
              let name = ProcessInfo.processInfo.environment["TYPESETTER_LIBRARY_SELECT"],
              let family = CatalogFamily.group(catalog.fonts.filter { $0.family == name }).first else { return }
        didSelectFromEnvironment = true
        selected = family.representative
        expanded.insert(name)
    }
}

// MARK: - Zijbalk

struct LibrarySidebar: View {
    @EnvironmentObject private var coordinator: SyncCoordinator
    @EnvironmentObject private var catalog: FontCatalog
    @Binding var filter: CatalogFilter

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 2) {
                Text(L10n.t("Bibliotheek", "Library"))
                    .kText(.section)
                    .padding(.horizontal, 10)
                    .padding(.top, 28)
                    .padding(.bottom, 12)
                item(.all, "textformat", L10n.t("Alle fonts", "All fonts"), catalog.fonts.count)
                item(.source(.mine), "person", L10n.t("Mijn fonts", "My fonts"), count { $0.source == .mine })
                if !coordinator.teams.isEmpty {
                    item(.team(nil), "person.2", L10n.t("Team", "Team"), count { !$0.teamIDs.isEmpty })
                }
                item(.source(.system), "apple.logo", L10n.t("Systeem", "System"), count { $0.source == .system })
                item(.source(.adobe), "a.square", "Adobe Fonts", count { $0.source == .adobe })
                item(.source(.other), "tray", L10n.t("Overig", "Other"), count { $0.source == .other })

                let clients = Array(Set(catalog.fonts.compactMap(\.client))).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
                if !clients.isEmpty {
                    KSubheading(L10n.t("Klanten", "Clients")).padding(.top, 14).padding(.horizontal, 10)
                    ForEach(clients, id: \.self) { client in
                        item(.client(client), "folder", client, count { $0.client == client })
                    }
                }

                let collections = (coordinator.report?.collections ?? [:]).sorted { $0.key.localizedStandardCompare($1.key) == .orderedAscending }
                if !collections.isEmpty {
                    KSubheading(L10n.t("Collecties", "Collections")).padding(.top, 14).padding(.horizontal, 10)
                    ForEach(collections, id: \.key) { entry in
                        let scope = CatalogFilter.Scope.collection(name: entry.key, members: entry.value)
                        item(scope, "square.stack", entry.key,
                             count { CatalogFilter(scope: scope).matches($0) })
                    }
                }
            }
            .padding(.horizontal, 10)
            .padding(.bottom, 16)
        }
    }

    private func count(_ predicate: (CatalogFont) -> Bool) -> Int { catalog.fonts.filter(predicate).count }

    private func item(_ scope: CatalogFilter.Scope, _ icon: String, _ title: String, _ count: Int) -> some View {
        SidebarItem(icon: icon, title: title, count: count, isSelected: filter.scope == scope) {
            filter.scope = scope
        }
    }
}

struct SidebarItem: View {
    let icon: String
    let title: String
    let count: Int
    let isSelected: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .font(.system(size: 13, weight: .medium))
                    .frame(width: 18)
                Text(title).font(KFont.body(13, weight: 500)).lineLimit(1)
                Spacer(minLength: 4)
                Text("\(count)").font(KFont.body(12, weight: 500)).monospacedDigit()
                    .foregroundStyle(isSelected ? KColor.page.opacity(0.7) : KColor.inkMuted)
            }
            .foregroundStyle(isSelected ? KColor.page : KColor.ink)
            .padding(.horizontal, 10)
            .frame(height: 32)
            .background(Capsule().fill(isSelected ? KColor.ink : hovering ? KColor.hover : .clear))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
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
                let isOn = kind == value
                Button { kind = value } label: {
                    Text(title)
                        .font(KFont.body(12, weight: 500))
                        .fixedSize()
                        .foregroundStyle(isOn ? KColor.page : KColor.ink)
                        .padding(.horizontal, 12)
                        .frame(height: 28)
                        .background(Capsule().fill(isOn ? KColor.ink : KColor.card))
                        .overlay(Capsule().strokeBorder(isOn ? KColor.ink : KColor.line, lineWidth: 1))
                }
                .buttonStyle(.plain)
            }
        }
    }
}

// MARK: - Regels

/// Klein label met de bron van een font.
struct SourceBadge: View {
    let text: String

    var body: some View {
        Text(text)
            .font(KFont.body(11, weight: 500))
            .foregroundStyle(KColor.inkMuted)
            .padding(.horizontal, 8)
            .frame(height: 20)
            .background(Capsule().fill(KColor.raise))
    }

    static func title(_ source: FontSource) -> String {
        switch source {
        case .mine: return L10n.t("Mijn fonts", "My fonts")
        case .system: return L10n.t("Systeem", "System")
        case .adobe: return "Adobe Fonts"
        case .other: return L10n.t("Overig", "Other")
        }
    }
}

/// Voorbeeldregel in het font zelf; valt terug op de gewone letter als het font de tekens niet heeft.
struct SpecimenText: View {
    let text: String
    let font: CatalogFont
    let size: Double

    var body: some View {
        if let ns = FontPreview.font(postScriptName: font.postScriptName, family: "", covering: text, size: CGFloat(size)) {
            Text(text).font(Font(ns)).foregroundStyle(KColor.ink).lineLimit(1)
        } else {
            HStack(spacing: 6) {
                Text(text).font(KFont.body(min(size, 20))).foregroundStyle(KColor.inkMuted).lineLimit(1)
                Text(L10n.t("(geen voorbeeld: tekens ontbreken)", "(no preview: characters missing)"))
                    .kText(.caption, KColor.inkMuted)
            }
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
    @State private var hovering = false

    var body: some View {
        let isSelected = selected?.family == family.name
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                if family.fonts.count > 1 {
                    KDisclosureButton(isExpanded: $isExpanded)
                } else {
                    Color.clear.frame(width: 24, height: 24)
                }
                Text(family.name).font(KFont.body(13, weight: 600)).foregroundStyle(KColor.ink).lineLimit(1)
                Text(family.fonts.count == 1 ? family.fonts[0].style
                     : L10n.t("\(family.fonts.count) stijlen", "\(family.fonts.count) styles"))
                    .kText(.caption, KColor.inkMuted)
                    .lineLimit(1)
                Spacer(minLength: 8)
                ForEach(family.sources, id: \.self) { SourceBadge(text: SourceBadge.title($0)) }
                if let client = family.fonts.compactMap(\.client).first {
                    SourceBadge(text: client)
                } else if let team = family.fonts.flatMap(\.teamIDs).first {
                    SourceBadge(text: coordinator.teamName(team))
                }
                if family.fonts.contains(where: \.variable) { SourceBadge(text: L10n.t("Variabel", "Variable")) }
            }
            SpecimenText(text: sample.isEmpty ? family.name : sample, font: family.representative, size: size)
                .padding(.leading, 32)
                .padding(.bottom, 4)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
            .fill(isSelected ? KColor.press : hovering ? KColor.hover : .clear))
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture { selected = family.representative }
    }
}

struct LibraryFontRow: View {
    let font: CatalogFont
    let sample: String
    let size: Double
    @Binding var selected: CatalogFont?
    @State private var hovering = false

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(font.style.isEmpty ? font.displayName : font.style).kText(.caption, KColor.inkMuted)
            SpecimenText(text: sample.isEmpty ? font.displayName : sample, font: font, size: max(12, size * 0.75))
        }
        .padding(.leading, 40)
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
            .fill(selected == font ? KColor.press : hovering ? KColor.hover : .clear))
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture { selected = font }
    }
}

// MARK: - Details

struct FontDetailPanel: View {
    @EnvironmentObject private var coordinator: SyncCoordinator
    let font: CatalogFont
    let sample: String
    @State private var details: FontDetails?
    @State private var showAllLanguages = false

    private var specimen: String {
        sample.isEmpty ? "Aa Bb Cc Dd Ee\nabcdefghijklm\nnopqrstuvwxyz\n0123456789 &?!" : sample
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(font.displayName).kText(.heading).fixedSize(horizontal: false, vertical: true)
                    Text("\(font.family) · \(font.style)").kText(.small, KColor.inkMuted)
                }
                .padding(.top, 28)

                HStack(spacing: 6) {
                    SourceBadge(text: SourceBadge.title(font.source))
                    if let client = font.client { SourceBadge(text: client) }
                    if font.variable { SourceBadge(text: L10n.t("Variabel", "Variable")) }
                }

                KCard {
                    if let ns = FontPreview.font(postScriptName: font.postScriptName, family: "",
                                                 covering: specimen.replacingOccurrences(of: "\n", with: ""), size: 34) {
                        Text(specimen).font(Font(ns)).foregroundStyle(KColor.ink)
                            .fixedSize(horizontal: false, vertical: true)
                            .textSelection(.enabled)
                    } else {
                        Text(L10n.t("Dit font heeft niet alle tekens voor een voorbeeld (bijvoorbeeld een symboolfont).",
                                    "This font doesn't have all characters for a preview (for example a symbol font)."))
                            .kText(.small, KColor.inkMuted)
                    }
                }

                actions

                if let d = details {
                    KCard(padding: 4) {
                        row(L10n.t("PostScript-naam", "PostScript name"), font.postScriptName)
                        row(L10n.t("Versie", "Version"), d.version)
                        row(L10n.t("Maker", "Foundry"), d.manufacturer)
                        row(L10n.t("Ontwerper", "Designer"), d.designer)
                        row(L10n.t("Soort", "Kind"), kindTitle)
                        row(L10n.t("Variabel", "Variable"), d.axes.joined(separator: ", "))
                        row(L10n.t("Tekens", "Glyphs"), d.glyphCount > 0 ? "\(d.glyphCount)" : "")
                        row(L10n.t("Formaat", "Format"), d.format)
                        row(L10n.t("Grootte", "Size"), d.fileSize.map { ByteCountFormatter.string(fromByteCount: $0, countStyle: .file) } ?? "")
                        row(L10n.t("Bestand", "File"), font.source == .adobe ? L10n.t("verborgen (Adobe)", "hidden (Adobe)") : font.path)
                    }
                    if !d.languages.isEmpty {
                        KSubheading(L10n.t("Talen (\(d.languages.count))", "Languages (\(d.languages.count))"))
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
                    if !d.license.isEmpty || d.licenseURL != nil || !d.copyright.isEmpty {
                        KSubheading(L10n.t("Licentie", "License"))
                        if !d.copyright.isEmpty { Text(d.copyright).kText(.caption, KColor.inkMuted).fixedSize(horizontal: false, vertical: true) }
                        if !d.license.isEmpty {
                            Text(d.license).kText(.caption, KColor.inkMuted).lineLimit(8).fixedSize(horizontal: false, vertical: true)
                        }
                        if let url = d.licenseURL { Link(url.absoluteString, destination: url).font(KFont.body(12)) }
                    }
                } else {
                    ProgressView().controlSize(.small)
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 20)
        }
        .task {
            let font = self.font
            details = await Task.detached { FontDetails.read(font) }.value
        }
    }

    /// Exporteren kan bij fonts die Typesetter beheert (eigen fonts en teamfonts).
    private var exportKey: String? {
        coordinator.localFonts.first { $0.key.split(separator: "+").contains { $0 == font.postScriptName } }?.key
    }

    @ViewBuilder
    private var actions: some View {
        HStack(spacing: 8) {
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
    private func row(_ label: String, _ value: String) -> some View {
        if !value.isEmpty {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(label).kText(.caption, KColor.inkMuted).frame(width: 96, alignment: .leading)
                Text(value).kText(.small).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
        }
    }
}
#endif
