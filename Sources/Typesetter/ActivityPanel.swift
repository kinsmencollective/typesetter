#if os(macOS)
import AppKit
import SwiftUI
import TypesetterCore

// Wat er onlangs gebeurde: rechts naast de lijst zolang er geen font gekozen is.

/// Het logboek van deze Mac: wat er is toegevoegd, gesynct, gedeeld, uit- of aangezet.
@MainActor
final class ActivityStore: ObservableObject {
    static let shared = ActivityStore()

    @Published private(set) var log: ActivityLog
    private let url: URL
    private let isDemo = ProcessInfo.processInfo.environment["TYPESETTER_DEMO"] == "1"

    private init() {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("nl.kinsmen.typesetter", isDirectory: true)
        url = support.appendingPathComponent("activity.json")
        log = ActivityLog.load(from: url)
        if isDemo && log.entries.isEmpty && ProcessInfo.processInfo.environment["TYPESETTER_DEMO_ACTIVITY_EMPTY"] != "1" { log = Self.demo }
    }

    func record(_ kind: ActivityEntry.Kind, _ title: String, _ detail: String = "", count: Int = 0) {
        log.add(ActivityEntry(kind: kind, title: title, detail: detail, count: count))
        if !isDemo { try? log.save(to: url) }
    }

    /// Voor de schermafbeeldingen in de automatische test.
    private static var demo: ActivityLog {
        let now = Date()
        return ActivityLog(entries: [
            ActivityEntry(date: now.addingTimeInterval(-300), kind: .google, title: L10n.t("Lobster toegevoegd", "Lobster added"),
                          detail: L10n.t("van Google Fonts", "from Google Fonts"), count: 1),
            ActivityEntry(date: now.addingTimeInterval(-4000), kind: .received, title: L10n.t("Fonts binnengekomen", "Fonts arrived"),
                          detail: "Brand Sans Bold, Brand Sans Regular", count: 2),
            ActivityEntry(date: now.addingTimeInterval(-90000), kind: .shared, title: L10n.t("Gedeeld met Studio", "Shared with Studio"),
                          detail: L10n.t("bij Acme", "under Acme"), count: 3),
            ActivityEntry(date: now.addingTimeInterval(-200000), kind: .turnedOff, title: L10n.t("Uitgezet", "Turned off"),
                          detail: L10n.t("op deze Mac", "on this Mac"), count: 4),
        ])
    }
}

/// Rechts naast de lijst als er geen font gekozen is: in een paar regels wat er onlangs gebeurde.
struct ActivityPanel: View {
    @ObservedObject private var store = ActivityStore.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(L10n.t("Onlangs", "Lately"))
                .font(KFont.display(20, weight: 600))
                .tracking(-0.3)
                .foregroundStyle(KColor.ink)
                .padding(.bottom, 14)
            if store.log.entries.isEmpty {
                Text(L10n.t("Kies een font om het groot te zien. Hier komt ook te staan wat er gebeurt: fonts die je toevoegt, die van je andere Mac komen, en wat je deelt of uitzet.",
                            "Choose a font to see it large. This is also where you'll see what happens: fonts you add, fonts from your other Mac, and what you share or turn off."))
                    .kText(.small, KColor.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(store.log.entries.prefix(80)) { ActivityRow(entry: $0) }
                    }
                }
                .scrollIndicators(.never)
            }
        }
        .padding(.horizontal, 26)
        .padding(.top, 28)
        .padding(.bottom, 20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

/// Eén regel: wanneer, wat, en een stip in lime als er iets bij kwam.
struct ActivityRow: View {
    let entry: ActivityEntry

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Circle()
                .fill(entry.isAddition ? KColor.signal : KColor.line)
                .frame(width: 7, height: 7)
                .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 4 }
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.count > 1 ? "\(entry.title) (\(entry.count))" : entry.title)
                    .kText(.small)
                    .fixedSize(horizontal: false, vertical: true)
                Text([Self.when(entry.date), entry.detail].filter { !$0.isEmpty }.joined(separator: " · "))
                    .kText(.caption, KColor.inkMuted)
                    .lineLimit(2)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 10)
        .overlay(alignment: .bottom) { Rectangle().fill(KColor.line).frame(height: 1) }
        .accessibilityElement(children: .combine)
    }

    /// "Vandaag 12:40", "Gisteren 09:12" of "24 dec".
    static func when(_ date: Date) -> String {
        let calendar = Calendar.current
        let time = date.formatted(date: .omitted, time: .shortened)
        if calendar.isDateInToday(date) { return L10n.t("Vandaag \(time)", "Today \(time)") }
        if calendar.isDateInYesterday(date) { return L10n.t("Gisteren \(time)", "Yesterday \(time)") }
        return date.formatted(.dateTime.day().month(.abbreviated))
    }
}
#endif
