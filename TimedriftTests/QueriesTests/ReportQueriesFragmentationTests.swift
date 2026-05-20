import XCTest
import GRDB
@testable import Timedrift

final class ReportQueriesFragmentationTests: XCTestCase {
    var db: DatabaseManager!
    var workId: Int64!

    override func setUpWithError() throws {
        db = try DatabaseManager(location: .inMemory)
        try Seeds.run(in: db.dbPool, selfBundleId: "ai.supahuman.Tests")
        try db.dbPool.read { db in
            workId = try Category.filter(Category.Columns.key == "work").fetchOne(db)!.id!
        }
    }

    private func insert(_ start: Date, durationSec: Int) throws {
        try db.dbPool.write { db in
            var a = Activity(id: nil, uuid: UUID().uuidString,
                             bundleId: "X", appName: "X", windowTitle: nil,
                             startTime: start,
                             endTime: start.addingTimeInterval(TimeInterval(durationSec)),
                             isIdle: false, categoryId: workId,
                             createdAt: start)
            try a.insert(db)
        }
    }

    func test_fragmentation_zeroWhenNoData() throws {
        let weekStart = Date(timeIntervalSince1970: 1_715_000_000).weekRange.start
        let ratio = try db.dbPool.read { db in
            try ReportQueries.fragmentationRatio(db, weekStart: weekStart, subSeconds: 300)
        }
        XCTAssertEqual(ratio, 0)
    }

    func test_fragmentation_halfWhenHalfTimeFragmented() throws {
        let weekStart = Date(timeIntervalSince1970: 1_715_000_000).weekRange.start
        try insert(weekStart.addingTimeInterval(3600), durationSec: 120)
        try insert(weekStart.addingTimeInterval(7200), durationSec: 120)
        try insert(weekStart.addingTimeInterval(10800), durationSec: 240)
        try insert(weekStart.addingTimeInterval(20000), durationSec: 480)

        let ratio = try db.dbPool.read { db in
            try ReportQueries.fragmentationRatio(db, weekStart: weekStart, subSeconds: 300)
        }
        XCTAssertEqual(ratio, 0.5, accuracy: 0.001)
    }

    func test_dataDays_countsDistinctLocalDays() throws {
        let weekStart = Date(timeIntervalSince1970: 1_715_000_000).weekRange.start
        let day0 = weekStart.addingTimeInterval(3600)
        let day2 = weekStart.addingTimeInterval(2 * 86_400 + 3600)
        let day5 = weekStart.addingTimeInterval(5 * 86_400 + 3600)
        try insert(day0, durationSec: 600)
        try insert(day2, durationSec: 600)
        try insert(day5, durationSec: 600)

        let days = try db.dbPool.read { db in
            try ReportQueries.dataDays(db, weekStart: weekStart)
        }
        XCTAssertEqual(days, 3)
    }
}
