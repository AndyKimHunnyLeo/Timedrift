import XCTest
import GRDB
@testable import Timedrift

final class ReportStoreTests: XCTestCase {
    var db: DatabaseManager!
    var store: ReportStore!

    override func setUpWithError() throws {
        db = try DatabaseManager(location: .inMemory)
        try Seeds.run(in: db.dbPool, selfBundleId: "ai.supahuman.Tests")
        store = ReportStore(dbPool: db.dbPool)
    }

    private func makePayload() -> WeeklyReportPayload {
        WeeklyReportPayload(totals: .zero, previousTotals: .zero,
                            heatmap: Array(repeating: Array(repeating:
                                HeatmapCell(dayIndex: 0, hour: 0, totalSeconds: 0, dominantCategoryId: nil),
                                count: 24), count: 7),
                            topApps: [], topSites: [], deepWorkSessions: [],
                            fragmentationRatio: 0, newcomers: [], departed: [], dataDays: 0)
    }

    func test_save_thenLoad_roundTrip() throws {
        let week = Date(timeIntervalSince1970: 1_715_000_000).weekRange.start
        try store.save(makePayload(), weekStart: week, now: Date())

        let loaded = store.load(weekStart: week)
        XCTAssertNotNil(loaded)
        XCTAssertEqual(loaded?.weekStart, week)
        XCTAssertTrue(loaded!.isUnread)
    }

    func test_save_isUpsertByWeekStart() throws {
        let week = Date(timeIntervalSince1970: 1_715_000_000).weekRange.start
        try store.save(makePayload(), weekStart: week, now: Date())
        try store.save(makePayload(), weekStart: week, now: Date())

        let count = try db.dbPool.read { db in
            try ReportRecord.fetchCount(db)
        }
        XCTAssertEqual(count, 1)
    }

    func test_recent_returnsDesc() throws {
        let cal = Calendar.current
        let w0 = Date(timeIntervalSince1970: 1_715_000_000).weekRange.start
        let w1 = cal.date(byAdding: .day, value: -7, to: w0)!
        let w2 = cal.date(byAdding: .day, value: -14, to: w0)!
        try store.save(makePayload(), weekStart: w1, now: Date())
        try store.save(makePayload(), weekStart: w0, now: Date())
        try store.save(makePayload(), weekStart: w2, now: Date())

        let r = store.recent(limit: 10)
        XCTAssertEqual(r.map(\.weekStart), [w0, w1, w2])
    }

    func test_markRead_setsReadAt() throws {
        let week = Date(timeIntervalSince1970: 1_715_000_000).weekRange.start
        try store.save(makePayload(), weekStart: week, now: Date())
        try store.markRead(weekStart: week, now: Date())

        let loaded = store.load(weekStart: week)
        XCTAssertNotNil(loaded?.readAt)
        XCTAssertFalse(loaded!.isUnread)
    }

    func test_unreadCount_reflectsState() throws {
        let cal = Calendar.current
        let w0 = Date(timeIntervalSince1970: 1_715_000_000).weekRange.start
        let w1 = cal.date(byAdding: .day, value: -7, to: w0)!
        try store.save(makePayload(), weekStart: w0, now: Date())
        try store.save(makePayload(), weekStart: w1, now: Date())
        XCTAssertEqual(store.unreadCount(), 2)
        try store.markRead(weekStart: w0, now: Date())
        XCTAssertEqual(store.unreadCount(), 1)
    }
}
