#if os(macOS)
import SwiftUI
import TypesetterCore

/// Overzicht van wat de allereerste sync op deze Mac gaat doen, vóórdat er iets verandert.
struct FirstSyncView: View {
    @EnvironmentObject private var coordinator: SyncCoordinator

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(L10n.t("Eerste sync op deze Mac", "First sync on this Mac"))
                .font(.title2.bold())
            Text(L10n.t("Dit gaat er gebeuren. Er verandert pas iets als je op Start sync klikt.",
                        "This is what will happen. Nothing changes until you click Start sync."))
                .foregroundStyle(.secondary)

            if let preview = coordinator.preview {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        section(L10n.t("Naar je bibliotheek in iCloud", "Added to your iCloud library"),
                                preview.uploaded, "icloud.and.arrow.up")
                        section(L10n.t("Nieuw op deze Mac", "New on this Mac"),
                                preview.installed, "plus.circle")
                        section(L10n.t("Bijgewerkt naar een nieuwere versie", "Updated to a newer version"),
                                preview.replaced, "arrow.up.circle")
                        section(L10n.t("Van deze Mac verwijderd (eerder op een andere Mac verwijderd; 30 dagen terug te zetten)",
                                       "Removed from this Mac (removed earlier on another Mac; restorable for 30 days)"),
                                preview.removed, "trash")
                        section(L10n.t("Nog onderweg uit iCloud (komt vanzelf)", "Still arriving from iCloud (will follow)"),
                                preview.waiting, "hourglass")
                        if nothingToDo(preview) {
                            Text(L10n.t("Alles is al gelijk. Er hoeft niets te gebeuren.", "Everything already matches. Nothing to do."))
                        }
                        let excluded = preview.localFonts.filter(\.excluded).count
                        if excluded > 0 {
                            Text(L10n.t("\(L10n.fonts(excluded)) met Niet syncen blijven buiten beschouwing.",
                                        "\(L10n.fonts(excluded)) set to Don't sync are left alone."))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 320)

                Text(L10n.t("Tip: wil je een font niet syncen? Zet hem dan eerst uit in het menubalk-menu onder Fonts.",
                            "Tip: don't want to sync a font? Switch it off first in the menu bar menu under Fonts."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                ProgressView()
            }

            HStack {
                Spacer()
                Button(L10n.t("Later", "Later")) { coordinator.postponeFirstSync() }
                    .keyboardShortcut(.cancelAction)
                Button(L10n.t("Start sync", "Start sync")) { coordinator.confirmFirstSync() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(coordinator.preview == nil)
            }
        }
        .padding(20)
        .frame(width: 480)
    }

    private func nothingToDo(_ r: SyncReport) -> Bool {
        r.uploaded.isEmpty && r.installed.isEmpty && r.replaced.isEmpty && r.removed.isEmpty && r.waiting.isEmpty
    }

    @ViewBuilder
    private func section(_ title: String, _ names: [String], _ symbol: String) -> some View {
        if !names.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Label("\(title): \(L10n.fonts(names.count))", systemImage: symbol)
                    .font(.headline)
                Text(names.sorted().joined(separator: ", "))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(6)
                    .textSelection(.enabled)
            }
        }
    }
}
#endif
