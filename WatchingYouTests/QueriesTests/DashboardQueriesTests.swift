import XCTest
import GRDB
@testable import WatchingYou

final class DashboardQueriesTests: XCTestCase {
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
                                category: Int64?,
                                start: Date,
                                end: Date) throws {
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

    func test_summary_sumsSecondsPerCategoryWithinRange() throws {
        let day = Calendar.current.startOfDay(for: Date())
        try insertActivity(bundleId: "com.apple.dt.Xcode",
                           category: workId,
                           start: day.addingTimeInterval(3600),
                           end:   day.addingTimeInterval(3600 + 1800))
        try insertActivity(bundleId: "com.spotify.client",
                           category: playId,
                           start: day.addingTimeInterval(7200),
                           end:   day.addingTimeInterval(7200 + 600))

        let summary = try db.dbPool.read { db in
            try DashboardQueries.summary(db, day: day)
        }
        XCTAssertEqual(summary.byCategory[workId] ?? 0, 1800, accuracy: 0.5)
        XCTAssertEqual(summary.byCategory[playId] ?? 0, 600, accuracy: 0.5)
        XCTAssertNil(summary.byCategory[neutralId])
    }

    func test_summary_excludesActivitiesOutsideDay() throws {
        let day = Calendar.current.startOfDay(for: Date())
        let yesterday = day.addingTimeInterval(-3600)
        try insertActivity(bundleId: "com.apple.dt.Xcode",
                           category: workId,
                           start: yesterday,
                           end:   yesterday.addingTimeInterval(1800))

        let summary = try db.dbPool.read { db in
            try DashboardQueries.summary(db, day: day)
        }
        XCTAssertNil(summary.byCategory[workId])
    }

    func test_summary_clipsActivityToDayBoundary() throws {
        let day = Calendar.current.startOfDay(for: Date())
        let start = day.addingTimeInterval(-600)
        let end = day.addingTimeInterval(600)
        try insertActivity(bundleId: "com.apple.dt.Xcode",
                           category: workId,
                           start: start,
                           end: end)

        let summary = try db.dbPool.read { db in
            try DashboardQueries.summary(db, day: day)
        }
        XCTAssertEqual(summary.byCategory[workId] ?? 0, 600, accuracy: 0.5)
    }

    func test_topApps_orderedByDurationDescending() throws {
        let day = Calendar.current.startOfDay(for: Date())
        try insertActivity(bundleId: "a",
                           category: workId,
                           start: day, end: day.addingTimeInterval(100))
        try insertActivity(bundleId: "b",
                           category: workId,
                           start: day.addingTimeInterval(200),
                           end: day.addingTimeInterval(500))
        try insertActivity(bundleId: "c",
                           category: workId,
                           start: day.addingTimeInterval(600),
                           end: day.addingTimeInterval(800))

        let apps = try db.dbPool.read { db in
            try DashboardQueries.topApps(db, day: day, limit: 10)
        }
        XCTAssertEqual(apps.map(\.bundleId), ["b", "c", "a"])
        XCTAssertEqual(apps[0].seconds, 300, accuracy: 0.5)
    }

    func test_unclassifiedApps_returnsActivitiesWithNullCategory() throws {
        let day = Calendar.current.startOfDay(for: Date())
        try insertActivity(bundleId: "com.unknown.App",
                           category: nil,
                           start: day, end: day.addingTimeInterval(60))

        let rows = try db.dbPool.read { db in
            try DashboardQueries.unclassifiedApps(db, day: day)
        }
        XCTAssertEqual(rows.first?.bundleId, "com.unknown.App")
    }
}
