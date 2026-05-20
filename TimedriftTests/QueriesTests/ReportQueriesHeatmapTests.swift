import XCTest
import GRDB
@testable import Timedrift

final class ReportQueriesHeatmapTests: XCTestCase {
    var db: DatabaseManager!
    var workId: Int64!

    override func setUpWithError() throws {
        db = try DatabaseManager(location: .inMemory)
        try Seeds.run(in: db.dbPool, selfBundleId: "ai.supahuman.Tests")
        try db.dbPool.read { db in
            workId = try Category.filter(Category.Columns.key == "work").fetchOne(db)!.id!
        }
    }

    private func insert(_ start: Date, _ end: Date, category: Int64) throws {
        try db.dbPool.write { db in
            var a = Activity(id: nil, uuid: UUID().uuidString,
                             bundleId: "X", appName: "X", windowTitle: nil,
                             startTime: start, endTime: end,
                             isIdle: false, categoryId: category,
                             createdAt: start)
            try a.insert(db)
        }
    }

    func test_heatmap_has168Cells() throws {
        let weekStart = Date(timeIntervalSince1970: 1_715_000_000).weekRange.start
        let heatmap = try db.dbPool.read { db in
            try ReportQueries.heatmap(db, weekStart: weekStart)
        }
        XCTAssertEqual(heatmap.count, 7)
        XCTAssertEqual(heatmap[0].count, 24)
    }

    func test_heatmap_singleHourActivityFillsOneCell() throws {
        let weekStart = Date(timeIntervalSince1970: 1_715_000_000).weekRange.start
        let day1 = Calendar.current.date(byAdding: .day, value: 1, to: weekStart)!
        let s = Calendar.current.date(bySettingHour: 10, minute: 0, second: 0, of: day1)!
        let e = Calendar.current.date(bySettingHour: 11, minute: 0, second: 0, of: day1)!
        try insert(s, e, category: workId)

        let heatmap = try db.dbPool.read { db in
            try ReportQueries.heatmap(db, weekStart: weekStart)
        }
        XCTAssertEqual(heatmap[1][10].totalSeconds, 3600)
        XCTAssertEqual(heatmap[1][10].dominantCategoryId, workId)
    }

    func test_heatmap_splitsActivityAcrossHours() throws {
        let weekStart = Date(timeIntervalSince1970: 1_715_000_000).weekRange.start
        let day1 = Calendar.current.date(byAdding: .day, value: 1, to: weekStart)!
        let s = Calendar.current.date(bySettingHour: 10, minute: 30, second: 0, of: day1)!
        let e = Calendar.current.date(bySettingHour: 11, minute: 30, second: 0, of: day1)!
        try insert(s, e, category: workId)

        let heatmap = try db.dbPool.read { db in
            try ReportQueries.heatmap(db, weekStart: weekStart)
        }
        XCTAssertEqual(heatmap[1][10].totalSeconds, 1800)
        XCTAssertEqual(heatmap[1][11].totalSeconds, 1800)
    }
}
