#if os(macOS)
import SwiftUI
import TypesetterCore

/// Overzicht van wat de allereerste sync op deze Mac gaat doen, vóórdat er iets verandert.
struct FirstSyncView: View {
    @EnvironmentObject private var coordinator: SyncCoordinator

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(L10n.t("Eerste sync op deze Mac", "First sync on this Mac"))
                .kText(.section)
            Text(L10n.t("Dit gaat er gebeuren. Er verandert pas iets als je op Start sync klikt.",
                        "This is what will happen. Nothing changes until you click Start sync."))
                .kText(.lead, KColor.inkMuted)
                .fixedSize(horizontal: false, vertical: true)

            if let preview = coordinator.preview {
                KCard(padding: 16) {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 14) {
                            section(L10n.t("Naar je bibliotheek in iCloud", "Added to your iCloud library"),
                                    preview.uploaded, "icloud.and.arrow.up")
                            section(L10n.t("Nieuw op deze Mac", "New on this Mac"),
                                    preview.installed, "plus.circle")
                            section(L10n.t("Bijgewerkt naar een nieuwere versie", "Updated to a newer version"),
                                    preview.replaced, "arrow.up.circle")
                            section(L10n.t("Van deze Mac verwijderd (eerder op een andere Mac verwijderd; 30 dagen terug te zetten)",
                                           "Removed from this Mac (removed earlier on another Mac; restorable for 30 days)"),
                                    preview.removed, "trash", danger: true)
                            section(L10n.t("Nog onderweg uit iCloud (komt vanzelf)", "Still arriving from iCloud (will follow)"),
                                    preview.waiting, "hourglass")
                            section(L10n.t("Blijft alleen op deze Mac (niet op de hoofd-Mac)", "Stays on this Mac only (not on the main Mac)"),
                                    preview.localOnly, "laptopcomputer")
                            if nothingToDo(preview) {
                                Text(L10n.t("Alles is al gelijk. Er hoeft niets te gebeuren.", "Everything already matches. Nothing to do."))
                                    .kText(.body)
                            }
                            let excluded = preview.localFonts.filter(\.excluded).count
                            if excluded > 0 {
                                Text(L10n.t("\(L10n.fonts(excluded)) met Niet syncen blijven buiten beschouwing.",
                                            "\(L10n.fonts(excluded)) set to Don't sync are left alone."))
                                    .kText(.caption, KColor.inkMuted)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(maxHeight: 320)
                }

                Text(L10n.t("Tip: wil je een font niet syncen? Kies Later, rechtsklik in het venster op de familie en kies Niet syncen.",
                            "Tip: don't want to sync a font? Choose Later, right-click the family in the window and choose Don't sync."))
                    .kText(.caption, KColor.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                ProgressView().controlSize(.small).frame(maxWidth: .infinity)
            }

            HStack(spacing: 8) {
                Spacer()
                Button(L10n.t("Later", "Later")) { coordinator.postponeFirstSync() }
                    .buttonStyle(.kinsmen(.outline, .md))
                    .keyboardShortcut(.cancelAction)
                Button(L10n.t("Start sync", "Start sync")) { coordinator.confirmFirstSync() }
                    .buttonStyle(.kinsmen(.primary, .md))
                    .keyboardShortcut(.defaultAction)
                    .disabled(coordinator.preview == nil)
            }
        }
        .padding(24)
        .frame(width: 500)
        .background(KColor.page)
        .tint(KColor.ink)
    }

    private func nothingToDo(_ r: SyncReport) -> Bool {
        r.uploaded.isEmpty && r.installed.isEmpty && r.replaced.isEmpty && r.removed.isEmpty && r.waiting.isEmpty
    }

    @ViewBuilder
    private func section(_ title: String, _ names: [String], _ symbol: String, danger: Bool = false) -> some View {
        if !names.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Image(systemName: symbol)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(danger ? KColor.dangerInk : KColor.ink)
                    Text(title).kText(.bodyMedium, danger ? KColor.dangerInk : KColor.ink)
                    Spacer(minLength: 8)
                    Text(L10n.fonts(names.count))
                        .kText(.caption, danger ? KColor.dangerInk : KColor.ink)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(danger ? KColor.dangerSoft : KColor.raise))
                }
                Text(names.sorted().joined(separator: ", "))
                    .kText(.small, KColor.inkMuted)
                    .lineLimit(6)
                    .textSelection(.enabled)
                    .padding(.leading, 21)
            }
        }
    }
}
#endif
