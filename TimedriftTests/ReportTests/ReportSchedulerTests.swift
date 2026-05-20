import XCTest
import GRDB
@testable import Timedrift

final class ReportSchedulerTests: XCTestCase {
    var db: DatabaseManager!
    var store: ReportStore!
    var generator: ReportGenerator!

    override func setUpWithError() throws {
        db = try DatabaseManager(location: .inMemory)
        try Seeds.run(in: db.dbPool, selfBundleId: "ai.supahuman.Tests")
        store = ReportStore(dbPool: db.dbPool)
        generator = ReportGenerator()
    }

    private func insertWorkAcrossDays(weekStart: Date, days: Int, workId: Int64) async throws {
        for i in 0..<days {
            let s = weekStart.addingTimeInterval(Double(i) * 86_400 + 3600)
            try await db.dbPool.write { db in
                var a = Activity(id: nil, uuid: UUID().uuidString,
                                 bundleId: "X", appName: "X", windowTitle: nil,
                                 startTime: s, endTime: s.addingTimeInterval(600),
                                 isIdle: false, categoryId: workId, createdAt: s)
                try a.insert(db)
            }
        }
    }

    func test_backfill_insertsRowForReadyWeekWithEnoughData() async throws {
        let workId: Int64 = try await db.dbPool.read { db in
            try Category.filter(Category.Columns.key == "work").fetchOne(db)!.id!
        }
        let cal = Calendar.current
        let lastWeek = cal.date(byAdding: .day, value: -7, to: Date().weekRange.start)!
        try await insertWorkAcrossDays(weekStart: lastWeek, days: 4, workId: workId)

        let sched = ReportScheduler(store: store, generator: generator,
                                    dbPool: db.dbPool, clock: { Date() })
        try await sched.backfillOnLaunch()

        XCTAssertNotNil(store.load(weekStart: lastWeek))
    }

    func test_backfill_isIdempotent() async throws {
        let workId: Int64 = try await db.dbPool.read { db in
            try Category.filter(Category.Columns.key == "work").fetchOne(db)!.id!
        }
        let cal = Calendar.current
        let lastWeek = cal.date(byAdding: .day, value: -7, to: Date().weekRange.start)!
        try await insertWorkAcrossDays(weekStart: lastWeek, days: 4, workId: workId)

        let sched = ReportScheduler(store: store, generator: generator,
                                    dbPool: db.dbPool, clock: { Date() })
        try await sched.backfillOnLaunch()
        try await sched.backfillOnLaunch()

        let count: Int = try await db.dbPool.read { db in try ReportRecord.fetchCount(db) }
        XCTAssertEqual(count, 1)
    }
}
