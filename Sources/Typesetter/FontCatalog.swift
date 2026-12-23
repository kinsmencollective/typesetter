#if os(macOS)
import AppKit
import CoreText
import Foundation
import TypesetterCore

/// Alle actieve fonts op deze Mac, via CoreText: eigen fonts, systeemfonts, Adobe Fonts en de rest.
@MainActor
final class FontCatalog: ObservableObject {
    @Published private(set) var fonts: [CatalogFont] = []
    @Published private(set) var loading = false
    /// Gevonden problemen: dubbele, kapotte en verouderde fonts.
    @Published private(set) var issues: [FontIssue] = []
    @Published private(set) var checking = false
    @Published private(set) var checkedOnce = false
    private var duplicateFiles: [DuplicateFile] = []
    private var unreadable: [String] = []
    private var checkAgain = false
    private var observer: NSObjectProtocol?

    /// Je Fonts-map, met een / erachter.
    nonisolated static var fontsFolder: String { NSHomeDirectory() + "/Library/Fonts/" }
    /// Team en klant per PostScript-naam, uit de sync.
    private var teamInfo: [String: (teamIDs: [String], client: String?)] = [:]

    init() {
        // Komt er een font bij of gaat er een weg, dan opnieuw inlezen.
        observer = NotificationCenter.default.addObserver(
            forName: NSNotification.Name(kCTFontManagerRegisteredFontsChangedNotification as String),
            object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.reload() }
        }
    }

    /// Neemt over wat de laatste sync-ronde vond, en controleert opnieuw als daar iets aan veranderd is.
    func update(report: SyncReport?) {
        guard let report else { return }
        let names = report.problems.compactMap { problem -> String? in
            if case .unreadableFont(let name) = problem { return name }
            return nil
        }
        if report.duplicateFiles != duplicateFiles || names != unreadable {
            duplicateFiles = report.duplicateFiles
            unreadable = names
            if checkedOnce { checkProblems() }
        }
    }

    /// Zoekt dubbele, kapotte en verouderde fonts (op de achtergrond).
    func checkProblems() {
        if ProcessInfo.processInfo.environment["TYPESETTER_LIBRARY_DEMO_PROBLEMS"] == "1" {
            issues = Self.demoIssues()
            checkedOnce = true
            return
        }
        guard !checking else { checkAgain = true; return }
        checking = true
        let catalog = fonts, duplicates = duplicateFiles, unreadable = unreadable
        Task.detached(priority: .utility) {
            let copies = Self.scanCopies(home: NSHomeDirectory(), catalog: catalog)
            let found = FontIssueFinder.find(copies: copies, duplicateFiles: duplicates,
                                             fontsFolder: Self.fontsFolder, unreadable: unreadable)
            await MainActor.run {
                self.issues = found
                self.checking = false
                self.checkedOnce = true
                SyncLog.write("bibliotheek gecontroleerd: \(found.count) problemen"
                              + (found.isEmpty ? "" : " (" + found.prefix(10).map { "\($0.kind) \($0.family): \($0.copies.map(\.path).joined(separator: ", "))" }.joined(separator: "; ") + ")"))
                if self.checkAgain {
                    self.checkAgain = false
                    self.checkProblems()
                }
            }
        }
    }

    /// Alle fontbestanden in je Fonts-map en /Library/Fonts (ook dubbele, die CoreText niet allemaal toont),
    /// aangevuld met de rest van het overzicht. Bij fonts die dubbel staan: welk exemplaar macOS gebruikt en de versies.
    nonisolated static func scanCopies(home: String, catalog: [CatalogFont]) -> [FontFileCopy] {
        var copies: [FontFileCopy] = []
        var seen = Set<String>()
        for folder in [home + "/Library/Fonts", "/Library/Fonts"] {
            let keys: [URLResourceKey] = [.isRegularFileKey]
            guard let files = FileManager.default.enumerator(at: URL(fileURLWithPath: folder), includingPropertiesForKeys: keys,
                                                             options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { continue }
            for case let file as URL in files {
                guard (try? file.resourceValues(forKeys: Set(keys)))?.isRegularFile == true,
                      let descriptors = CTFontManagerCreateFontDescriptorsFromURL(file as CFURL) as? [CTFontDescriptor] else { continue }
                let path = file.path
                seen.insert(path)
                for d in descriptors {
                    guard let ps = CTFontDescriptorCopyAttribute(d, kCTFontNameAttribute) as? String else { continue }
                    let family = CTFontDescriptorCopyAttribute(d, kCTFontFamilyNameAttribute) as? String ?? ps
                    let display = CTFontDescriptorCopyAttribute(d, kCTFontDisplayNameAttribute) as? String ?? ps
                    let format = (CTFontDescriptorCopyAttribute(d, kCTFontFormatAttribute) as? NSNumber)?.uint32Value
                    copies.append(FontFileCopy(postScriptName: ps, displayName: display, family: family, path: path,
                                               source: CatalogClassifier.source(path: path, home: home),
                                               type1: format == CTFontFormat.postScript.rawValue))
                }
            }
        }
        for font in catalog where !seen.contains(font.path) && !font.path.isEmpty {
            copies.append(FontFileCopy(postScriptName: font.postScriptName, displayName: font.displayName, family: font.family,
                                       path: font.path, source: font.source))
        }
        // Alleen bij fonts die in meer dan één bestand staan: versie en welk exemplaar in gebruik is.
        var versions: [String: String] = [:]
        for (ps, indices) in Dictionary(grouping: copies.indices, by: { copies[$0].postScriptName })
        where Set(indices.map { copies[$0].path }).count > 1 {
            let active = (CTFontCopyAttribute(CTFontCreateWithName(ps as CFString, 12, nil), kCTFontURLAttribute) as? URL)?
                .resolvingSymlinksInPath().path
            for i in indices {
                let path = copies[i].path
                copies[i].active = URL(fileURLWithPath: path).resolvingSymlinksInPath().path == active
                if versions[path] == nil {
                    versions[path] = (try? Data(contentsOf: URL(fileURLWithPath: path), options: .mappedIfSafe))
                        .flatMap { try? FontParser.parse($0) }?.versionString ?? ""
                }
                copies[i].version = versions[path] ?? ""
            }
        }
        return copies
    }

    /// Alleen voor schermafbeeldingen in de automatische test.
    static func demoIssues() -> [FontIssue] {
        let fonts = fontsFolder
        func copy(_ ps: String, _ family: String, _ path: String, _ source: FontSource, _ version: String,
                  active: Bool = false, removable: Bool = false, type1: Bool = false) -> FontFileCopy {
            FontFileCopy(postScriptName: ps, displayName: ps, family: family, path: path, source: source, version: version,
                         active: active, removable: removable, type1: type1)
        }
        return [
            FontIssue(kind: .duplicate, family: "Aeonik", copies: [
                copy("Aeonik-Regular", "Aeonik", fonts + "Aeonik-Regular.otf", .mine, "Version 2.001", active: true),
                copy("Aeonik-Regular", "Aeonik", fonts + "Aeonik-Regular 2.otf", .mine, "Version 1.000", removable: true),
                copy("Aeonik-Bold", "Aeonik", fonts + "Aeonik-Bold.otf", .mine, "Version 2.001", active: true),
                copy("Aeonik-Bold", "Aeonik", fonts + "Oud/Aeonik-Bold.otf", .mine, "Version 1.000", removable: true),
            ]),
            FontIssue(kind: .shadowsSystem, family: "Helvetica Neue", copies: [
                copy("HelveticaNeue", "Helvetica Neue", "/System/Library/Fonts/HelveticaNeue.ttc", .system, "Version 17.0d1e1", active: true),
                copy("HelveticaNeue", "Helvetica Neue", fonts + "HelveticaNeue.otf", .mine, "Version 1.000"),
            ]),
            FontIssue(kind: .alsoAdobe, family: "Acumin Pro", copies: [
                copy("AcuminPro-Regular", "Acumin Pro", fonts + "AcuminPro-Regular.otf", .mine, "Version 1.011", active: true),
                copy("AcuminPro-Regular", "Acumin Pro", NSHomeDirectory() + "/Library/Application Support/Adobe/CoreSync/plugins/livetype/.r/.27411.otf", .adobe, "Version 1.013"),
            ]),
            FontIssue(kind: .type1, family: "Futura Book", copies: [
                copy("Futura-Book", "Futura Book", fonts + "FutuBoo", .mine, "", type1: true),
            ]),
            FontIssue(kind: .unreadable, family: "", copies: [
                copy("Brand-Black.ttf", "", fonts + "Brand-Black.ttf", .mine, ""),
            ]),
        ]
    }

    func update(localFonts: [FontSummary]) {
        var info: [String: (teamIDs: [String], client: String?)] = [:]
        for font in localFonts where !font.teamIDs.isEmpty {
            for ps in font.key.split(separator: "+") { info[String(ps)] = (font.teamIDs, font.client) }
        }
        teamInfo = info
        fonts = fonts.map(enriched)
    }

    func reload() {
        guard !loading else { return }
        loading = true
        Task.detached(priority: .userInitiated) {
            let scanned = Self.scan(home: NSHomeDirectory())
            await MainActor.run {
                self.fonts = scanned.map(self.enriched)
                self.loading = false
                self.checkProblems()
                SyncLog.write("bibliotheek ingelezen: \(scanned.count) fonts")
            }
        }
    }

    private func enriched(_ font: CatalogFont) -> CatalogFont {
        var font = font
        let info = teamInfo[font.postScriptName]
        font.teamIDs = info?.teamIDs ?? []
        font.client = info?.client
        return font
    }

    nonisolated static func scan(home: String) -> [CatalogFont] {
        let collection = CTFontCollectionCreateFromAvailableFonts(nil)
        guard let descriptors = CTFontCollectionCreateMatchingFontDescriptors(collection) as? [CTFontDescriptor] else { return [] }
        var result: [CatalogFont] = []
        result.reserveCapacity(descriptors.count)
        for d in descriptors {
            func attribute<T>(_ key: CFString) -> T? { CTFontDescriptorCopyAttribute(d, key) as? T }
            guard let ps: String = attribute(kCTFontNameAttribute),
                  let family: String = attribute(kCTFontFamilyNameAttribute),
                  !ps.hasPrefix("."), !family.hasPrefix(".") else { continue }
            let url: URL? = attribute(kCTFontURLAttribute)
            let path = url?.path ?? ""
            let traits: [String: Any] = attribute(kCTFontTraitsAttribute) ?? [:]
            let symbolic = (traits[kCTFontSymbolicTrait as String] as? NSNumber)?.uint32Value ?? 0
            let weight = (traits[kCTFontWeightTrait as String] as? NSNumber)?.doubleValue ?? 0
            let axes: [Any]? = attribute(kCTFontVariationAxesAttribute)
            result.append(CatalogFont(
                postScriptName: ps,
                displayName: attribute(kCTFontDisplayNameAttribute) ?? ps,
                family: family,
                style: attribute(kCTFontStyleNameAttribute) ?? "",
                path: path,
                source: CatalogClassifier.source(path: path, home: home),
                kind: CatalogClassifier.kind(symbolicTraits: symbolic, name: family),
                weight: weight,
                italic: symbolic & CTFontSymbolicTraits.traitItalic.rawValue != 0,
                variable: !(axes ?? []).isEmpty))
        }
        return result
    }
}

/// Alle tekens die een font heeft (met een Unicode-code), ingedeeld in groepen.
enum FontCharacters {
    static func sections(of postScriptName: String) -> [CharacterSection] {
        let ct = CTFontCreateWithName(postScriptName as CFString, 24, nil)
        let set = CTFontCopyCharacterSet(ct) as CharacterSet
        var scalars: [Unicode.Scalar] = []
        for plane in 0...16 where set.hasMember(inPlane: UInt8(plane)) {
            let start = UInt32(plane) << 16
            for value in start..<(start + 0x10000) {
                if let scalar = Unicode.Scalar(value), set.contains(scalar) { scalars.append(scalar) }
            }
        }
        return CharacterSections.group(scalars)
    }
}

/// Gegevens uit het font zelf, voor het detailpaneel (pas gelezen als je een font kiest).
struct FontDetails {
    var version = ""
    var manufacturer = ""
    var designer = ""
    var license = ""
    var licenseURL: URL?
    var copyright = ""
    var glyphCount = 0
    var languages: [String] = []
    var axes: [String] = []
    var format = ""
    var fileSize: Int64?

    static func read(_ font: CatalogFont) -> FontDetails {
        let ct = CTFontCreateWithName(font.postScriptName as CFString, 24, nil)
        func name(_ key: CFString) -> String {
            (CTFontCopyName(ct, key) as String?)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        }
        var d = FontDetails()
        d.version = name(kCTFontVersionNameKey)
        d.manufacturer = name(kCTFontManufacturerNameKey)
        d.designer = name(kCTFontDesignerNameKey)
        d.license = name(kCTFontLicenseNameKey)
        d.licenseURL = URL(string: name(kCTFontLicenseURLNameKey)).flatMap { $0.scheme == nil ? nil : $0 }
        d.copyright = name(kCTFontCopyrightNameKey)
        d.glyphCount = CTFontGetGlyphCount(ct)
        let codes = (CTFontCopySupportedLanguages(ct) as? [String]) ?? []
        d.languages = codes.compactMap { Locale.current.localizedString(forIdentifier: $0) }
            .reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        let axes = (CTFontCopyVariationAxes(ct) as? [[String: Any]]) ?? []
        d.axes = axes.compactMap { axis in
            guard let name = axis[kCTFontVariationAxisNameKey as String] as? String else { return nil }
            let min = (axis[kCTFontVariationAxisMinimumValueKey as String] as? NSNumber)?.doubleValue
            let max = (axis[kCTFontVariationAxisMaximumValueKey as String] as? NSNumber)?.doubleValue
            if let min, let max { return "\(name) \(Int(min))–\(Int(max))" }
            return name
        }
        if !font.path.isEmpty {
            let url = URL(fileURLWithPath: font.path)
            d.format = url.pathExtension.uppercased()
            d.fileSize = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize).map(Int64.init)
        }
        return d
    }
}
#endif
