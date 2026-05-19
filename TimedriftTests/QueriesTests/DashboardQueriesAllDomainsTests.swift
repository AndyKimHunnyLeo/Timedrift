import XCTest
import GRDB
@testable import Timedrift

final class DashboardQueriesAllDomainsTests: XCTestCase {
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
                                categoryId: Int64?,
                                start: Date, end: Date?) throws -> Int64 {
        try db.dbPool.write { db in
            var row = Activity(id: nil, uuid: UUID().uuidString,
                               bundleId: bundleId, appName: bundleId,
                               windowTitle: nil,
                               startTime: start, endTime: end,
                               isIdle: false,
                               categoryId: categoryId,
                               createdAt: start)
            try row.insert(db)
            return row.id!
        }
    }

    private func insertVisit(activityId: Int64, domain: String,
                             start: Date, end: Date?) throws {
        try db.dbPool.write { db in
            var row = WebsiteVisit(id: nil, uuid: UUID().uuidString,
                                   activityId: activityId,
                                   url: "https://\(domain)/",
                                   domain: domain, title: nil,
                                   startTime: start, endTime: end)
            try row.insert(db)
        }
    }

    func test_allDomains_empty_returnsEmpty() throws {
        let result = try db.dbPool.read { try DashboardQueries.allDomains($0) }
        XCTAssertTrue(result.isEmpty)
    }

    func test_allDomains_inheritsCategoryFromParentActivity_whenNoRule() throws {
        let now = Date()
        let actId = try insertActivity(bundleId: "com.apple.Safari", categoryId: workId,
                                       start: now.addingTimeInterval(-1200),
                                       end: now.addingTimeInterval(-600))
        try insertVisit(activityId: actId, domain: "example.com",
                       start: now.addingTimeInterval(-1200),
                       end: now.addingTimeInterval(-600))
        let result = try db.dbPool.read { try DashboardQueries.allDomains($0, now: now) }
        XCTAssertEqual(result.count, 1)
        XCTAssertEqual(result[0].domain, "example.com")
        XCTAssertEqual(result[0].categoryId, workId)
    }

    func test_allDomains_prefersDomainRule_overParentActivity() throws {
        let now = Date()
        let actId = try insertActivity(bundleId: "com.apple.Safari", categoryId: neutralId,
                                       start: now.addingTimeInterval(-600),
                                       end: now.addingTimeInterval(-300))
        try insertVisit(activityId: actId, domain: "example.com",
                       start: now.addingTimeInterval(-600),
                       end: now.addingTimeInterval(-300))
        try QuickClassify.assignDomain(domain: "example.com", to: playId, in: db.dbPool)
        let result = try db.dbPool.read { try DashboardQueries.allDomains($0, now: now) }
        XCTAssertEqual(result.first?.categoryId, playId)
    }

    func test_allDomains_openVisitClipsToNow() throws {
        let now = Date()
        let actId = try insertActivity(bundleId: "com.apple.Safari", categoryId: workId,
                                       start: now.addingTimeInterval(-300), end: nil)
        try insertVisit(activityId: actId, domain: "example.com",
                       start: now.addingTimeInterval(-300), end: nil)
        let result = try db.dbPool.read { try DashboardQueries.allDomains($0, now: now) }
        XCTAssertEqual(result.first?.seconds ?? 0, 300, accuracy: 1.0)
    }
}
