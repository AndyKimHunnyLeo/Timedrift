import XCTest
import GRDB
@testable import Timedrift

final class ReportQueriesRankTests: XCTestCase {
    var db: DatabaseManager!
    var workId: Int64!

    override func setUpWithError() throws {
        db = try DatabaseManager(location: .inMemory)
        try Seeds.run(in: db.dbPool, selfBundleId: "ai.supahuman.Tests")
        try db.dbPool.read { db in
            workId = try Category.filter(Category.Columns.key == "work").fetchOne(db)!.id!
        }
    }

    private func insertApp(_ bundle: String, _ name: String, seconds: Int, at start: Date) throws {
        try db.dbPool.write { db in
            var a = Activity(id: nil, uuid: UUID().uuidString,
                             bundleId: bundle, appName: name, windowTitle: nil,
                             startTime: start,
                             endTime: start.addingTimeInterval(TimeInterval(seconds)),
                             isIdle: false, categoryId: workId,
                             createdAt: start)
            try a.insert(db)
        }
    }

    func test_topApps_orderedBySecondsDesc() throws {
        let weekStart = Date(timeIntervalSince1970: 1_715_000_000).weekRange.start
        try insertApp("A", "Alpha", seconds: 600, at: weekStart.addingTimeInterval(3600))
        try insertApp("B", "Bravo", seconds: 1800, at: weekStart.addingTimeInterval(7200))

        let result = try db.dbPool.read { db in
            try ReportQueries.topApps(db, weekStart: weekStart, limit: 5)
        }
        XCTAssertEqual(result.first?.identifier, "B")
        XCTAssertEqual(result.first?.totalSeconds, 1800)
    }

    func test_topApps_rankChangeNewWhenAbsentInPreviousWeek() throws {
        let weekStart = Date(timeIntervalSince1970: 1_715_000_000).weekRange.start
        try insertApp("A", "Alpha", seconds: 600, at: weekStart.addingTimeInterval(3600))

        let result = try db.dbPool.read { db in
            try ReportQueries.topApps(db, weekStart: weekStart, limit: 5)
        }
        XCTAssertEqual(result.first?.rankChange, .new)
    }

    func test_topApps_rankChangeSameWhenIdenticalOrder() throws {
        let cal = Calendar.current
        let thisWeek = Date(timeIntervalSince1970: 1_715_000_000).weekRange.start
        let prevWeek = cal.date(byAdding: .day, value: -7, to: thisWeek)!
        try insertApp("A", "Alpha", seconds: 600, at: prevWeek.addingTimeInterval(3600))
        try insertApp("A", "Alpha", seconds: 600, at: thisWeek.addingTimeInterval(3600))

        let result = try db.dbPool.read { db in
            try ReportQueries.topApps(db, weekStart: thisWeek, limit: 5)
        }
        XCTAssertEqual(result.first?.rankChange, .same)
    }
}
