import XCTest
import GRDB
@testable import Timedrift

final class ReportGeneratorTests: XCTestCase {
    var db: DatabaseManager!

    override func setUpWithError() throws {
        db = try DatabaseManager(location: .inMemory)
        try Seeds.run(in: db.dbPool, selfBundleId: "ai.supahuman.Tests")
    }

    func test_returnsNil_whenWeekNotReady() throws {
        let nextWeek = Date().weekRange.start.addingTimeInterval(7 * 86_400)
        let gen = ReportGenerator()
        let result = try db.dbPool.read { db in
            try gen.generate(weekStart: nextWeek, in: db, now: Date())
        }
        XCTAssertNil(result)
    }

    func test_returnsNil_whenDataDaysBelow3() throws {
        let cal = Calendar.current
        let lastWeek = cal.date(byAdding: .day, value: -7, to: Date().weekRange.start)!
        let gen = ReportGenerator()
        let result = try db.dbPool.read { db in
            try gen.generate(weekStart: lastWeek, in: db, now: Date())
        }
        XCTAssertNil(result)
    }

    func test_returnsPayload_whenReadyAndEnoughData() throws {
        let cal = Calendar.current
        let lastWeek = cal.date(byAdding: .day, value: -7, to: Date().weekRange.start)!
        let workId = try db.dbPool.read { db in
            try Category.filter(Category.Columns.key == "work").fetchOne(db)!.id!
        }
        for i in 0..<3 {
            let s = lastWeek.addingTimeInterval(Double(i) * 86_400 + 3600)
            try db.dbPool.write { db in
                var a = Activity(id: nil, uuid: UUID().uuidString,
                                 bundleId: "X", appName: "X", windowTitle: nil,
                                 startTime: s, endTime: s.addingTimeInterval(600),
                                 isIdle: false, categoryId: workId, createdAt: s)
                try a.insert(db)
            }
        }
        let gen = ReportGenerator()
        let result = try db.dbPool.read { db in
            try gen.generate(weekStart: lastWeek, in: db, now: Date())
        }
        XCTAssertNotNil(result)
        XCTAssertEqual(result?.dataDays, 3)
    }
}
