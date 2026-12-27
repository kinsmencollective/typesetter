#if os(macOS)
import AppKit
import CoreText
import SwiftUI

// Het Kinsmen-designsysteem (kinsmencollective/kinsmen-ui, thema "Signal") vertaald naar SwiftUI.
// Kleuren, lettertypes, tekstschaal, knoppen en schakelaars volgen src/styles/theme.css,
// docs/knoppen.md en docs/tekst.md uit dat pakket; het hoofdscherm volgt app-frame.tsx.
// Gebruik in de schermen alleen wat hier staat. De vaste regels staan in docs/DESIGN.md, onder meer:
//   - Nooit een menu of keuzelijst van macOS: altijd KIconMenu, KActionRow of .kContextMenu (rechtsklik).
//   - Wat onder rechtsklik zit, zit ook achter een zichtbare knop (meestal ••• via KIconMenu).

// MARK: - Kleuren (laag 1: tokens)

enum KColor {
    // Typesetters eigen look (richting B, "rustig licht"): warm lichtgrijs, witte kaarten, grijze pillen en één
    // felle lime. In donker dezelfde opbouw, omgekeerd.
    static let page = dynamic(light: 0xE6E4DE, dark: 0x141413)
    static let card = dynamic(light: 0xFFFFFF, dark: 0x1F1F1D)
    static let raise = dynamic(light: 0xF1F0EB, dark: 0x282826)
    static let ink = dynamic(light: 0x1E1E1E, dark: 0xF2F2EE)
    static let inkMuted = dynamic(light: 0x5C5C59, dark: 0xA3A3A0)
    static let line = dynamic(light: 0xD9D7D0, dark: 0x34342F)
    /// Een pil die niet gekozen is (bovenin de navigatie).
    static let pill = dynamic(light: 0xDAD8D1, dark: 0x2B2B28)
    /// Een schakelaar die aan staat: donker, met een lime knop.
    static let switchOn = dynamic(light: 0x1E1E1E, dark: 0x3A3A37)
    /// De grijze vlakken van het overzicht (van donker naar licht).
    static let blocks: [Color] = [
        dynamic(light: 0x9B9B98, dark: 0x3E3E3A),
        dynamic(light: 0xAEAEAB, dark: 0x363632),
        dynamic(light: 0xC0C0BD, dark: 0x30302D),
        dynamic(light: 0xCFCECA, dark: 0x2A2A27),
    ]
    /// De achtergrond van het venster, voor AppKit.
    static let nsPage = NSColor(name: nil) { isDark($0) ? nsColor(0x141413) : nsColor(0xE6E4DE) }

    /// Accentkleur (in het pakket `--signal`): alleen voor de hoofdactie.
    static let signal = dynamic(light: 0xC6F432, dark: 0xC6F432)
    static let onSignal = dynamic(light: 0x0B0B0C, dark: 0x0B0B0C)
    static let signalHover = mixedSignal(0.08)
    static let signalPress = mixedSignal(0.16)

    static let successSoft = dynamic(light: 0xE3F6EC, dark: 0x123524)
    static let successInk = dynamic(light: 0x0B6B3F, dark: 0x6EE7A8)
    static let danger = dynamic(light: 0xFF5A4E, dark: 0xFF5A4E)
    static let dangerSoft = dynamic(light: 0xFDE7E3, dark: 0x3A1712)
    static let dangerInk = dynamic(light: 0xA3241A, dark: 0xFF9C8C)
    /// Stip of streep die aandacht vraagt (bij Onderhoud).
    static let warning = dynamic(light: 0xF0932B, dark: 0xFFB45C)
    static let warningSoft = dynamic(light: 0xFFF1D6, dark: 0x3A2A0C)
    static let warningInk = dynamic(light: 0x7A4B00, dark: 0xFFCB6B)

    /// Een dun laagje inkt voor hover en indrukken: op beige, wit en donker even goed zichtbaar.
    static let hover = ink.opacity(0.07)
    static let press = ink.opacity(0.12)
    static let surfaceHover = mixedDynamic(card: 0.05)
    static let surfacePress = mixedDynamic(card: 0.10)

    // MARK: Hulpjes

    private static func rgb(_ hex: UInt32) -> (CGFloat, CGFloat, CGFloat) {
        (CGFloat((hex >> 16) & 0xFF) / 255, CGFloat((hex >> 8) & 0xFF) / 255, CGFloat(hex & 0xFF) / 255)
    }

    private static func nsColor(_ hex: UInt32) -> NSColor {
        let (r, g, b) = rgb(hex)
        return NSColor(srgbRed: r, green: g, blue: b, alpha: 1)
    }

    private static func isDark(_ appearance: NSAppearance) -> Bool {
        appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
    }

    private static func dynamic(light: UInt32, dark: UInt32) -> Color {
        Color(nsColor: NSColor(name: nil) { isDark($0) ? nsColor(dark) : nsColor(light) })
    }

    private static func mix(_ a: UInt32, _ b: UInt32, _ amount: CGFloat) -> NSColor {
        let (r1, g1, b1) = rgb(a), (r2, g2, b2) = rgb(b)
        return NSColor(srgbRed: r1 + (r2 - r1) * amount, green: g1 + (g2 - g1) * amount,
                       blue: b1 + (b2 - b1) * amount, alpha: 1)
    }

    /// De accentkleur met wat zwart erdoor; die is in licht en donker gelijk.
    private static func mixedSignal(_ amount: CGFloat) -> Color {
        Color(nsColor: mix(0xC6F432, 0x000000, amount))
    }

    /// Kaartkleur met een beetje inkt erdoor (`--surface-hover`, `--surface-press`).
    private static func mixedDynamic(card amount: CGFloat) -> Color {
        Color(nsColor: NSColor(name: nil) {
            isDark($0) ? mix(0x1F1F1D, 0xF2F2EE, amount) : mix(0xFFFFFF, 0x1E1E1E, amount)
        })
    }
}

// MARK: - Lettertypes en tekstschaal

/// Inter voor tekst, Space Grotesk voor titels vanaf 18 px. De bestanden zitten in de app
/// (Contents/Resources/Fonts) en worden alleen door Typesetter zelf gebruikt.
enum KFont {
    private static let wght: Int = 0x7767_6874 // 'wght'

    private static let interURL = Bundle.main.url(forResource: "InterVariable", withExtension: "ttf", subdirectory: "Fonts")
    private static let displayURL = Bundle.main.url(forResource: "SpaceGrotesk-Variable", withExtension: "ttf", subdirectory: "Fonts")

    private static func descriptor(_ url: URL?) -> CTFontDescriptor? {
        guard let url, let list = CTFontManagerCreateFontDescriptorsFromURL(url as CFURL) as? [CTFontDescriptor] else { return nil }
        return list.first
    }

    private static let interDescriptor = descriptor(interURL)
    private static let displayDescriptor = descriptor(displayURL)

    private static func make(_ base: CTFontDescriptor?, size: CGFloat, weight: CGFloat, fallback: Font.Weight) -> Font {
        guard let base else { return .system(size: size, weight: fallback) }
        let varied = CTFontDescriptorCreateCopyWithVariation(base, wght as CFNumber, weight)
        return Font(CTFontCreateWithFontDescriptor(varied, size, nil))
    }

    static func body(_ size: CGFloat, weight: CGFloat = 400) -> Font {
        make(interDescriptor, size: size, weight: weight, fallback: weight >= 600 ? .semibold : weight >= 500 ? .medium : .regular)
    }

    static func display(_ size: CGFloat, weight: CGFloat = 600) -> Font {
        make(displayDescriptor, size: size, weight: weight, fallback: weight >= 700 ? .bold : .semibold)
    }
}

/// De tekststijlen uit docs/tekst.md. Kleiner dan `caption` bestaat niet.
enum KText {
    case section, heading, subheading, lead, body, bodyMedium, small, caption, stat

    var font: Font {
        switch self {
        case .section: return KFont.display(22, weight: 600)
        case .heading: return KFont.display(18, weight: 600)
        case .subheading: return KFont.body(13, weight: 600)
        case .lead: return KFont.body(15)
        case .body: return KFont.body(14)
        case .bodyMedium: return KFont.body(14, weight: 500)
        case .small: return KFont.body(13)
        case .caption: return KFont.body(12, weight: 500)
        case .stat: return KFont.display(28, weight: 700)
        }
    }

    var tracking: CGFloat {
        switch self {
        case .section: return -0.44
        case .heading: return -0.27
        case .stat: return -0.84
        default: return 0
        }
    }
}

extension View {
    func kText(_ style: KText, _ color: Color = KColor.ink) -> some View {
        font(style.font).tracking(style.tracking).foregroundStyle(color)
    }
}

// MARK: - Knoppen (docs/knoppen.md)

struct KButtonStyle: ButtonStyle {
    enum Kind { case primary, outline, secondary, destructive, ghost }
    enum Size { case sm, md }

    var kind: Kind = .outline
    var size: Size = .sm
    /// Alleen een pictogram: een ronde knop van dezelfde hoogte.
    var iconOnly = false

    func makeBody(configuration: Configuration) -> some View {
        KButtonBody(configuration: configuration, kind: kind, size: size, iconOnly: iconOnly)
    }
}

private struct KButtonBody: View {
    let configuration: ButtonStyle.Configuration
    let kind: KButtonStyle.Kind
    let size: KButtonStyle.Size
    let iconOnly: Bool
    @State private var hovering = false
    @Environment(\.isEnabled) private var isEnabled

    private var height: CGFloat { size == .sm ? 32 : 40 }

    var body: some View {
        configuration.label
            .font(KFont.body(size == .sm ? 13 : 14, weight: 500))
            .labelStyle(KButtonLabelStyle())
            .lineLimit(1)
            .foregroundStyle(foreground)
            .padding(.horizontal, iconOnly ? 0 : (size == .sm ? 14 : 20))
            .frame(width: iconOnly ? height : nil, height: height)
            .background(Capsule().fill(background))
            .overlay {
                if kind == .outline {
                    Capsule().strokeBorder(hovering ? KColor.ink.opacity(0.25) : KColor.line, lineWidth: 1)
                }
            }
            .contentShape(Capsule())
            .opacity(isEnabled ? 1 : 0.5)
            .onHover { hovering = $0 && isEnabled }
            .animation(.easeOut(duration: 0.12), value: hovering)
    }

    private var pressed: Bool { configuration.isPressed }

    private var background: Color {
        switch kind {
        case .primary: return pressed ? KColor.signalPress : hovering ? KColor.signalHover : KColor.signal
        case .outline: return pressed ? KColor.surfacePress : hovering ? KColor.surfaceHover : KColor.card
        case .secondary: return KColor.ink.opacity(pressed ? 0.75 : hovering ? 0.85 : 1)
        case .destructive: return pressed ? KColor.danger.opacity(0.85) : hovering ? KColor.danger : KColor.dangerSoft
        case .ghost: return pressed ? KColor.press : hovering ? KColor.hover : .clear
        }
    }

    private var foreground: Color {
        switch kind {
        case .primary: return KColor.onSignal
        case .outline, .ghost: return KColor.ink
        case .secondary: return KColor.page
        case .destructive: return (hovering || pressed) ? Color(nsColor: .black) : KColor.dangerInk
        }
    }
}

/// Pictogram en tekst naast elkaar met 8 px ertussen; pictogrammen zijn 16 px.
private struct KButtonLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 8) {
            configuration.icon.font(.system(size: 13, weight: .medium))
            configuration.title
        }
    }
}

extension ButtonStyle where Self == KButtonStyle {
    static func kinsmen(_ kind: KButtonStyle.Kind = .outline, _ size: KButtonStyle.Size = .sm, iconOnly: Bool = false) -> KButtonStyle {
        KButtonStyle(kind: kind, size: size, iconOnly: iconOnly)
    }
}

// MARK: - Schakelaar

/// Aan is inkt, uit is de lijnkleur; het bolletje heeft de paginakleur.
struct KSwitchStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 10) {
            configuration.label
            Spacer(minLength: 0)
            KSwitch(isOn: configuration.$isOn)
        }
    }
}

struct KSwitch: View {
    @Binding var isOn: Bool
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Capsule()
            .fill(isOn ? KColor.switchOn : KColor.line)
            .frame(width: 36, height: 20)
            .overlay(alignment: isOn ? .trailing : .leading) {
                Circle().fill(isOn ? KColor.signal : KColor.card).frame(width: 16, height: 16).padding(2)
            }
            .opacity(isEnabled ? 1 : 0.5)
            .contentShape(Capsule())
            .onTapGesture { if isEnabled { withAnimation(.easeOut(duration: 0.15)) { isOn.toggle() } } }
            .accessibilityElement()
            .accessibilityAddTraits(.isButton)
            .accessibilityValue(isOn ? "1" : "0")
    }
}

extension ToggleStyle where Self == KSwitchStyle {
    static var kinsmen: KSwitchStyle { KSwitchStyle() }
}

// MARK: - Schuivende keuze (segmentgroep)

/// Eén omlijsting van 40 px; het gekozen deel is een pil in inkt die in 200 ms naar de nieuwe keuze schuift.
struct KSegmented<Value: Hashable>: View {
    @Binding var selection: Value
    let options: [(value: Value, title: String)]
    var height: CGFloat = 40
    /// Optioneel een pictogram per keuze, voor de tekst.
    var icons: [String] = []

    @Namespace private var namespace
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 0) {
            ForEach(options.indices, id: \.self) { index in
                let option = options[index]
                let selected = option.value == selection
                Button {
                    if reduceMotion { selection = option.value } else {
                        withAnimation(.easeInOut(duration: 0.2)) { selection = option.value }
                    }
                } label: {
                    HStack(spacing: 6) {
                        if index < icons.count { Image(systemName: icons[index]).font(.system(size: 12, weight: .medium)) }
                        Text(option.title).font(KFont.body(13, weight: 500)).lineLimit(1)
                    }
                        .foregroundStyle(selected ? KColor.page : KColor.ink)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background {
                            if selected {
                                Capsule().fill(KColor.ink).matchedGeometryEffect(id: "thumb", in: namespace)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .frame(height: height)
        .background(Capsule().fill(KColor.card))
        .overlay(Capsule().strokeBorder(KColor.line, lineWidth: 1))
    }
}

// MARK: - Veld

/// Zoekveld: een pil van 40 px, wit met een lijn, zoals de knoppen.
struct KSearchField: View {
    let placeholder: String
    @Binding var text: String
    @FocusState private var focused: Bool
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(KColor.inkMuted)
            TextField("", text: $text, prompt: Text(placeholder).foregroundStyle(KColor.inkMuted))
                .textFieldStyle(.plain)
                .font(KFont.body(14))
                .foregroundStyle(KColor.ink)
                .focused($focused)
            if !text.isEmpty {
                Button { text = "" } label: { Image(systemName: "xmark.circle.fill") }
                    .buttonStyle(.plain)
                    .foregroundStyle(KColor.inkMuted)
            }
        }
        .padding(.horizontal, 16)
        .frame(height: 40)
        .background(Capsule().fill(KColor.card))
        .overlay(Capsule().strokeBorder(focused ? KColor.ink.opacity(0.45) : hovering ? KColor.ink.opacity(0.25) : KColor.line, lineWidth: 1))
        .onHover { hovering = $0 }
    }
}

// MARK: - Kaarten, meldingen, lijstregels

/// Witte kaart met een lijn, zonder schaduw.
struct KCard<Content: View>: View {
    var padding: CGFloat = 12
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0, content: content)
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(KColor.card))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(KColor.line, lineWidth: 1))
    }
}

/// Melding in een zachte kleur: informatie (wit), waarschuwing, fout of gelukt.
struct KCallout<Actions: View>: View {
    enum Tone { case info, warning, danger, success }

    var tone: Tone = .info
    let systemImage: String
    let text: String
    @ViewBuilder var actions: () -> Actions

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: systemImage)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(ink)
                .padding(.top, 1)
            VStack(alignment: .leading, spacing: 8) {
                Text(text)
                    .kText(.small, ink)
                    .fixedSize(horizontal: false, vertical: true)
                actions()
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(background))
        .overlay {
            if tone == .info {
                RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(KColor.line, lineWidth: 1)
            }
        }
    }

    private var background: Color {
        switch tone {
        case .info: return KColor.card
        case .warning: return KColor.warningSoft
        case .danger: return KColor.dangerSoft
        case .success: return KColor.successSoft
        }
    }

    private var ink: Color {
        switch tone {
        case .info: return KColor.ink
        case .warning: return KColor.warningInk
        case .danger: return KColor.dangerInk
        case .success: return KColor.successInk
        }
    }
}

extension KCallout where Actions == EmptyView {
    init(tone: Tone = .info, systemImage: String, text: String) {
        self.init(tone: tone, systemImage: systemImage, text: text) { EmptyView() }
    }
}

/// Lege toestand: pictogram, titel en uitleg.
struct KEmptyState: View {
    let systemImage: String
    let title: String
    var text: String = ""

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: systemImage)
                .font(.system(size: 28, weight: .regular))
                .foregroundStyle(KColor.inkMuted)
            Text(title).kText(.heading)
            if !text.isEmpty {
                Text(text)
                    .kText(.small, KColor.inkMuted)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Lijstregel: rond, met een laagje inkt bij hover.
struct KRowHover: ViewModifier {
    @State private var hovering = false

    func body(content: Content) -> some View {
        content
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .frame(minHeight: 36)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(hovering ? KColor.hover : .clear))
            .contentShape(Rectangle())
            .onHover { hovering = $0 }
    }
}

extension View {
    func kRow() -> some View { modifier(KRowHover()) }
}

/// Klein label boven een groep ("Sync-modus"): Inter 13/600, gedempt.
struct KSubheading: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text).kText(.subheading, KColor.inkMuted).padding(.horizontal, 4)
    }
}

// MARK: - Menu's

/// Binnen een Kinsmen-menu (popover): sluit het menu. `nil` in een gewoon (rechtsklik-)menu.
private struct KMenuDismissKey: EnvironmentKey {
    static let defaultValue: (() -> Void)? = nil
}

extension EnvironmentValues {
    var kMenuDismiss: (() -> Void)? {
        get { self[KMenuDismissKey.self] }
        set { self[KMenuDismissKey.self] = newValue }
    }
}

/// Voert een menukeuze pas uit als het menu echt dicht is. Een venster (map kiezen, vraag) dat opent
/// terwijl een menu nog openstaat, krijgt anders geen klikken.
@MainActor
func afterMenuCloses(_ action: @escaping @MainActor () -> Void) {
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
        RunLoop.main.perform(inModes: [.default]) {
            MainActor.assumeIsolated { action() }
        }
    }
}

/// Een keuze in een menu. In een Kinsmen-menu een eigen regel; in een rechtsklik-menu een gewone knop.
struct KMenuButton: View {
    let title: String
    var role: ButtonRole?
    let action: () -> Void
    @Environment(\.kMenuDismiss) private var dismiss
    @Environment(\.isEnabled) private var isEnabled
    @State private var hovering = false

    init(_ title: String, role: ButtonRole? = nil, action: @escaping () -> Void) {
        self.title = title
        self.role = role
        self.action = action
    }

    var body: some View {
        if let dismiss {
            Button {
                dismiss()
                afterMenuCloses(action)
            } label: {
                Text(title)
                    .font(KText.small.font)
                    .foregroundStyle(role == .destructive ? KColor.dangerInk : KColor.ink)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(hovering && isEnabled ? KColor.hover : .clear))
                    .contentShape(Rectangle())
                    .opacity(isEnabled ? 1 : 0.4)
            }
            .buttonStyle(.plain)
            .onHover { hovering = $0 }
        } else {
            Button(title, role: role) { afterMenuCloses(action) }
        }
    }
}

/// Een keuze die binnen het menu een volgende stap toont (het menu blijft open), met een pijltje.
struct KMenuStepButton: View {
    let title: String
    var detail: String?
    var back = false
    let action: () -> Void
    @State private var hovering = false

    init(_ title: String, detail: String? = nil, back: Bool = false, action: @escaping () -> Void) {
        self.title = title
        self.detail = detail
        self.back = back
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if back { Image(systemName: "chevron.left").font(.system(size: 10, weight: .semibold)) }
                Text(title).font(back ? KText.caption.font : KText.small.font).lineLimit(1)
                Spacer(minLength: 8)
                if let detail { Text(detail).kText(.caption, KColor.inkMuted).lineLimit(1) }
                if !back { Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold)).foregroundStyle(KColor.inkMuted) }
            }
            .foregroundStyle(back ? KColor.inkMuted : KColor.ink)
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(hovering ? KColor.hover : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

/// Kopje boven een groep keuzes.
struct KMenuSection<Content: View>: View {
    let title: String
    @ViewBuilder let content: () -> Content
    @Environment(\.kMenuDismiss) private var dismiss

    init(_ title: String, @ViewBuilder content: @escaping () -> Content) {
        self.title = title
        self.content = content
    }

    var body: some View {
        if dismiss != nil {
            VStack(alignment: .leading, spacing: 0) {
                Text(title)
                    .kText(.caption, KColor.inkMuted)
                    .padding(.horizontal, 10)
                    .padding(.top, 6)
                    .padding(.bottom, 2)
                content()
            }
        } else {
            Section(title) { content() }
        }
    }
}

struct KMenuDivider: View {
    @Environment(\.kMenuDismiss) private var dismiss

    var body: some View {
        if dismiss != nil {
            Rectangle().fill(KColor.line).frame(height: 1).padding(.vertical, 4).padding(.horizontal, 6)
        } else {
            Divider()
        }
    }
}

/// Uitleg in een menu, niet aan te klikken.
struct KMenuNote: View {
    let text: String
    @Environment(\.kMenuDismiss) private var dismiss

    init(_ text: String) { self.text = text }

    var body: some View {
        if dismiss != nil {
            Text(text)
                .kText(.caption, KColor.inkMuted)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
        } else {
            Text(text)
        }
    }
}

/// De inhoud van elk Kinsmen-menu: witte kaart, keuzes als regels. Gedeeld door alle menu's.
struct KMenuPanel<Content: View>: View {
    let close: () -> Void
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) { content() }
            .padding(6)
            .frame(minWidth: 210, maxWidth: 300, alignment: .leading)
            .environment(\.kMenuDismiss, close)
            .presentationBackground(KColor.card)
    }
}

/// Rechtsklik (of ctrl-klik) opent een Kinsmen-menu op de plek van de muis, in plaats van het menu van macOS.
/// Regel: dezelfde keuzes staan ook achter een zichtbare knop, want rechtsklikken ontdek je niet vanzelf.
struct KContextMenu<Menu: View>: ViewModifier {
    @ViewBuilder let menu: () -> Menu
    @State private var open = false
    @State private var anchor = UnitPoint.center

    func body(content: Content) -> some View {
        content
            .overlay {
                GeometryReader { geometry in
                    RightClickCatcher { point in
                        let size = geometry.size
                        anchor = UnitPoint(x: size.width > 0 ? point.x / size.width : 0.5,
                                           y: size.height > 0 ? point.y / size.height : 0.5)
                        open = true
                    }
                }
            }
            .popover(isPresented: $open, attachmentAnchor: .point(anchor), arrowEdge: .bottom) {
                KMenuPanel(close: { open = false }, content: menu)
            }
    }
}

extension View {
    /// Rechtsklikmenu in Kinsmen-stijl. Gebruik `KMenuButton`, `KMenuSection`, `KMenuDivider` en `KMenuNote` erin.
    func kContextMenu<Menu: View>(@ViewBuilder _ menu: @escaping () -> Menu) -> some View {
        modifier(KContextMenu(menu: menu))
    }
}

/// Vangt alleen rechtsklikken (en ctrl-klikken); gewone klikken en hover gaan er dwars doorheen.
private struct RightClickCatcher: NSViewRepresentable {
    let onRightClick: (CGPoint) -> Void

    func makeNSView(context: Context) -> CatcherView {
        let view = CatcherView()
        view.onRightClick = onRightClick
        return view
    }

    func updateNSView(_ view: CatcherView, context: Context) {
        view.onRightClick = onRightClick
    }

    final class CatcherView: NSView {
        var onRightClick: ((CGPoint) -> Void)?
        override var isFlipped: Bool { true }

        override func hitTest(_ point: NSPoint) -> NSView? {
            guard let event = NSApp.currentEvent else { return nil }
            let isRight = event.type == .rightMouseDown
                || (event.type == .leftMouseDown && event.modifierFlags.contains(.control))
            return isRight ? super.hitTest(point) : nil
        }

        override func rightMouseDown(with event: NSEvent) { report(event) }

        override func mouseDown(with event: NSEvent) {
            if event.modifierFlags.contains(.control) { report(event) } else { super.mouseDown(with: event) }
        }

        // Geen menu van macOS.
        override func menu(for event: NSEvent) -> NSMenu? { nil }

        private func report(_ event: NSEvent) {
            onRightClick?(convert(event.locationInWindow, from: nil))
        }
    }
}

/// Knop met alleen een pictogram (32 px) die een Kinsmen-menu opent. `bordered`: met witte cirkel en rand.
struct KIconMenu<Content: View>: View {
    let systemImage: String
    let help: String
    var bordered = false
    @ViewBuilder let content: () -> Content
    @State private var hovering = false
    @State private var open = false
    @Environment(\.isEnabled) private var isEnabled

    /// Alleen voor schermafbeeldingen in de automatische test: het menu opent vanzelf.
    var startOpen = false

    init(systemImage: String, help: String, bordered: Bool = false, startOpen: Bool = false,
         @ViewBuilder content: @escaping () -> Content) {
        self.systemImage = systemImage
        self.help = help
        self.bordered = bordered
        self.startOpen = startOpen
        self.content = content
    }

    var body: some View {
        Button { open.toggle() } label: {
            Image(systemName: systemImage)
                .font(.system(size: 13, weight: bordered ? .semibold : .medium))
                .foregroundStyle(KColor.ink)
                // Het deel-pictogram zit optisch te laag (de pijl steekt boven het bakje uit): iets omhoog.
                .offset(y: systemImage.hasPrefix("square.and.arrow.up") ? -1.5 : 0)
                .frame(width: 32, height: 32)
                .background(Circle().fill(bordered ? (hovering ? KColor.surfaceHover : KColor.card)
                                                   : (hovering || open ? KColor.hover : .clear)))
                .overlay(Circle().strokeBorder(bordered ? KColor.line : .clear, lineWidth: 1))
                .contentShape(Circle())
                .opacity(isEnabled ? 1 : 0.5)
        }
        .buttonStyle(.plain)
        .fixedSize()
        .onHover { hovering = $0 && isEnabled }
        .help(help)
        .onAppear {
            if startOpen { DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { open = true } }
        }
        .popover(isPresented: $open, arrowEdge: .bottom) {
            KMenuPanel(close: { open = false }, content: content)
        }
    }
}

/// Een lijstregel (pictogram, titel, uitleg) die een Kinsmen-menu opent, of meteen iets doet.
struct KActionRow<Content: View>: View {
    let systemImage: String
    let title: String
    var detail: String?
    var action: (() -> Void)?
    /// Alleen voor schermafbeeldingen in de automatische test: het menu opent vanzelf.
    var startOpen = false
    /// Aan welke kant het menu opent.
    var menuEdge: Edge = .trailing
    @ViewBuilder let menu: () -> Content
    @State private var hovering = false
    @State private var open = false
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button {
            if let action { action() } else { open.toggle() }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: systemImage)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(KColor.ink)
                    .frame(width: 32, height: 32)
                    .background(Circle().fill(KColor.raise))
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).kText(.bodyMedium).lineLimit(1)
                    if let detail { Text(detail).kText(.caption, KColor.inkMuted).lineLimit(1) }
                }
                Spacer(minLength: 8)
                Image(systemName: action == nil ? "chevron.down" : "chevron.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(KColor.inkMuted)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(hovering || open ? KColor.hover : .clear))
            .contentShape(Rectangle())
            .opacity(isEnabled ? 1 : 0.45)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 && isEnabled }
        .onAppear {
            if startOpen { DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { open = true } }
        }
        .popover(isPresented: $open, arrowEdge: menuEdge) {
            KMenuPanel(close: { open = false }, content: menu)
        }
    }
}

extension KActionRow where Content == EmptyView {
    /// Zonder menu: meteen iets doen. (Eigen label, zodat een menu nooit per ongeluk als actie wordt gelezen.)
    init(systemImage: String, title: String, detail: String? = nil, perform: @escaping () -> Void) {
        self.init(systemImage: systemImage, title: title, detail: detail, action: perform) { EmptyView() }
    }
}

/// Knop om een familie open of dicht te klappen.
struct KDisclosureButton: View {
    @Binding var isExpanded: Bool

    var body: some View {
        Button {
            withAnimation(.easeOut(duration: 0.15)) { isExpanded.toggle() }
        } label: {
            Image(systemName: "chevron.right")
                .font(.system(size: 11, weight: .semibold))
                .rotationEffect(.degrees(isExpanded ? 90 : 0))
                .foregroundStyle(KColor.inkMuted)
                .frame(width: 20, height: 20)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
#endif
