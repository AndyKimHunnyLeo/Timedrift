import XCTest
import GRDB
@testable import Timedrift

final class DashboardQueriesAllAppsTests: XCTestCase {
    var db: DatabaseManager!
    var workId: Int64!
    var playId: Int64!
    var neutralId: Int64!

    override func setUpWithError() throws {
        db = try DatabaseManager(location: .inMemory)
        try Seeds.run(in: db.dbPool, selfBundleId: "ai.supahuman.Tests")
        try db.dbPool.read { db in
            workId = try Category.filter(Category.Columns.key == "work").fetchOne(db)!.id!
            playId = try Category.filter(Category.Columns.key == "play").fetchOne(db)!.id!
            neutralId = try Category.filter(Category.Columns.key == "neutral").fetchOne(db)!.id!
        }
    }

    @discardableResult
    private func insertActivity(bundleId: String,
                                appName: String? = nil,
                                categoryId: Int64?,
                                start: Date,
                                end: Date?) throws -> Int64 {
        try db.dbPool.write { db in
            var row = Activity(id: nil, uuid: UUID().uuidString,
                               bundleId: bundleId,
                               appName: appName ?? bundleId,
                               windowTitle: nil,
                               startTime: start, endTime: end,
                               isIdle: false,
                               categoryId: categoryId,
                               createdAt: start)
            try row.insert(db)
            return row.id!
        }
    }

    func test_allApps_empty_returnsEmpty() throws {
        let result = try db.dbPool.read { try DashboardQueries.allApps($0) }
        XCTAssertTrue(result.isEmpty)
    }

    func test_allApps_singleApp_returnsTotal() throws {
        let now = Date()
        try insertActivity(bundleId: "com.foo.Bar",
                          appName: "Bar",
                          categoryId: workId,
                          start: now.addingTimeInterval(-3600),
                          end: now.addingTimeInterval(-1800))
        let result = try db.dbPool.read { try DashboardQueries.allApps($0, now: now) }
        XCTAssertEqual(result.count, 1)
        XCTAssertEqual(result[0].bundleId, "com.foo.Bar")
        XCTAssertEqual(result[0].appName, "Bar")
        XCTAssertEqual(result[0].seconds, 1800, accuracy: 1.0)
        XCTAssertEqual(result[0].categoryId, workId)
    }

    func test_allApps_sumsAcrossActivities() throws {
        let now = Date()
        try insertActivity(bundleId: "com.foo.Bar", categoryId: workId,
                          start: now.addingTimeInterval(-3600),
                          end: now.addingTimeInterval(-3000))
        try insertActivity(bundleId: "com.foo.Bar", categoryId: workId,
                          start: now.addingTimeInterval(-2000),
                          end: now.addingTimeInterval(-1400))
        let result = try db.dbPool.read { try DashboardQueries.allApps($0, now: now) }
        XCTAssertEqual(result.count, 1)
        XCTAssertEqual(result[0].seconds, 1200, accuracy: 1.0)
    }

    func test_allApps_categoryFromMostRecentActivity() throws {
        let now = Date()
        try insertActivity(bundleId: "com.foo.Bar", categoryId: neutralId,
                          start: now.addingTimeInterval(-7200),
                          end: now.addingTimeInterval(-6600))
        try insertActivity(bundleId: "com.foo.Bar", categoryId: workId,
                          start: now.addingTimeInterval(-3600),
                          end: now.addingTimeInterval(-3000))
        let result = try db.dbPool.read { try DashboardQueries.allApps($0, now: now) }
        XCTAssertEqual(result[0].categoryId, workId)
    }

    func test_allApps_sortedByDurationDescending() throws {
        let now = Date()
        try insertActivity(bundleId: "a", categoryId: workId,
                          start: now.addingTimeInterval(-200), end: now.addingTimeInterval(-100))
        try insertActivity(bundleId: "b", categoryId: workId,
                          start: now.addingTimeInterval(-1000), end: now.addingTimeInterval(-500))
        try insertActivity(bundleId: "c", categoryId: workId,
                          start: now.addingTimeInterval(-400), end: now.addingTimeInterval(-100))
        let result = try db.dbPool.read { try DashboardQueries.allApps($0, now: now) }
        XCTAssertEqual(result.map(\.bundleId), ["b", "c", "a"])
    }

    func test_allApps_openSessionClipsToNow() throws {
        let now = Date()
        try insertActivity(bundleId: "com.foo.Bar", categoryId: workId,
                          start: now.addingTimeInterval(-600),
                          end: nil)
        let result = try db.dbPool.read { try DashboardQueries.allApps($0, now: now) }
        XCTAssertEqual(result[0].seconds, 600, accuracy: 1.0)
    }
}
