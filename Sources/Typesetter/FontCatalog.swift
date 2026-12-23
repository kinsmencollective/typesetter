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
    private var observer: NSObjectProtocol?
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
