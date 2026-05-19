import XCTest
import GRDB
@testable import Timedrift

final class HistoryQueriesTests: XCTestCase {
    var db: DatabaseManager!
    var workId: Int64!
    var playId: Int64!
    var neutralId: Int64!

    override func setUpWithError() throws {
        db = try DatabaseManager(location: .inMemory)
        try Seeds.run(in: db.dbPool, selfBundleId: "ai.supahuman.Tests")
        try db.dbPool.read { db in
            workId    = try Category.filter(Category.Columns.key == "work").fetchOne(db)!.id!
            playId    = try Category.filter(Category.Columns.key == "play").fetchOne(db)!.id!
            neutralId = try Category.filter(Category.Columns.key == "neutral").fetchOne(db)!.id!
        }
    }

    private func insertActivity(bundleId: String,
                                appName: String? = nil,
                                category: Int64?,
                                start: Date,
                                end: Date) throws {
        try db.dbPool.write { db in
            var row = Activity(id: nil,
                               uuid: UUID().uuidString,
                               bundleId: bundleId,
                               appName: appName ?? bundleId,
                               windowTitle: nil,
                               startTime: start,
                               endTime: end,
                               isIdle: false,
                               categoryId: category,
                               createdAt: start)
            try row.insert(db)
        }
    }

    // MARK: - rangeSummary

    func test_rangeSummary_aggregatesAcrossMultipleDays() throws {
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        let yesterday = cal.date(byAdding: .day, value: -1, to: today)!

        try insertActivity(bundleId: "com.apple.dt.Xcode",
                           category: workId,
                           start: yesterday.addingTimeInterval(3600),
                           end:   yesterday.addingTimeInterval(3600 + 1800))  // 30m
        try insertActivity(bundleId: "com.apple.dt.Xcode",
                           category: workId,
                           start: today.addingTimeInterval(3600),
                           end:   today.addingTimeInterval(3600 + 600))       // 10m
        try insertActivity(bundleId: "com.spotify.client",
                           category: playId,
                           start: today.addingTimeInterval(7200),
                           end:   today.addingTimeInterval(7200 + 1200))      // 20m

        let interval = HistoryRange.last7Days.resolve()
        let summary = try db.dbPool.read { try HistoryQueries.rangeSummary($0, range: interval) }

        XCTAssertEqual(summary.byCategory[workId] ?? 0, 1800 + 600, accuracy: 0.5)
        XCTAssertEqual(summary.byCategory[playId] ?? 0, 1200, accuracy: 0.5)
        XCTAssertNil(summary.byCategory[neutralId])
    }

    func test_rangeSummary_clipsAtRangeBoundary() throws {
        let cal = Calendar.current
        let interval = HistoryRange.last7Days.resolve()
        // activity that started before the window and ended inside it
        let start = interval.start.addingTimeInterval(-1800)
        let end = interval.start.addingTimeInterval(1800)
        try insertActivity(bundleId: "com.apple.dt.Xcode",
                           category: workId,
                           start: start,
                           end: end)

        let summary = try db.dbPool.read { try HistoryQueries.rangeSummary($0, range: interval) }
        XCTAssertEqual(summary.byCategory[workId] ?? 0, 1800, accuracy: 0.5)
        _ = cal // silence unused
    }

    func test_rangeSummary_excludesActivityOutsideRange() throws {
        let interval = HistoryRange.last7Days.resolve()
        let before = interval.start.addingTimeInterval(-7200)
        try insertActivity(bundleId: "com.apple.dt.Xcode",
                           category: workId,
                           start: before,
                           end: before.addingTimeInterval(1800))

        let summary = try db.dbPool.read { try HistoryQueries.rangeSummary($0, range: interval) }
        XCTAssertNil(summary.byCategory[workId])
    }

    // MARK: - rangeTopAppsPerCategory

    func test_rangeTopAppsPerCategory_returnsTopAppsPerCategory() throws {
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())

        // Two work apps with different totals
        try insertActivity(bundleId: "com.apple.dt.Xcode", appName: "Xcode",
                           category: workId,
                           start: today.addingTimeInterval(3600),
                           end:   today.addingTimeInterval(3600 + 1800))  // 30m
        try insertActivity(bundleId: "com.figma.Desktop", appName: "Figma",
                           category: workId,
                           start: today.addingTimeInterval(7200),
                           end:   today.addingTimeInterval(7200 + 600))   // 10m

        // Two play apps
        try insertActivity(bundleId: "com.spotify.client", appName: "Spotify",
                           category: playId,
                           start: today.addingTimeInterval(10800),
                           end:   today.addingTimeInterval(10800 + 1200)) // 20m
        try insertActivity(bundleId: "com.youtube.app", appName: "YouTube",
                           category: playId,
                           start: today.addingTimeInterval(14400),
                           end:   today.addingTimeInterval(14400 + 300))  // 5m

        // Unclassified should NOT appear
        try insertActivity(bundleId: "com.unknown.app",
                           category: nil,
                           start: today.addingTimeInterval(18000),
                           end:   today.addingTimeInterval(18000 + 600))

        let interval = HistoryRange.last7Days.resolve()
        let result = try db.dbPool.read {
            try HistoryQueries.rangeTopAppsPerCategory($0, range: interval, limit: 5)
        }

        XCTAssertEqual(result[workId]?.map(\.bundleId), ["com.apple.dt.Xcode", "com.figma.Desktop"])
        XCTAssertEqual(result[playId]?.map(\.bundleId), ["com.spotify.client", "com.youtube.app"])
        XCTAssertNil(result[neutralId])
    }

    func test_rangeTopAppsPerCategory_respectsLimit() throws {
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        for i in 0..<6 {
            try insertActivity(bundleId: "com.app.\(i)",
                               category: workId,
                               start: today.addingTimeInterval(Double(i * 3600)),
                               end:   today.addingTimeInterval(Double(i * 3600 + 60 * (i + 1))))
        }
        let interval = HistoryRange.last7Days.resolve()
        let result = try db.dbPool.read {
            try HistoryQueries.rangeTopAppsPerCategory($0, range: interval, limit: 3)
        }
        XCTAssertEqual(result[workId]?.count, 3)
    }

    // MARK: - HistoryRange resolution

    func test_historyRange_last7Days_spans7CalendarDays() throws {
        let cal = Calendar.current
        let interval = HistoryRange.last7Days.resolve()
        let days = cal.dateComponents([.day], from: interval.start, to: interval.end).day
        XCTAssertEqual(days, 7)
    }

    func test_historyRange_custom_isEndInclusiveAtDayLevel() throws {
        let cal = Calendar.current
        let now = Date()
        let start = cal.startOfDay(for: cal.date(byAdding: .day, value: -3, to: now)!)
        let end = cal.startOfDay(for: now)
        let interval = HistoryRange.custom(start: start, end: end).resolve(now: now, calendar: cal)
        let days = cal.dateComponents([.day], from: interval.start, to: interval.end).day
        XCTAssertEqual(days, 4)  // inclusive of `end` day
    }
}
