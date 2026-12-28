#if os(macOS)
import AppKit
import CoreText
import SwiftUI
import TypesetterCore

// Google Fonts in Typesetter: alle families doorzoeken, met een voorbeeld in het font zelf, en met één klik
// toevoegen aan je bibliotheek. De lijst zet GitHub elke week klaar (typesetter-releases/google-fonts.json);
// de fontbestanden komen van Google (fonts.gstatic.com). Er is geen sleutel nodig in de app.

/// Haalt de lijst op, laadt voorbeelden en voegt families toe.
@MainActor
final class GoogleFontsStore: ObservableObject {
    static let shared = GoogleFontsStore()

    enum State: Equatable { case idle, loading, ready, unavailable, failed(String) }

    @Published private(set) var catalog: GoogleFontsCatalog?
    @Published private(set) var state: State = .idle
    /// Families die nu worden toegevoegd.
    @Published private(set) var adding: Set<String> = []
    @Published var message: String?
    /// De melding is een fout (blijft dan langer staan, in het rood).
    @Published private(set) var messageIsError = false

    static let remote = URL(string: "https://raw.githubusercontent.com/kinsmencollective/typesetter-releases/main/google-fonts.json")!
    private let cacheFile: URL

    private init() {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("nl.kinsmen.typesetter", isDirectory: true)
        try? FileManager.default.createDirectory(at: caches, withIntermediateDirectories: true)
        cacheFile = caches.appendingPathComponent("google-fonts.json")
        // Voorbeelden en fonts komen via de gewone cache van macOS; geef die wat meer ruimte.
        URLCache.shared = URLCache(memoryCapacity: 32 << 20, diskCapacity: 256 << 20)
    }

    /// Demo-lijst voor de automatische test, behalve als die de echte lijst wil (`TYPESETTER_GOOGLE_REAL`).
    private var isDemo: Bool {
        let env = ProcessInfo.processInfo.environment
        return env["TYPESETTER_DEMO"] == "1" && env["TYPESETTER_GOOGLE_REAL"] != "1"
    }

    /// Leest de lijst: eerst wat er al is, en is die ouder dan een dag (of `force`) dan ook de nieuwste van GitHub.
    func load(force: Bool = false) async {
        if state == .loading { return }
        if isDemo {
            catalog = try? GoogleFontsCatalog.decode(Data(Self.demoJSON.utf8))
            state = catalog == nil ? .failed("demo") : .ready
            return
        }
        let fm = FileManager.default
        if catalog == nil, let data = try? Data(contentsOf: cacheFile), let cached = try? GoogleFontsCatalog.decode(data) {
            catalog = cached
            state = .ready
        }
        let age = (try? fm.attributesOfItem(atPath: cacheFile.path)[.modificationDate] as? Date).flatMap { $0 }
            .map { Date().timeIntervalSince($0) } ?? .infinity
        if !force, catalog != nil, age < 24 * 3600 { return }
        if catalog == nil { state = .loading }
        do {
            var request = URLRequest(url: Self.remote)
            request.cachePolicy = .reloadIgnoringLocalCacheData
            let (data, response) = try await URLSession.shared.data(for: request)
            if (response as? HTTPURLResponse)?.statusCode == 404 {
                if catalog == nil { state = .unavailable }
                return
            }
            let fresh = try GoogleFontsCatalog.decode(data)
            try? data.write(to: cacheFile, options: .atomic)
            catalog = fresh
            state = .ready
        } catch {
            SyncLog.write("Google Fonts-lijst niet geladen: \(error.localizedDescription)")
            if catalog == nil { state = .failed(error.localizedDescription) }
        }
    }

    // MARK: Voorbeelden

    /// Adres van het voorbeeld: met eigen tekst het hele Regular-bestand, anders het kleine bestand met alleen de
    /// tekens van de naam.
    func previewURL(_ family: GoogleFamily, full: Bool) -> URL? {
        guard let catalog, let path = full ? family.previewStyle?.path : (family.menu ?? family.previewStyle?.path) else { return nil }
        return catalog.url(path)
    }

    /// Wat al geladen is (blijft in het geheugen, zodat terugscrollen meteen werkt).
    nonisolated static func cachedPreview(_ url: URL) -> CTFontDescriptor? {
        previewCache.object(forKey: url.absoluteString as NSString)?.descriptor
    }

    /// Laadt een voorbeeld, buiten de hoofdthread. Hoogstens acht tegelijk, de laatst gevraagde eerst (dat is wat
    /// nu in beeld komt). Scrolt een regel uit beeld, dan stopt zijn download.
    nonisolated static func loadPreview(_ url: URL) async -> CTFontDescriptor? {
        if let cached = cachedPreview(url) { return cached }
        await previewGate.enter()
        defer { Task { await previewGate.leave() } }
        guard !Task.isCancelled, let data = try? await URLSession.shared.data(from: url).0,
              let descriptor = CTFontManagerCreateFontDescriptorFromData(data as CFData) else { return nil }
        previewCache.setObject(DescriptorBox(descriptor), forKey: url.absoluteString as NSString)
        return descriptor
    }

    private nonisolated static let previewGate = DownloadGate(limit: 8)
    private nonisolated static let previewCache: NSCache<NSString, DescriptorBox> = {
        let cache = NSCache<NSString, DescriptorBox>()
        cache.countLimit = 600
        return cache
    }()

    // MARK: Toevoegen

    /// Downloadt alle stijlen en zet ze in je Fonts-map, zoals "Fonts toevoegen…". Daarna gaan ze mee naar je andere Mac.
    func add(_ family: GoogleFamily, coordinator: SyncCoordinator, library: FontCatalog) async {
        guard let catalog, !adding.contains(family.name) else { return }
        adding.insert(family.name)
        defer { adding.remove(family.name) }
        let fm = FileManager.default
        let folder = fm.temporaryDirectory.appendingPathComponent("typesetter-google-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: folder) }
        do {
            try fm.createDirectory(at: folder, withIntermediateDirectories: true)
            for style in family.styles {
                guard let url = catalog.url(style.path) else { continue }
                let (data, response) = try await URLSession.shared.data(from: url)
                guard (response as? HTTPURLResponse).map({ (200..<300).contains($0.statusCode) }) ?? true,
                      CTFontManagerCreateFontDescriptorFromData(data as CFData) != nil else {
                    throw URLError(.cannotDecodeContentData)
                }
                try data.write(to: folder.appendingPathComponent(style.fileName(family: family.name)))
            }
        } catch {
            SyncLog.write("Google Font \(family.name) niet toegevoegd: \(error.localizedDescription)")
            messageIsError = true
            message = L10n.t("\(family.name) toevoegen is niet gelukt. Controleer je internet en probeer het nog eens.",
                             "Couldn't add \(family.name). Check your internet connection and try again.")
            return
        }
        let fonts = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Fonts")
        let result = await Task.detached { SyncCoordinator.install([folder], into: fonts) }.value
        SyncLog.write("Google Font \(family.name): \(result.added.count) toegevoegd, \(result.skipped.count) stonden er al")
        var added = Set(UserDefaults.standard.stringArray(forKey: "googleFontsAdded") ?? [])
        added.insert(family.name)
        UserDefaults.standard.set(Array(added), forKey: "googleFontsAdded")
        if !result.added.isEmpty {
            ActivityStore.shared.record(.google, L10n.t("\(family.name) toegevoegd", "\(family.name) added"),
                                        L10n.t("van Google Fonts", "from Google Fonts"), count: result.added.count)
        }
        messageIsError = false
        message = result.added.isEmpty
            ? L10n.t("\(family.name) stond al in je Fonts-map.", "\(family.name) was already in your Fonts folder.")
            : L10n.t("\(family.name) toegevoegd (\(L10n.fonts(result.added.count))). Gaat mee naar je andere Mac.",
                     "\(family.name) added (\(L10n.fonts(result.added.count))). Goes to your other Mac.")
        coordinator.syncNow(manual: true)
        library.reload()
    }

    // MARK: Demo (alleen voor schermafbeeldingen in de automatische test)

    /// Echte bestanden uit de openbare verzameling google/fonts op GitHub.
    private static let demoJSON = """
    {"generated":"2026-12-26T00:00:00Z","base":"https://raw.githubusercontent.com/google/fonts/main/ofl/","families":[
    {"n":"Roboto","c":"sans-serif","p":0,"d":7,"l":"OFL","a":["wdth","wght"],"s":[{"k":"regular","u":"roboto/Roboto%5Bwdth%2Cwght%5D.ttf"},{"k":"italic","u":"roboto/Roboto-Italic%5Bwdth%2Cwght%5D.ttf"}]},
    {"n":"Inter","c":"sans-serif","p":1,"d":6,"l":"OFL","a":["opsz","wght"],"s":[{"k":"regular","u":"inter/Inter%5Bopsz%2Cwght%5D.ttf"},{"k":"italic","u":"inter/Inter-Italic%5Bopsz%2Cwght%5D.ttf"}]},
    {"n":"Playfair Display","c":"serif","p":2,"d":5,"l":"OFL","a":["wght"],"s":[{"k":"regular","u":"playfairdisplay/PlayfairDisplay%5Bwght%5D.ttf"},{"k":"italic","u":"playfairdisplay/PlayfairDisplay-Italic%5Bwght%5D.ttf"}]},
    {"n":"Bebas Neue","c":"display","p":3,"d":4,"l":"OFL","s":[{"k":"regular","u":"bebasneue/BebasNeue-Regular.ttf"}]},
    {"n":"Space Grotesk","c":"sans-serif","p":4,"d":0,"l":"OFL","a":["wght"],"s":[{"k":"regular","u":"spacegrotesk/SpaceGrotesk%5Bwght%5D.ttf"}]},
    {"n":"JetBrains Mono","c":"monospace","p":5,"d":1,"l":"OFL","a":["wght"],"s":[{"k":"regular","u":"jetbrainsmono/JetBrainsMono%5Bwght%5D.ttf"},{"k":"italic","u":"jetbrainsmono/JetBrainsMono-Italic%5Bwght%5D.ttf"}]},
    {"n":"Caveat","c":"handwriting","p":6,"d":2,"l":"OFL","a":["wght"],"s":[{"k":"regular","u":"caveat/Caveat%5Bwght%5D.ttf"}]},
    {"n":"DM Serif Display","c":"serif","p":7,"d":3,"l":"OFL","s":[{"k":"regular","u":"dmserifdisplay/DMSerifDisplay-Regular.ttf"},{"k":"italic","u":"dmserifdisplay/DMSerifDisplay-Italic.ttf"}]},
    {"n":"Lobster","c":"display","p":8,"d":8,"l":"OFL","s":[{"k":"regular","u":"lobster/Lobster-Regular.ttf"}]}
    ]}
    """
}

/// Een CTFontDescriptor om tussen threads door te geven en te bewaren.
final class DescriptorBox: @unchecked Sendable {
    let descriptor: CTFontDescriptor
    init(_ descriptor: CTFontDescriptor) { self.descriptor = descriptor }
}

/// Laat hoogstens `limit` downloads tegelijk lopen; wie het laatst vraagt, is het eerst aan de beurt.
actor DownloadGate {
    private let limit: Int
    private var running = 0
    private var waiting: [CheckedContinuation<Void, Never>] = []

    init(limit: Int) { self.limit = limit }

    func enter() async {
        if running < limit {
            running += 1
            return
        }
        await withCheckedContinuation { waiting.append($0) }
    }

    func leave() {
        if let next = waiting.popLast() {
            next.resume()
        } else {
            running -= 1
        }
    }
}

/// Kleine melding die even onderin verschijnt.
struct GoogleToast: View {
    let text: String
    let isError: Bool
    let close: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: isError ? "exclamationmark.circle.fill" : "checkmark.circle.fill")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(isError ? KColor.dangerInk : KColor.successInk)
            Text(text).kText(.small).lineLimit(2)
            Button(action: close) { Image(systemName: "xmark").font(.system(size: 10, weight: .semibold)) }
                .buttonStyle(.plain)
                .foregroundStyle(KColor.inkMuted)
                .help(L10n.t("Sluiten", "Close"))
        }
        .padding(.leading, 14)
        .padding(.trailing, 16)
        .padding(.vertical, 10)
        .background(Capsule().fill(KColor.card))
        .overlay(Capsule().strokeBorder(KColor.line, lineWidth: 1))
        .shadow(color: .black.opacity(0.12), radius: 14, y: 4)
        .frame(maxWidth: 520)
    }
}

extension GoogleCategory {
    var title: String {
        switch self {
        case .sansSerif: return L10n.t("Schreefloos", "Sans")
        case .serif: return L10n.t("Schreef", "Serif")
        case .display: return "Display"
        case .handwriting: return L10n.t("Handschrift", "Handwriting")
        case .monospace: return "Mono"
        }
    }
}

/// Google Fonts in dezelfde indeling als je eigen fonts: links de lijst, rechts het gekozen font groot.
/// Is het venster smal, dan schuift het gekozen font als paneel over de lijst.
struct GoogleFontsPage: View {
    @EnvironmentObject private var coordinator: SyncCoordinator
    @EnvironmentObject private var library: FontCatalog
    @ObservedObject private var store = GoogleFontsStore.shared
    @Binding var search: String
    @State private var category: GoogleCategory?
    @State private var sort: GoogleFontsQuery.Sort = .popular
    @State private var sample = ""
    @State private var size: Double = 36
    /// De gefilterde lijst, alleen opnieuw berekend als zoeken, soort, volgorde of de lijst verandert.
    @State private var shown: [GoogleFamily] = []
    /// Familienamen die al op deze Mac staan (klein geschreven).
    @State private var installed: Set<String> = []
    /// Aangeklikte familie: alles erover in het paneel rechts.
    @State private var selected: GoogleFamily?

    var body: some View {
        GeometryReader { outer in
            let wide = outer.size.width >= 740
            let inspectorWidth: CGFloat = outer.size.width >= 1100 ? 380 : outer.size.width >= 900 ? 340 : 300
            HStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 14) {
                    header
                    toolbar
                    content
                        .frame(maxHeight: .infinity)
                }
                .padding(.horizontal, 28)
                .padding(.top, 22)
                // Vaste breedte: wat niet past wordt kleiner of valt weg, het duwt het paneel niet opzij.
                .frame(width: max(0, wide ? outer.size.width - inspectorWidth - 1 : outer.size.width), alignment: .topLeading)
                .frame(maxHeight: .infinity, alignment: .top)
                if wide {
                    Rectangle().fill(KColor.line).frame(width: 1)
                    detail
                        .frame(width: inspectorWidth)
                        .frame(maxHeight: .infinity)
                }
            }
            .overlay(alignment: .trailing) {
                if !wide, selected != nil {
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
        // Melding onderin, klein en rustig; verdwijnt vanzelf.
        .overlay(alignment: .bottom) {
            if let message = store.message {
                GoogleToast(text: message, isError: store.messageIsError) { store.message = nil }
                    .padding(.bottom, 16)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .task(id: message) {
                        try? await Task.sleep(for: .seconds(store.messageIsError ? 8 : 4))
                        if store.message == message { store.message = nil }
                    }
            }
        }
        .animation(.easeOut(duration: 0.2), value: store.message)
        .onAppear {
            installed = Set(library.fonts.map { $0.family.lowercased() })
            refresh()
        }
        .onChange(of: search) { refresh() }
        .onChange(of: category) { refresh() }
        .onChange(of: sort) { refresh() }
        .onChange(of: store.catalog?.generated) { refresh() }
        .onChange(of: library.fonts.count) { installed = Set(library.fonts.map { $0.family.lowercased() }) }
        .task {
            await store.load()
            // Alleen voor schermafbeeldingen in de automatische test: voorbeeldtekst, en een familie toevoegen.
            let env = ProcessInfo.processInfo.environment
            if let text = env["TYPESETTER_LIBRARY_SAMPLE"] { sample = text }
            if let name = env["TYPESETTER_LIBRARY_SELECT"] { selected = store.catalog?.families.first { $0.name == name } }
            if let name = env["TYPESETTER_DEMO_GOOGLE_ADD"], let family = store.catalog?.families.first(where: { $0.name == name }) {
                await store.add(family, coordinator: coordinator, library: library)
            }
        }
    }

    private func refresh() {
        shown = GoogleFontsQuery(search: search, category: category, sort: sort).apply(store.catalog?.families ?? [])
    }

    /// Zoals bij je eigen fonts: titel en aantal, dan zoeken en (in plaats van Fonts toevoegen) de site.
    private var header: some View {
        HStack(alignment: .center, spacing: 12) {
            Text("Google Fonts")
                .font(KFont.display(26, weight: 600))
                .tracking(-0.6)
                .foregroundStyle(KColor.ink)
                .lineLimit(1)
                .fixedSize()
            if let catalog = store.catalog {
                Text(shown.count == catalog.families.count
                     ? L10n.t("\(catalog.families.count) families", "\(catalog.families.count) families")
                     : L10n.t("\(shown.count) van \(catalog.families.count) families", "\(shown.count) of \(catalog.families.count) families"))
                    .kText(.small, KColor.inkMuted)
                    .lineLimit(1)
                    .layoutPriority(-1)
            }
            Spacer(minLength: 12)
            KField(systemImage: "magnifyingglass", placeholder: L10n.t("Zoeken", "Search"), text: $search)
                .frame(minWidth: 100, maxWidth: 240)
            ViewThatFits(in: .horizontal) {
                Button {
                    NSWorkspace.shared.open(URL(string: "https://fonts.google.com")!)
                } label: {
                    Label("fonts.google.com", systemImage: "arrow.up.right")
                }
                .buttonStyle(.kinsmen(.outline, .sm))
                Button {
                    NSWorkspace.shared.open(URL(string: "https://fonts.google.com")!)
                } label: {
                    Image(systemName: "arrow.up.right")
                }
                .buttonStyle(.kinsmen(.outline, .sm, iconOnly: true))
                .help("fonts.google.com")
            }
            .layoutPriority(1)
        }
        .frame(height: 36)
    }

    /// Zoals bij je eigen fonts: je voorbeeldtekst groot, de soorten als knoppen, de grootte als schuifje.
    /// De volgorde (populair, nieuw, A–Z) staat ernaast.
    private var toolbar: some View {
        let sampleField = KField(systemImage: "character.cursor.ibeam",
                                 placeholder: L10n.t("Typ je eigen voorbeeldtekst", "Type your own sample text"), text: $sample)
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) {
                sampleField.frame(minWidth: 220)
                chips
                sortSwitch
                SizeSlider(size: $size, range: 14...96)
            }
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    sampleField.frame(minWidth: 160)
                    SizeSlider(size: $size, range: 14...96)
                }
                HStack(spacing: 10) {
                    ScrollView(.horizontal) { chips }.scrollIndicators(.never)
                    sortSwitch
                }
            }
        }
    }

    private var chips: some View {
        HStack(spacing: 6) {
            KChip(title: L10n.t("Alle soorten", "All kinds"), isOn: category == nil) { category = nil }
            ForEach(GoogleCategory.allCases, id: \.self) { value in
                KChip(title: value.title, isOn: category == value) { category = value }
            }
        }
        .fixedSize()
    }

    private var sortSwitch: some View {
        KSegmented(selection: $sort, options: [
            (.popular, L10n.t("Populair", "Popular")),
            (.newest, L10n.t("Nieuw", "New")),
            (.name, "A–Z"),
        ], height: 32)
        .frame(width: 210)
    }

    @ViewBuilder
    private var content: some View {
        switch store.state {
        case .idle, .loading:
            VStack { ProgressView().controlSize(.small) }.frame(maxWidth: .infinity, maxHeight: .infinity)
        case .unavailable:
            KEmptyState(systemImage: "clock", title: L10n.t("De lijst is nog niet klaar", "The list isn't ready yet"),
                        text: L10n.t("GitHub zet de lijst van Google Fonts elke week klaar. Probeer het later nog eens.",
                                     "GitHub prepares the Google Fonts list every week. Try again later."))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .failed:
            VStack(spacing: 12) {
                KEmptyState(systemImage: "wifi.exclamationmark", title: L10n.t("Google Fonts niet bereikbaar", "Can't reach Google Fonts"),
                            text: L10n.t("Controleer je internet.", "Check your internet connection."))
                Button(L10n.t("Opnieuw", "Try again")) { Task { await store.load(force: true) } }
                    .buttonStyle(.kinsmen(.outline, .sm))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .ready:
            list
        }
    }

    /// Het paneel rechts: het gekozen font, of (zonder keuze) wat Google Fonts is.
    private var detail: some View {
        Group {
            if let selected {
                GoogleFamilyDetail(family: selected, sample: sample,
                                   installed: installed.contains(selected.name.lowercased()),
                                   adding: store.adding.contains(selected.name))
                    .id(selected.id)
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    Text("Google Fonts")
                        .font(KFont.display(20, weight: 600))
                        .tracking(-0.3)
                        .foregroundStyle(KColor.ink)
                        .padding(.bottom, 14)
                    Text(L10n.t("Gratis fonts, ook voor klantwerk. Kies een font om het groot te zien. Toevoegen zet het in je bibliotheek en het gaat mee naar je andere Mac.",
                                "Free fonts, also for client work. Choose a font to see it large. Adding puts it in your library and it goes to your other Mac."))
                        .kText(.small, KColor.inkMuted)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 26)
                .padding(.top, 28)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
        .background(KColor.page)
    }

    /// Een rustige lijst met dunne lijnen, net als bij je eigen fonts.
    private var list: some View {
        Group {
            if shown.isEmpty {
                KEmptyState(systemImage: "magnifyingglass", title: L10n.t("Niets gevonden", "Nothing found"),
                            text: L10n.t("Probeer een andere naam of soort.", "Try another name or kind."))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(shown) { family in
                            GoogleFamilyRow(family: family, sample: sample, size: size,
                                            installed: installed.contains(family.name.lowercased()),
                                            adding: store.adding.contains(family.name),
                                            previewURL: store.previewURL(family, full: !sample.isEmpty),
                                            isSelected: selected?.id == family.id) { selected = family }
                                .overlay(alignment: .bottom) {
                                    Rectangle().fill(KColor.line).frame(height: 1).padding(.horizontal, 14)
                                }
                        }
                    }
                    .padding(.bottom, 16)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Eén familie: naam, stijlen, voorbeeld in het font, labels, en Toevoegen.
struct GoogleFamilyRow: View {
    @EnvironmentObject private var coordinator: SyncCoordinator
    @EnvironmentObject private var library: FontCatalog
    let family: GoogleFamily
    let sample: String
    let size: Double
    let installed: Bool
    let adding: Bool
    let previewURL: URL?
    let isSelected: Bool
    let select: () -> Void
    @State private var hovering = false
    @State private var descriptor: CTFontDescriptor?

    private var full: Bool { !sample.isEmpty }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text(family.name).font(KFont.body(14, weight: isSelected ? 600 : 500)).foregroundStyle(KColor.ink).lineLimit(1)
                    .layoutPriority(2)
                Text(family.styles.count == 1 ? family.styles[0].styleName
                     : L10n.t("\(family.styles.count) stijlen", "\(family.styles.count) styles"))
                    .kText(.small, KColor.inkMuted)
                    .lineLimit(1)
                Spacer(minLength: 8)
                addButton
            }
            HStack(alignment: .top, spacing: 12) {
                preview
                    .frame(minWidth: 120, alignment: .leading)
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
            if isSelected { RoundedRectangle(cornerRadius: 14, style: .continuous).fill(KColor.raise) }
            else if hovering { RoundedRectangle(cornerRadius: 14, style: .continuous).fill(KColor.hover.opacity(0.6)) }
        }
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture(perform: select)
        // Alleen zolang de regel in beeld is; daarna stopt de download.
        .task(id: previewURL) {
            guard let previewURL else { return }
            if let cached = GoogleFontsStore.cachedPreview(previewURL) { descriptor = cached; return }
            descriptor = nil
            descriptor = await GoogleFontsStore.loadPreview(previewURL)
        }
    }

    @ViewBuilder
    private var preview: some View {
        // Met eigen tekst het hele font; anders alleen de naam (een klein bestand, snel geladen).
        let text = full ? sample : family.name
        if let descriptor {
            Text(text).font(Font(CTFontCreateWithFontDescriptor(descriptor, size, nil))).foregroundStyle(KColor.ink).lineLimit(1)
        } else {
            Text(text).font(.system(size: size)).foregroundStyle(KColor.inkMuted.opacity(0.35)).lineLimit(1)
                .redacted(reason: .placeholder)
        }
    }

    @ViewBuilder
    private var addButton: some View {
        if installed {
            Label(L10n.t("Op je Mac", "On your Mac"), systemImage: "checkmark")
                .font(KFont.body(13, weight: 500))
                .foregroundStyle(KColor.successInk)
                .padding(.horizontal, 12)
                .frame(height: 32)
                .background(Capsule().fill(KColor.successSoft))
                .help(L10n.t("Deze familie staat al op deze Mac.", "This family is already on this Mac."))
        } else if adding {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text(L10n.t("Toevoegen…", "Adding…")).kText(.small, KColor.inkMuted)
            }
            .frame(height: 32)
        } else {
            Button {
                Task { await GoogleFontsStore.shared.add(family, coordinator: coordinator, library: library) }
            } label: {
                Label(L10n.t("Toevoegen", "Add"), systemImage: "plus")
            }
            .buttonStyle(.kinsmen(.primary, .sm))
            .help(L10n.t("Alle \(family.styles.count) stijlen in je bibliotheek zetten", "Put all \(family.styles.count) styles in your library"))
        }
    }

    private func pills(all: Bool) -> some View {
        HStack(spacing: 10) {
            // Wat soms voorkomt (Variabel) links; soort en licentie altijd op dezelfde plek rechts.
            if all && !family.axes.isEmpty { SourcePill(text: L10n.t("Variabel", "Variable"), tone: .outline) }
            if let kind = family.kind { SourcePill(text: kind.title) }
            if all, let license = family.license { SourcePill(text: license, tone: .outline) }
        }
    }
}

/// Alles over één Google Font, in dezelfde opbouw als bij je eigen fonts: de letters groot, de naam,
/// Toevoegen, de stijlen elk in hun eigen letter, en de gegevens.
struct GoogleFamilyDetail: View {
    @EnvironmentObject private var coordinator: SyncCoordinator
    @EnvironmentObject private var library: FontCatalog
    let family: GoogleFamily
    let sample: String
    let installed: Bool
    let adding: Bool
    @State private var specimen: CTFontDescriptor?

    private var store: GoogleFontsStore { GoogleFontsStore.shared }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                hero
                buttons
                if !sample.isEmpty { specimenBox }

                VStack(alignment: .leading, spacing: 0) {
                    Text(L10n.t("Stijlen", "Styles")).kText(.caption, KColor.inkMuted).padding(.bottom, 4)
                    ForEach(family.sortedStyles, id: \.variant) { style in
                        GoogleStyleRow(style: style, family: family)
                    }
                }

                section(L10n.t("Over dit font", "About this font")) {
                    VStack(spacing: 0) {
                        row(L10n.t("Soort", "Kind"), family.kind?.title ?? family.category)
                        row(L10n.t("Variabel", "Variable"), family.axes.isEmpty ? "" : family.axes.map(Self.axisName).joined(separator: ", "))
                        row(L10n.t("Versie", "Version"), family.version)
                        row(L10n.t("Licentie", "License"), licenseText, last: true)
                    }
                }
            }
            .padding(.horizontal, 26)
            .padding(.top, 26)
            .padding(.bottom, 24)
        }
        .scrollIndicators(.never)
        .task(id: store.previewURL(family, full: true)) {
            guard let url = store.previewURL(family, full: true) else { return }
            specimen = await GoogleFontsStore.loadPreview(url)
        }
    }

    /// "Ag" groot in het font (altijd even hoog), de naam en in één regel wat het is.
    private var hero: some View {
        VStack(alignment: .leading, spacing: 4) {
            Group {
                if let specimen {
                    Text("Ag")
                        .font(Font(CTFontCreateWithFontDescriptor(specimen, 120, nil)))
                        .foregroundStyle(KColor.ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.3)
                } else {
                    ProgressView().controlSize(.small)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: 150, alignment: .leading)
            .clipped()
            .padding(.bottom, 8)
            .accessibilityHidden(true)
            Text(family.name)
                .font(KFont.display(24, weight: 600))
                .tracking(-0.4)
                .foregroundStyle(KColor.ink)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
            Text(subtitle).kText(.small, KColor.inkMuted).fixedSize(horizontal: false, vertical: true)
        }
    }

    private var subtitle: String {
        var parts: [String] = []
        if let kind = family.kind { parts.append(kind.title) }
        parts.append(family.styles.count == 1 ? family.styles[0].styleName : L10n.t("\(family.styles.count) stijlen", "\(family.styles.count) styles"))
        if !family.axes.isEmpty { parts.append(L10n.t("variabel", "variable")) }
        if let license = family.license { parts.append(license) }
        return parts.joined(separator: " · ")
    }

    /// Toevoegen en de pagina op Google Fonts: op dezelfde plek als Delen met team en Exporteren.
    private var buttons: some View {
        HStack(spacing: 8) {
            Group {
                if installed {
                    InspectorButton(systemImage: "checkmark", title: L10n.t("Op je Mac", "On your Mac"))
                        .opacity(0.6)
                        .help(L10n.t("Staat al op deze Mac. Je vindt hem in je bibliotheek.", "Already on this Mac. You'll find it in your library."))
                } else if adding {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text(L10n.t("Toevoegen…", "Adding…")).kText(.small, KColor.inkMuted)
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 34)
                } else {
                    Button {
                        Task { await GoogleFontsStore.shared.add(family, coordinator: coordinator, library: library) }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "plus").font(.system(size: 12, weight: .bold))
                            Text(L10n.t("Toevoegen", "Add")).font(KFont.body(13, weight: 600)).lineLimit(1)
                        }
                        .foregroundStyle(KColor.ink)
                        .frame(maxWidth: .infinity)
                        .frame(height: 34)
                        .background(Capsule().fill(KColor.signal))
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .help(L10n.t("Alle \(family.styles.count) stijlen komen in je Fonts-map en gaan mee naar je andere Mac.",
                                 "All \(family.styles.count) styles go into your Fonts folder and to your other Mac."))
                }
            }
            Button {
                let name = family.name.replacingOccurrences(of: " ", with: "+")
                if let url = URL(string: "https://fonts.google.com/specimen/\(name)") { NSWorkspace.shared.open(url) }
            } label: {
                InspectorButton(systemImage: "arrow.up.right", title: "Google Fonts")
            }
            .buttonStyle(.plain)
            .help(L10n.t("Bekijk op Google Fonts", "View on Google Fonts"))
        }
    }

    /// Je eigen voorbeeldtekst in het font.
    private var specimenBox: some View {
        Group {
            if let specimen {
                Text(sample)
                    .font(Font(CTFontCreateWithFontDescriptor(specimen, 32, nil)))
                    .foregroundStyle(KColor.ink)
                    .minimumScaleFactor(0.4)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            } else {
                HStack { Spacer(); ProgressView().controlSize(.small); Spacer() }.frame(height: 60)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(KColor.raise))
    }

    private var licenseText: String {
        switch family.license {
        case "OFL": return L10n.t("SIL Open Font License: gratis, ook voor klantwerk; je mag hem delen.",
                                  "SIL Open Font License: free, also for client work; you may share it.")
        case "Apache": return L10n.t("Apache License: gratis, ook voor klantwerk; je mag hem delen.",
                                     "Apache License: free, also for client work; you may share it.")
        case "UFL": return L10n.t("Ubuntu Font Licence: gratis, ook voor klantwerk; je mag hem delen.",
                                  "Ubuntu Font Licence: free, also for client work; you may share it.")
        default: return L10n.t("Open licentie (zie Google Fonts)", "Open license (see Google Fonts)")
        }
    }

    static func axisName(_ tag: String) -> String {
        switch tag {
        case "wght": return L10n.t("gewicht", "weight")
        case "wdth": return L10n.t("breedte", "width")
        case "ital": return L10n.t("cursief", "italic")
        case "slnt": return L10n.t("schuinte", "slant")
        case "opsz": return L10n.t("optische grootte", "optical size")
        default: return tag
        }
    }

    private func section<Content: View>(_ title: String, @ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).kText(.subheading, KColor.inkMuted).padding(.horizontal, 4)
            content()
        }
    }

    @ViewBuilder
    private func row(_ label: String, _ value: String, last: Bool = false) -> some View {
        if !value.isEmpty {
            VStack(spacing: 0) {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(label).kText(.small, KColor.inkMuted).frame(width: 84, alignment: .leading)
                    Text(value).kText(.small).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }
                .padding(.vertical, 9)
                if !last { Rectangle().fill(KColor.line).frame(height: 1) }
            }
        }
    }
}

/// Eén stijl in het paneel: de naam in die stijl zelf (het bestand laadt pas als de regel in beeld komt).
struct GoogleStyleRow: View {
    let style: GoogleStyle
    let family: GoogleFamily
    @State private var descriptor: CTFontDescriptor?

    var body: some View {
        Group {
            if let descriptor {
                Text(style.styleName).font(Font(CTFontCreateWithFontDescriptor(descriptor, 17, nil))).foregroundStyle(KColor.ink)
            } else {
                Text(style.styleName).font(KFont.body(14)).foregroundStyle(KColor.inkMuted)
            }
        }
        .lineLimit(1)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 7)
        .padding(.leading, 14)
        .overlay(alignment: .bottom) { Rectangle().fill(KColor.line).frame(height: 1) }
        .task(id: style.path) {
            guard let url = GoogleFontsStore.shared.catalog?.url(style.path) else { return }
            descriptor = await GoogleFontsStore.loadPreview(url)
        }
    }
}
#endif
