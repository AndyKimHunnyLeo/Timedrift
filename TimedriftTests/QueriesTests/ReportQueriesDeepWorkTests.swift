import XCTest
import GRDB
@testable import Timedrift

final class ReportQueriesDeepWorkTests: XCTestCase {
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

    private func insert(_ bundle: String, _ start: Date, _ end: Date, cat: Int64, idle: Bool = false) throws {
        try db.dbPool.write { db in
            var a = Activity(id: nil, uuid: UUID().uuidString,
                             bundleId: bundle, appName: bundle, windowTitle: nil,
                             startTime: start, endTime: end,
                             isIdle: idle, categoryId: cat,
                             createdAt: start)
            try a.insert(db)
        }
    }

    func test_deepWork_singleSessionOverThreshold() throws {
        let weekStart = Date(timeIntervalSince1970: 1_715_000_000).weekRange.start
        let s = weekStart.addingTimeInterval(3600)
        try insert("Xcode", s, s.addingTimeInterval(2400), cat: workId) // 40 min

        let result = try db.dbPool.read { db in
            try ReportQueries.deepWorkSessions(db, weekStart: weekStart,
                                               workCategoryId: workId,
                                               minSeconds: 1800)
        }
        XCTAssertEqual(result.count, 1)
        XCTAssertEqual(result[0].bundleId, "Xcode")
    }

    func test_deepWork_belowThresholdExcluded() throws {
        let weekStart = Date(timeIntervalSince1970: 1_715_000_000).weekRange.start
        let s = weekStart.addingTimeInterval(3600)
        try insert("Xcode", s, s.addingTimeInterval(1500), cat: workId) // 25 min

        let result = try db.dbPool.read { db in
            try ReportQueries.deepWorkSessions(db, weekStart: weekStart,
                                               workCategoryId: workId,
                                               minSeconds: 1800)
        }
        XCTAssertTrue(result.isEmpty)
    }

    func test_deepWork_bundleChangeBreaksSession() throws {
        let weekStart = Date(timeIntervalSince1970: 1_715_000_000).weekRange.start
        let s = weekStart.addingTimeInterval(3600)
        try insert("Xcode", s, s.addingTimeInterval(900), cat: workId)
        try insert("VSCode", s.addingTimeInterval(900), s.addingTimeInterval(1800), cat: workId)

        let result = try db.dbPool.read { db in
            try ReportQueries.deepWorkSessions(db, weekStart: weekStart,
                                               workCategoryId: workId,
                                               minSeconds: 1800)
        }
        XCTAssertTrue(result.isEmpty)
    }

    func test_deepWork_playInterruptionBreaksSession() throws {
        let weekStart = Date(timeIntervalSince1970: 1_715_000_000).weekRange.start
        let s = weekStart.addingTimeInterval(3600)
        try insert("Xcode", s, s.addingTimeInterval(1000), cat: workId)
        try insert("Spotify", s.addingTimeInterval(1000), s.addingTimeInterval(1100), cat: playId)
        try insert("Xcode", s.addingTimeInterval(1100), s.addingTimeInterval(2900), cat: workId)

        let result = try db.dbPool.read { db in
            try ReportQueries.deepWorkSessions(db, weekStart: weekStart,
                                               workCategoryId: workId,
                                               minSeconds: 1800)
        }
        XCTAssertTrue(result.isEmpty)
    }
}
