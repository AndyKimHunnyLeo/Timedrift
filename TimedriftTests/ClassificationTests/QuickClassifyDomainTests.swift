import XCTest
import GRDB
@testable import Timedrift

final class QuickClassifyDomainTests: XCTestCase {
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
    private func insertActivity(bundleId: String, categoryId: Int64?,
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

    func test_assignDomain_createsRule() throws {
        try QuickClassify.assignDomain(domain: "example.com", to: workId, in: db.dbPool)
        let rule = try db.dbPool.read { db in
            try Rule
                .filter(Rule.Columns.pattern == "example.com")
                .filter(Rule.Columns.matchType == RuleMatchType.domain.rawValue)
                .fetchOne(db)
        }
        XCTAssertNotNil(rule)
        XCTAssertEqual(rule?.categoryId, workId)
        XCTAssertFalse(rule?.isSeeded ?? true)
        XCTAssertEqual(rule?.priority, 5)
    }

    func test_assignDomain_updatesExistingUserRule() throws {
        try QuickClassify.assignDomain(domain: "example.com", to: workId, in: db.dbPool)
        try QuickClassify.assignDomain(domain: "example.com", to: playId, in: db.dbPool)

        let rules = try db.dbPool.read { db in
            try Rule
                .filter(Rule.Columns.pattern == "example.com")
                .filter(Rule.Columns.matchType == RuleMatchType.domain.rawValue)
                .fetchAll(db)
        }
        XCTAssertEqual(rules.count, 1)
        XCTAssertEqual(rules[0].categoryId, playId)
    }

    func test_assignDomain_normalizesPattern() throws {
        try QuickClassify.assignDomain(domain: "  EXAMPLE.COM  ", to: workId, in: db.dbPool)
        let rule = try db.dbPool.read { db in
            try Rule
                .filter(Rule.Columns.pattern == "example.com")
                .filter(Rule.Columns.matchType == RuleMatchType.domain.rawValue)
                .fetchOne(db)
        }
        XCTAssertNotNil(rule)
    }

    func test_assignDomain_updatesSingleDomainActivities() throws {
        let now = Date()
        let actId = try insertActivity(bundleId: "com.apple.Safari", categoryId: neutralId,
                                       start: now.addingTimeInterval(-600),
                                       end: now.addingTimeInterval(-100))
        try insertVisit(activityId: actId, domain: "example.com",
                       start: now.addingTimeInterval(-600),
                       end: now.addingTimeInterval(-100))

        try QuickClassify.assignDomain(domain: "example.com", to: workId, in: db.dbPool)

        let activity = try db.dbPool.read { db in
            try Activity.filter(Activity.Columns.id == actId).fetchOne(db)
        }
        XCTAssertEqual(activity?.categoryId, workId)
    }

    func test_assignDomain_doesNotUpdateMultiDomainActivities() throws {
        let now = Date()
        let actId = try insertActivity(bundleId: "com.apple.Safari", categoryId: neutralId,
                                       start: now.addingTimeInterval(-600),
                                       end: now.addingTimeInterval(-100))
        try insertVisit(activityId: actId, domain: "example.com",
                       start: now.addingTimeInterval(-600),
                       end: now.addingTimeInterval(-300))
        try insertVisit(activityId: actId, domain: "other.com",
                       start: now.addingTimeInterval(-300),
                       end: now.addingTimeInterval(-100))

        try QuickClassify.assignDomain(domain: "example.com", to: workId, in: db.dbPool)

        let activity = try db.dbPool.read { db in
            try Activity.filter(Activity.Columns.id == actId).fetchOne(db)
        }
        XCTAssertEqual(activity?.categoryId, neutralId, "multi-domain activity must stay untouched")
    }

    func test_assignDomain_emptyDomain_doesNothing() throws {
        try QuickClassify.assignDomain(domain: "   ", to: workId, in: db.dbPool)
        let count = try db.dbPool.read { db in
            try Rule.filter(Rule.Columns.isSeeded == false).fetchCount(db)
        }
        XCTAssertEqual(count, 0)
    }
}
