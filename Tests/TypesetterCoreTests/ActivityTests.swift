import Foundation
import XCTest
@testable import TypesetterCore

final class ActivityTests: XCTestCase {
    func testNewestFirstAndMerge() {
        var log = ActivityLog()
        let start = Date(timeIntervalSince1970: 1_000_000)
        log.add(ActivityEntry(date: start, kind: .received, title: "Van je andere Mac", count: 2))
        log.add(ActivityEntry(date: start.addingTimeInterval(30), kind: .received, title: "Van je andere Mac", count: 3))
        XCTAssertEqual(log.entries.count, 1, "binnen twee minuten wordt het één regel")
        XCTAssertEqual(log.entries[0].count, 5)

        log.add(ActivityEntry(date: start.addingTimeInterval(60), kind: .google, title: "Lobster toegevoegd", count: 1))
        log.add(ActivityEntry(date: start.addingTimeInterval(600), kind: .received, title: "Van je andere Mac", count: 1))
        XCTAssertEqual(log.entries.map(\.kind), [.received, .google, .received])
        XCTAssertTrue(log.entries[1].isAddition)
        XCTAssertFalse(ActivityEntry(kind: .turnedOff, title: "x").isAddition)
    }

    func testLimitAndRoundTrip() throws {
        var log = ActivityLog()
        let start = Date(timeIntervalSince1970: 2_000_000)
        for i in 0..<(ActivityLog.limit + 25) {
            log.add(ActivityEntry(date: start.addingTimeInterval(Double(i) * 1000), kind: .added, title: "Fonts \(i)", count: 1))
        }
        XCTAssertEqual(log.entries.count, ActivityLog.limit)
        XCTAssertEqual(log.entries.first?.title, "Fonts \(ActivityLog.limit + 24)")

        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("activity-\(UUID().uuidString)", isDirectory: true)
            .appendingPathComponent("activity.json")
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        try log.save(to: url)
        let loaded = ActivityLog.load(from: url)
        XCTAssertEqual(loaded.entries.count, log.entries.count)
        XCTAssertEqual(loaded.entries.first?.title, log.entries.first?.title)
        XCTAssertEqual(ActivityLog.load(from: url.appendingPathExtension("missing")).entries, [])
    }
}
