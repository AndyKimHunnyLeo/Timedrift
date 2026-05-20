import XCTest
import GRDB
@testable import Timedrift

final class ReportQueriesChangesTests: XCTestCase {
    var db: DatabaseManager!
    var workId: Int64!

    override func setUpWithError() throws {
        db = try DatabaseManager(location: .inMemory)
        try Seeds.run(in: db.dbPool, selfBundleId: "ai.supahuman.Tests")
        try db.dbPool.read { db in
            workId = try Category.filter(Category.Columns.key == "work").fetchOne(db)!.id!
        }
    }

    private func insertApp(_ bundle: String, _ name: String, at: Date, dur: Int = 600) throws {
        try db.dbPool.write { db in
            var a = Activity(id: nil, uuid: UUID().uuidString,
                             bundleId: bundle, appName: name, windowTitle: nil,
                             startTime: at,
                             endTime: at.addingTimeInterval(TimeInterval(dur)),
                             isIdle: false, categoryId: workId,
                             createdAt: at)
            try a.insert(db)
        }
    }

    func test_newcomers_includeAppsFirstSeenThisWeek() throws {
        let cal = Calendar.current
        let thisWeek = Date(timeIntervalSince1970: 1_715_000_000).weekRange.start
        let prevWeek = cal.date(byAdding: .day, value: -7, to: thisWeek)!
        try insertApp("Old", "Old", at: prevWeek.addingTimeInterval(3600))
        try insertApp("Old", "Old", at: thisWeek.addingTimeInterval(3600))
        try insertApp("New", "New", at: thisWeek.addingTimeInterval(7200))

        let (newcomers, _) = try db.dbPool.read { db in
            try ReportQueries.newcomersAndDeparted(db, weekStart: thisWeek)
        }
        XCTAssertTrue(newcomers.contains(.app(bundleId: "New", appName: "New")))
        XCTAssertFalse(newcomers.contains(.app(bundleId: "Old", appName: "Old")))
    }

    func test_departed_includeAppsPresentLastWeekButNotThis() throws {
        let cal = Calendar.current
        let thisWeek = Date(timeIntervalSince1970: 1_715_000_000).weekRange.start
        let prevWeek = cal.date(byAdding: .day, value: -7, to: thisWeek)!
        try insertApp("Gone", "Gone", at: prevWeek.addingTimeInterval(3600))

        let (_, departed) = try db.dbPool.read { db in
            try ReportQueries.newcomersAndDeparted(db, weekStart: thisWeek)
        }
        XCTAssertTrue(departed.contains(.app(bundleId: "Gone", appName: "Gone")))
    }
}
