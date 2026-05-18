import XCTest
import GRDB
@testable import WatchingYou

final class DashboardQueriesTimeTests: XCTestCase {
    var db: DatabaseManager!
    var workId: Int64!

    override func setUpWithError() throws {
        db = try DatabaseManager(location: .inMemory)
        try Seeds.run(in: db.dbPool, selfBundleId: "ai.supahuman.Tests")
        try db.dbPool.read { db in
            workId = try Category.filter(Category.Columns.key == "work").fetchOne(db)!.id!
        }
    }

    private func insertOpen(bundleId: String, category: Int64?, start: Date) throws {
        try db.dbPool.write { db in
            var row = Activity(id: nil,
                               uuid: UUID().uuidString,
                               bundleId: bundleId,
                               appName: bundleId,
                               windowTitle: nil,
                               startTime: start,
                               endTime: nil,
                               isIdle: false,
                               categoryId: category,
                               createdAt: start)
            try row.insert(db)
        }
    }

    private func insertClosed(bundleId: String, category: Int64?, start: Date, end: Date) throws {
        try db.dbPool.write { db in
            var row = Activity(id: nil,
                               uuid: UUID().uuidString,
                               bundleId: bundleId,
                               appName: bundleId,
                               windowTitle: nil,
                               startTime: start,
                               endTime: end,
                               isIdle: false,
                               categoryId: category,
                               createdAt: start)
            try row.insert(db)
        }
    }

    /// The bug we're fixing: an open session (endTime == nil) used to clip to the
    /// day's end (midnight). It must clip to `now` instead.
    func test_openSession_clipsToNow_notDayEnd() throws {
        let now = Date()
        let day = Calendar.current.startOfDay(for: now)
        let oneHourAgo = now.addingTimeInterval(-3600)
        try insertOpen(bundleId: "com.apple.dt.Xcode", category: workId, start: oneHourAgo)

        let summary = try db.dbPool.read { db in
            try DashboardQueries.summary(db, day: day, now: now)
        }
        XCTAssertEqual(summary.byCategory[workId] ?? 0, 3600, accuracy: 1.0)
    }

    /// An open session that started yesterday and is queried for today should
    /// be clipped to (today_start → now), not (today_start → today_end).
    func test_openSession_startedYesterday_clipsToNowForTodayQuery() throws {
        let now = Date()
        let today = Calendar.current.startOfDay(for: now)
        let yesterdayNoon = today.addingTimeInterval(-3600 * 12)
        try insertOpen(bundleId: "com.apple.dt.Xcode", category: workId, start: yesterdayNoon)

        let summary = try db.dbPool.read { db in
            try DashboardQueries.summary(db, day: today, now: now)
        }
        let expected = now.timeIntervalSince(today)
        XCTAssertEqual(summary.byCategory[workId] ?? 0, expected, accuracy: 1.0)
    }

    /// Same activity, queried for yesterday: it should be clipped to yesterday's
    /// full extent (yesterday_start → yesterday_end), independent of `now`.
    func test_openSession_pastDayQuery_clipsToDayEnd_notNow() throws {
        let now = Date()
        let today = Calendar.current.startOfDay(for: now)
        let yesterday = Calendar.current.date(byAdding: .day, value: -1, to: today)!
        let yesterdayNoon = yesterday.addingTimeInterval(3600 * 12)
        try insertOpen(bundleId: "com.apple.dt.Xcode", category: workId, start: yesterdayNoon)

        let summary = try db.dbPool.read { db in
            try DashboardQueries.summary(db, day: yesterday, now: now)
        }
        let expected = today.timeIntervalSince(yesterdayNoon)
        XCTAssertEqual(summary.byCategory[workId] ?? 0, expected, accuracy: 1.0)
    }

    /// Future activities (shouldn't really happen, but defensive): startTime
    /// after `now` produces zero, never a negative.
    func test_futureStart_producesZero() throws {
        let now = Date()
        let today = Calendar.current.startOfDay(for: now)
        let fiveMinutesAhead = now.addingTimeInterval(300)
        try insertClosed(bundleId: "com.future.App", category: workId,
                         start: fiveMinutesAhead,
                         end: fiveMinutesAhead.addingTimeInterval(60))

        let summary = try db.dbPool.read { db in
            try DashboardQueries.summary(db, day: today, now: now)
        }
        XCTAssertNil(summary.byCategory[workId])
    }

    /// topApps must also respect the now clip for open sessions.
    func test_topApps_openSessionUsesNow() throws {
        let now = Date()
        let day = Calendar.current.startOfDay(for: now)
        let halfHourAgo = now.addingTimeInterval(-1800)
        try insertOpen(bundleId: "com.apple.dt.Xcode", category: workId, start: halfHourAgo)

        let apps = try db.dbPool.read { db in
            try DashboardQueries.topApps(db, day: day, limit: 10, now: now)
        }
        XCTAssertEqual(apps.first?.bundleId, "com.apple.dt.Xcode")
        XCTAssertEqual(apps.first?.seconds ?? 0, 1800, accuracy: 1.0)
    }
}
