#if os(macOS)
import AppKit
import SwiftUI
import TypesetterCore

/// Dubbele, kapotte en verouderde fonts, met uitleg en (waar dat veilig kan) een knop om op te ruimen.
struct ProblemsView: View {
    @EnvironmentObject private var coordinator: SyncCoordinator
    @EnvironmentObject private var catalog: FontCatalog
    @State private var note: String?
    @State private var busy = false

    private var removable: [String] { catalog.issues.flatMap(\.removablePaths) }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            header
            if let note {
                KCallout(tone: .success, systemImage: "checkmark.circle", text: note) {
                    Button(L10n.t("Oké", "OK")) { self.note = nil }.buttonStyle(.kinsmen(.ghost, .sm))
                }
            }
            if !catalog.checkedOnce || (catalog.checking && catalog.issues.isEmpty) {
                VStack(spacing: 10) {
                    ProgressView().controlSize(.small)
                    Text(L10n.t("Fonts controleren…", "Checking fonts…")).kText(.small, KColor.inkMuted)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if catalog.issues.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "checkmark.seal")
                        .font(.system(size: 30, weight: .regular))
                        .foregroundStyle(KColor.successInk)
                    Text(L10n.t("Alles in orde", "All good")).kText(.heading)
                    Text(L10n.t("Geen dubbele, kapotte of verouderde fonts gevonden.", "No duplicate, damaged or outdated fonts found."))
                        .kText(.small, KColor.inkMuted)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(KColor.card)
                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(KColor.line, lineWidth: 1))
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        if !removable.isEmpty { cleanUpBanner }
                        ForEach(FontIssueKind.allCases, id: \.self) { kind in
                            let issues = catalog.issues.filter { $0.kind == kind }
                            if !issues.isEmpty { section(kind, issues) }
                        }
                    }
                    .padding(.bottom, 8)
                }
            }
        }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 12) {
            Text(L10n.t("Problemen", "Problems"))
                .font(KFont.display(28, weight: 600))
                .tracking(-0.6)
                .foregroundStyle(KColor.ink)
            if catalog.checkedOnce {
                KCountPill(text: catalog.issues.isEmpty ? L10n.t("Alles in orde", "All good")
                           : L10n.t("\(catalog.issues.count) gevonden", "\(catalog.issues.count) found"))
            }
            Spacer(minLength: 12)
            if catalog.checking { ProgressView().controlSize(.small) }
            Button {
                catalog.checkProblems()
            } label: {
                Label(L10n.t("Opnieuw controleren", "Check again"), systemImage: "arrow.clockwise")
            }
            .buttonStyle(.kinsmen(.outline, .md))
            .disabled(catalog.checking)
        }
    }

    private var cleanUpBanner: some View {
        let count = removable.count
        return HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(count == 1 ? L10n.t("1 extra bestand kan weg", "1 extra file can go")
                     : L10n.t("\(count) extra bestanden kunnen weg", "\(count) extra files can go"))
                    .kText(.bodyMedium)
                Text(L10n.t("Fonts die meer dan eens in je Fonts-map staan. De sync gebruikt alleen het exemplaar met de hoogste versie; de rest kan veilig naar de Prullenmand. Je andere Mac merkt daar niets van.",
                            "Fonts that are in your Fonts folder more than once. Sync only uses the copy with the highest version; the rest can safely go to the Trash. Your other Mac won't notice."))
                    .kText(.small, KColor.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 12)
            Button {
                remove(removable)
            } label: {
                Label(L10n.t("Ruim alles op", "Clean up all"), systemImage: "sparkles")
            }
            .buttonStyle(.kinsmen(.primary, .md))
            .disabled(busy)
        }
        .padding(20)
        .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(KColor.card))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(KColor.line, lineWidth: 1))
    }

    private func section(_ kind: FontIssueKind, _ issues: [FontIssue]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                Text("\(IssueText.title(kind)) (\(issues.count))").kText(.subheading)
                Text(IssueText.explanation(kind)).kText(.small, KColor.inkMuted).fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 4)
            VStack(spacing: 0) {
                ForEach(Array(issues.enumerated()), id: \.element.id) { index, issue in
                    if index > 0 { Rectangle().fill(KColor.line).frame(height: 1) }
                    IssueRow(issue: issue, busy: busy) { remove(issue.removablePaths) }
                }
            }
            .background(KColor.card)
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(KColor.line, lineWidth: 1))
        }
    }

    private func remove(_ paths: [String]) {
        let folder = FontCatalog.fontsFolder
        let relative = paths.filter { $0.hasPrefix(folder) }.map { String($0.dropFirst(folder.count)) }
        busy = true
        Task {
            note = await coordinator.removeDuplicateFiles(relative)
            busy = false
        }
    }
}

/// Eén probleem, zoals een plug-in in KC Plugin Manager: links de naam, rechts het label en de knoppen.
struct IssueRow: View {
    let issue: FontIssue
    let busy: Bool
    let clean: () -> Void
    @State private var expanded = false

    private var title: String {
        issue.family.isEmpty
            ? (issue.copies.count == 1 ? issue.copies[0].fileName : L10n.t("\(issue.copies.count) bestanden", "\(issue.copies.count) files"))
            : issue.family
    }

    private var subtitle: String {
        let files = issue.copies.count == 1 ? L10n.t("1 bestand", "1 file") : L10n.t("\(issue.copies.count) bestanden", "\(issue.copies.count) files")
        if issue.kind == .unreadable { return files }
        let styles = issue.fontCount == 1 ? L10n.t("1 stijl", "1 style") : L10n.t("\(issue.fontCount) stijlen", "\(issue.fontCount) styles")
        return "\(styles) · \(files)"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 16) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(KFont.display(18, weight: 600)).tracking(-0.27).foregroundStyle(KColor.ink).lineLimit(1)
                    Text(subtitle).kText(.small, KColor.inkMuted)
                }
                .frame(minWidth: 160, alignment: .leading)
                Spacer(minLength: 12)
                IssuePill(kind: issue.kind)
                Button {
                    withAnimation(.easeOut(duration: 0.15)) { expanded.toggle() }
                } label: {
                    Label(expanded ? L10n.t("Verberg bestanden", "Hide files") : L10n.t("Bekijk bestanden", "Show files"),
                          systemImage: expanded ? "chevron.up" : "chevron.down")
                }
                .buttonStyle(.kinsmen(.outline, .sm))
                if !issue.removablePaths.isEmpty {
                    Button(action: clean) {
                        Label(L10n.t("Ruim op", "Clean up"), systemImage: "trash")
                    }
                    .buttonStyle(.kinsmen(.destructive, .sm))
                    .disabled(busy)
                }
            }
            if expanded {
                VStack(spacing: 0) {
                    ForEach(Array(issue.copies.enumerated()), id: \.offset) { index, copy in
                        if index > 0 { Rectangle().fill(KColor.line).frame(height: 1) }
                        CopyRow(copy: copy, showName: issue.fontCount > 1 && issue.kind != .unreadable)
                    }
                }
                .padding(.horizontal, 14)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(KColor.raise))
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 16)
    }
}

/// Eén bestand binnen een probleem.
struct CopyRow: View {
    let copy: FontFileCopy
    let showName: Bool

    private var location: String {
        switch copy.source {
        case .mine: return L10n.t("Mijn fonts", "My fonts")
        case .system: return "macOS"
        case .adobe: return "Adobe Fonts"
        case .other: return (copy.path as NSString).deletingLastPathComponent
        }
    }

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                if showName { Text(copy.postScriptName).kText(.caption, KColor.inkMuted) }
                Text(copy.source == .adobe ? L10n.t("verborgen bestand van Adobe", "hidden Adobe file") : copy.fileName)
                    .kText(.bodyMedium)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text([location, copy.version].filter { !$0.isEmpty }.joined(separator: " · "))
                    .kText(.caption, KColor.inkMuted)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer(minLength: 8)
            if copy.active { SourcePill(text: L10n.t("In gebruik", "In use"), tone: .success) }
            if copy.removable { SourcePill(text: L10n.t("Kan weg", "Can go"), tone: .outline) }
            if copy.source != .adobe {
                Button {
                    let url = URL(fileURLWithPath: copy.path)
                    if FileManager.default.fileExists(atPath: url.path) {
                        NSWorkspace.shared.activateFileViewerSelecting([url])
                    } else {
                        NSWorkspace.shared.open(url.deletingLastPathComponent())
                    }
                } label: { Image(systemName: "folder") }
                .buttonStyle(.kinsmen(.ghost, .sm, iconOnly: true))
                .help(L10n.t("Toon in Finder", "Show in Finder"))
            }
        }
        .padding(.vertical, 10)
    }
}

/// Label met de soort probleem, in de zachte kleuren van het designsysteem.
struct IssuePill: View {
    let kind: FontIssueKind

    var body: some View {
        let danger = kind == .unreadable
        Text(IssueText.pill(kind))
            .font(KFont.body(13, weight: 500))
            .foregroundStyle(danger ? KColor.dangerInk : KColor.warningInk)
            .padding(.horizontal, 12)
            .frame(height: 28)
            .background(Capsule().fill(danger ? KColor.dangerSoft : KColor.warningSoft))
            .fixedSize()
    }
}

enum IssueText {
    static func title(_ kind: FontIssueKind) -> String {
        switch kind {
        case .duplicate: return L10n.t("Dubbel in je Fonts-map", "Duplicate in your Fonts folder")
        case .shadowsSystem: return L10n.t("Zelfde naam als een font van Apple", "Same name as an Apple font")
        case .alsoAdobe: return L10n.t("Ook via Adobe Fonts", "Also from Adobe Fonts")
        case .installedTwice: return L10n.t("Op twee plekken geïnstalleerd", "Installed in two places")
        case .type1: return L10n.t("Verouderd formaat (Type 1)", "Outdated format (Type 1)")
        case .unreadable: return L10n.t("Niet te lezen", "Can't be read")
        }
    }

    static func pill(_ kind: FontIssueKind) -> String {
        switch kind {
        case .duplicate: return L10n.t("Dubbel", "Duplicate")
        case .shadowsSystem: return L10n.t("Botst met macOS", "Clashes with macOS")
        case .alsoAdobe: return L10n.t("Dubbel met Adobe", "Duplicate with Adobe")
        case .installedTwice: return L10n.t("Twee plekken", "Two places")
        case .type1: return "Type 1"
        case .unreadable: return L10n.t("Kapot", "Damaged")
        }
    }

    static func explanation(_ kind: FontIssueKind) -> String {
        switch kind {
        case .duplicate:
            return L10n.t("Hetzelfde font staat in meer dan één bestand. Typesetter gebruikt het bestand met de hoogste versie; de andere kun je veilig opruimen.",
                          "The same font is in more than one file. Typesetter uses the file with the highest version; you can safely clean up the others.")
        case .shadowsSystem:
            return L10n.t("Je hebt een font met dezelfde naam als een font van macOS. Apps kunnen dan het verkeerde exemplaar pakken. Haal je je eigen exemplaar uit je Fonts-map, dan verdwijnt het ook van je andere Mac.",
                          "You have a font with the same name as a macOS font. Apps may pick the wrong copy. If you remove your own copy from your Fonts folder, it also disappears from your other Mac.")
        case .alsoAdobe:
            return L10n.t("Dit font staat via Adobe Fonts én los op je Mac. Apps kunnen dan het verkeerde exemplaar pakken. Zet het uit in Creative Cloud, of haal je losse exemplaar weg (dan ook van je andere Mac).",
                          "This font is on your Mac via Adobe Fonts and as a separate file. Apps may pick the wrong copy. Turn it off in Creative Cloud, or remove your separate copy (also from your other Mac).")
        case .installedTwice:
            return L10n.t("Dit font staat in je eigen Fonts-map én op een andere plek, zoals /Library/Fonts (voor alle gebruikers van deze Mac). macOS gebruikt er één; de versies kunnen verschillen.",
                          "This font is in your own Fonts folder and somewhere else, such as /Library/Fonts (for all users of this Mac). macOS uses one; the versions may differ.")
        case .type1:
            return L10n.t("PostScript Type 1-fonts werken sinds 2023 niet meer in Photoshop, Illustrator en InDesign. Vraag de maker om een OpenType-versie (.otf).",
                          "PostScript Type 1 fonts no longer work in Photoshop, Illustrator and InDesign since 2023. Ask the foundry for an OpenType version (.otf).")
        case .unreadable:
            return L10n.t("Deze bestanden zijn kapot of geen geldig font. macOS en Typesetter slaan ze over. Vervang ze of gooi ze weg.",
                          "These files are damaged or not a valid font. macOS and Typesetter skip them. Replace or delete them.")
        }
    }
}
#endif
