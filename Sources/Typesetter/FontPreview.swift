#if os(macOS)
import AppKit
import CoreText
import SwiftUI
import TypesetterCore

/// Voorbeeld in de lijst: de naam van een font, gezet in dat font zelf.
enum FontPreview {
    /// Alleen voor de schermafbeeldingen in de automatische test: familie → systeemfont dat ervoor invalt.
    static var demoStandIns: [String: String] = [:]

    private static var cache: [String: NSFont?] = [:]

    /// Na het laden of loslaten van een font: opnieuw kijken.
    static func clearCache() { cache = [:] }

    /// De PostScript-naam uit een font-sleutel (bij een .ttc staan er meer, gescheiden door "+").
    static func postScriptName(ofKey key: String) -> String {
        String(key.split(separator: "+").first ?? Substring(key))
    }

    /// Het font, als het op deze Mac staat en alle letters van `text` heeft; anders nil.
    static func font(postScriptName: String, family: String, covering text: String, size: CGFloat) -> NSFont? {
        let name = demoStandIns[family] ?? postScriptName
        let cacheKey = "\(name)\u{1}\(text)\u{1}\(size)"
        if let hit = cache[cacheKey] { return hit }
        var result: NSFont?
        if let font = NSFont(name: name, size: size) {
            let chars = Array(text.filter { !$0.isWhitespace }.utf16)
            var glyphs = [CGGlyph](repeating: 0, count: chars.count)
            if !chars.isEmpty, CTFontGetGlyphsForCharacters(font as CTFont, chars, &glyphs, chars.count) {
                result = font
            }
        }
        cache[cacheKey] = result
        return result
    }

    /// Het font dat een familie het best laat zien: Regular, anders het eerste rechte, anders het eerste.
    static func representative(of fonts: [FontSummary]) -> FontSummary? {
        func style(_ f: FontSummary) -> String { f.displayName.lowercased() }
        return fonts.first { style($0).hasSuffix("regular") || style($0).hasSuffix("roman") || style($0).hasSuffix("book") }
            ?? fonts.first { !style($0).contains("italic") && !style($0).contains("oblique") }
            ?? fonts.first
    }
}

/// Titel van een regel: in het font zelf als dat kan, anders in de gewone letter.
struct FontTitle: View {
    let text: String
    let font: FontSummary?
    let fallback: KText
    @AppStorage("showFontPreviews") private var enabled = true

    var body: some View {
        if enabled, let font,
           let nsFont = FontPreview.font(postScriptName: FontPreview.postScriptName(ofKey: font.key),
                                         family: font.family, covering: text, size: 17) {
            Text(text)
                .font(Font(nsFont))
                .foregroundStyle(KColor.ink)
                .lineLimit(1)
                .help(text)
        } else {
            Text(text).kText(fallback).lineLimit(1)
        }
    }
}
#endif
