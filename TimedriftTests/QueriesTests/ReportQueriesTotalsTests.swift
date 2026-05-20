import XCTest
import GRDB
@testable import Timedrift

final class ReportQueriesTotalsTests: XCTestCase {
    var db: DatabaseManager!
    var workId: Int64!
    var playId: Int64!

    override func setUpWithError() throws {
        db = try DatabaseManager(location: .inMemory)
        try Seeds.run(in: db.dbPool, selfBundleId: "ai.supahuman.Tests")
        try db.dbPool.read { db in
            workId = try Category.filter(Category.Columns.key == "work").fetchOne(db)!.id!
            playId = try Category.filter(Category.Columns.key == "play").fetchOne(db)!.id!
        }
    }

    private func insert(bundle: String, category: Int64, start: Date, end: Date, idle: Bool = false) throws {
        try db.dbPool.write { db in
            var row = Activity(id: nil, uuid: UUID().uuidString,
                               bundleId: bundle, appName: bundle,
                               windowTitle: nil,
                               startTime: start, endTime: end,
                               isIdle: idle, categoryId: category,
                               createdAt: start)
            try row.insert(db)
        }
    }

    func test_totals_sumsByCategoryAcrossRange() throws {
        let weekStart = Date(timeIntervalSince1970: 1_715_000_000).weekRange.start
        try insert(bundle: "X", category: workId,
                   start: weekStart.addingTimeInterval(3600),
                   end: weekStart.addingTimeInterval(3600 + 1800))  // 30 min work
        try insert(bundle: "Y", category: playId,
                   start: weekStart.addingTimeInterval(86_400),
                   end: weekStart.addingTimeInterval(86_400 + 600)) // 10 min play

        let totals = try db.dbPool.read { db in
            try ReportQueries.totals(db,
                                     from: weekStart,
                                     to: weekStart.addingTimeInterval(7*86_400),
                                     workId: workId,
                                     playId: playId,
                                     neutralId: 999)
        }
        XCTAssertEqual(totals.workSeconds, 1800)
        XCTAssertEqual(totals.playSeconds, 600)
        XCTAssertEqual(totals.neutralSeconds, 0)
    }

    func test_totals_excludesIdle() throws {
        let weekStart = Date(timeIntervalSince1970: 1_715_000_000).weekRange.start
        try insert(bundle: "X", category: workId,
                   start: weekStart, end: weekStart.addingTimeInterval(3600), idle: true)

        let totals = try db.dbPool.read { db in
            try ReportQueries.totals(db,
                                     from: weekStart,
                                     to: weekStart.addingTimeInterval(7*86_400),
                                     workId: workId, playId: playId, neutralId: 999)
        }
        XCTAssertEqual(totals.workSeconds, 0)
    }

    func test_totals_clipsToRange() throws {
        let weekStart = Date(timeIntervalSince1970: 1_715_000_000).weekRange.start
        try insert(bundle: "X", category: workId,
                   start: weekStart.addingTimeInterval(-1800),
                   end: weekStart.addingTimeInterval(1800))

        let totals = try db.dbPool.read { db in
            try ReportQueries.totals(db,
                                     from: weekStart,
                                     to: weekStart.addingTimeInterval(7*86_400),
                                     workId: workId, playId: playId, neutralId: 999)
        }
        XCTAssertEqual(totals.workSeconds, 1800)
    }
}
