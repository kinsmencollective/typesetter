#if os(macOS)
import AppKit
import SwiftUI
import TypesetterCore

// De Activiteit-kolom en het overzicht boven de bibliotheek (richting B).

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

/// Rechts naast de lijst als er geen font gekozen is: een tijdlijn van wat er gebeurde.
struct ActivityPanel: View {
    @EnvironmentObject private var coordinator: SyncCoordinator
    @ObservedObject private var store = ActivityStore.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(L10n.t("Activiteit", "Activity"))
                .font(KFont.display(21, weight: 600))
                .foregroundStyle(KColor.ink)
            if store.log.entries.isEmpty {
                Text(L10n.t("Hier zie je wat er gebeurt: fonts die je toevoegt, die van je andere Mac komen, en wat je deelt of uitzet.",
                            "Here you'll see what happens: fonts you add, fonts from your other Mac, and what you share or turn off."))
                    .kText(.small, KColor.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            } else {
                ScrollView {
                    ZStack(alignment: .topLeading) {
                        Rectangle().fill(KColor.line).frame(width: 1).padding(.leading, 19).padding(.vertical, 12)
                        LazyVStack(alignment: .leading, spacing: 16) {
                            ForEach(store.log.entries.prefix(80)) { ActivityRow(entry: $0) }
                        }
                    }
                }
                .scrollIndicators(.never)
            }
            Button {
                coordinator.installFonts()
            } label: {
                Label(L10n.t("Fonts toevoegen…", "Add fonts…"), systemImage: "plus").frame(maxWidth: .infinity)
            }
            .buttonStyle(.kinsmen(.secondary, .md))
        }
        .padding(22)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

struct ActivityRow: View {
    let entry: ActivityEntry

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(entry.isAddition ? KColor.onSignal : KColor.ink)
                .frame(width: 40, height: 40)
                .background(Circle().fill(entry.isAddition ? KColor.signal : KColor.card))
                .overlay(alignment: .topTrailing) {
                    if entry.count > 0 {
                        Text(entry.count > 99 ? "99+" : "\(entry.count)")
                            .font(KFont.body(10, weight: 600))
                            .foregroundStyle(KColor.signal)
                            .padding(.horizontal, 5)
                            .frame(minWidth: 18, minHeight: 18)
                            .background(Capsule().fill(KColor.switchOn))
                            .offset(x: 6, y: -4)
                    }
                }
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.title).kText(.bodyMedium).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                Text([Self.when(entry.date), entry.detail].filter { !$0.isEmpty }.joined(separator: " · "))
                    .kText(.caption, KColor.inkMuted)
                    .lineLimit(2)
            }
            .padding(.top, 3)
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }

    private var icon: String {
        switch entry.kind {
        case .added: return "plus"
        case .google: return "globe"
        case .received: return "arrow.down"
        case .sent: return "arrow.up"
        case .removed: return "minus"
        case .shared: return "person.2"
        case .unshared: return "person.badge.minus"
        case .turnedOff: return "moon"
        case .turnedOn: return "sun.max"
        }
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

/// Boven de bibliotheek: deze Mac, en hoe je fonts verdeeld zijn over de soorten (een vlak per soort, groot naar klein).
/// Klik op een vlak om alleen die soort te zien.
struct LibraryOverview: View {
    @EnvironmentObject private var coordinator: SyncCoordinator
    let families: [CatalogFamily]
    @Binding var kind: FontKind?

    private struct Share: Identifiable {
        let kind: FontKind
        let count: Int
        let percent: Int
        var id: FontKind { kind }
    }

    private var shares: [Share] {
        var counts: [FontKind: Int] = [:]
        for family in families where family.representative.kind != .unknown { counts[family.representative.kind, default: 0] += 1 }
        // Aandeel van de families waarvan de soort bekend is, zodat de vlakken samen op 100 % uitkomen.
        let total = max(counts.values.reduce(0, +), 1)
        return counts.filter { $0.value > 0 }
            .sorted { $0.value > $1.value }
            .prefix(5)
            .map { Share(kind: $0.key, count: $0.value, percent: Int((Double($0.value) * 100 / Double(total)).rounded())) }
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            macCard
            let items = shares
            ForEach(Array(items.enumerated()), id: \.element.id) { index, share in
                block(share, index: index)
            }
            if items.isEmpty { Spacer(minLength: 0) }
        }
        .frame(height: 150, alignment: .top)
    }

    private var macCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Image(systemName: "laptopcomputer")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(KColor.ink)
                    .frame(width: 36, height: 36)
                    .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(KColor.pill))
                VStack(alignment: .leading, spacing: 0) {
                    Text(L10n.t("Deze Mac", "This Mac")).kText(.caption, KColor.inkMuted)
                    Text(coordinator.deviceName).font(KFont.display(15, weight: 600)).foregroundStyle(KColor.ink).lineLimit(1)
                }
            }
            .padding(.horizontal, 2)
            infoRow(L10n.t("Andere Mac", "Other Mac"), otherMacs)
            infoRow(L10n.t("Team", "Team"), teamText)
        }
        .padding(12)
        .frame(width: 228, height: 150, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 26, style: .continuous).fill(KColor.raise))
    }

    private var otherMacs: String {
        let others = (coordinator.report?.deviceNames ?? []).filter { $0 != coordinator.deviceName }
        return others.isEmpty ? L10n.t("Nog geen", "None yet") : others.joined(separator: ", ")
    }

    private var teamText: String {
        guard let team = coordinator.teams.first else { return L10n.t("Nog geen team", "No team yet") }
        let extra = coordinator.teams.count > 1 ? " +\(coordinator.teams.count - 1)" : ""
        return L10n.t("\(team.name)\(extra) · \(team.fonts.count) gedeeld", "\(team.name)\(extra) · \(team.fonts.count) shared")
    }

    private func infoRow(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(label).font(KFont.body(10, weight: 500)).foregroundStyle(KColor.inkMuted)
            Text(value).font(KFont.body(12, weight: 500)).foregroundStyle(KColor.ink).lineLimit(1)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(KColor.card))
    }

    private func block(_ share: Share, index: Int) -> some View {
        let first = index == 0
        let heights: [CGFloat] = [150, 134, 118, 104, 92]
        let widths: [CGFloat] = [300, 210, 165, 140, 120]
        let isOn = kind == share.kind
        let fill = first ? KColor.signal : KColor.blocks[min(index - 1, KColor.blocks.count - 1)]
        let ink = first ? KColor.onSignal : KColor.ink
        return Button {
            withAnimation(.easeOut(duration: 0.15)) { kind = isOn ? nil : share.kind }
        } label: {
            ZStack(alignment: .topTrailing) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(KindChips.title(share.kind)).font(KFont.body(13, weight: 500)).lineLimit(1)
                    Spacer(minLength: 0)
                    HStack(alignment: .firstTextBaseline, spacing: 2) {
                        Text("\(share.percent)").font(KFont.display(first ? 42 : index == 1 ? 30 : 24, weight: 600))
                        Text("%").font(KFont.body(first ? 15 : 12, weight: 500))
                    }
                    .tracking(-0.5)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                if first {
                    Image(systemName: isOn ? "xmark" : "arrow.up.right")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(KColor.signal)
                        .frame(width: 36, height: 36)
                        .offset(x: 6, y: -6)
                        .background(Circle().fill(KColor.switchOn))
                }
            }
            .foregroundStyle(ink)
            .padding(first ? 20 : 16)
            .frame(minWidth: 84, maxWidth: widths[min(index, widths.count - 1)])
            .frame(height: heights[min(index, heights.count - 1)])
            .background(RoundedRectangle(cornerRadius: first ? 30 : 24, style: .continuous).fill(fill))
            .overlay {
                if isOn { RoundedRectangle(cornerRadius: first ? 30 : 24, style: .continuous).strokeBorder(KColor.ink, lineWidth: 2) }
            }
            .contentShape(RoundedRectangle(cornerRadius: first ? 30 : 24, style: .continuous))
        }
        .buttonStyle(.plain)
        .help(L10n.t("\(share.count) families · klik om alleen deze soort te zien", "\(share.count) families · click to show only this kind"))
        .accessibilityLabel("\(KindChips.title(share.kind)) \(share.percent)%")
    }
}
#endif
