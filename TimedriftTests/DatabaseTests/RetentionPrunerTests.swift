import XCTest
import GRDB
@testable import Timedrift

final class RetentionPrunerTests: XCTestCase {
    var db: DatabaseManager!
    var defaults: UserDefaults!
    var suiteName: String!

    override func setUpWithError() throws {
        db = try DatabaseManager(location: .inMemory)
        try Seeds.run(in: db.dbPool, selfBundleId: "ai.supahuman.Tests")
        suiteName = "RetentionPrunerTests-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
    }

    override func tearDownWithError() throws {
        defaults.removePersistentDomain(forName: suiteName)
    }

    private func insertActivity(daysAgo: Double, now: Date) throws -> Int64 {
        let start = now.addingTimeInterval(-daysAgo * 86_400)
        return try db.dbPool.write { db in
            var row = Activity(
                id: nil,
                uuid: UUID().uuidString,
                bundleId: "com.example",
                appName: "Example",
                windowTitle: "w",
                startTime: start,
                endTime: start.addingTimeInterval(60),
                isIdle: false,
                categoryId: nil,
                createdAt: start
            )
            try row.insert(db)
            return row.id!
        }
    }

    private func insertVisit(activityId: Int64, now: Date) throws {
        try db.dbPool.write { db in
            var visit = WebsiteVisit(
                id: nil,
                uuid: UUID().uuidString,
                activityId: activityId,
                url: "https://example.com",
                domain: "example.com",
                title: "t",
                startTime: now,
                endTime: now.addingTimeInterval(30)
            )
            try visit.insert(db)
        }
    }

    func test_prune_removesActivitiesOlderThanRetention() throws {
        let now = Date()
        _ = try insertActivity(daysAgo: 400, now: now)
        let recentId = try insertActivity(daysAgo: 10, now: now)

        let pruner = RetentionPruner(dbPool: db.dbPool, defaults: defaults, clock: { now })
        let deleted = try pruner.prune(retentionDays: 365, now: now)

        XCTAssertEqual(deleted, 1)
        let remaining = try db.dbPool.read { try Activity.fetchAll($0) }
        XCTAssertEqual(remaining.map(\.id), [recentId])
    }

    func test_prune_keepsRowExactlyAtBoundary() throws {
        let now = Date()
        // startTime is exactly retention days ago — should NOT be deleted (filter is strict <)
        _ = try insertActivity(daysAgo: 365, now: now)

        let pruner = RetentionPruner(dbPool: db.dbPool, defaults: defaults, clock: { now })
        let deleted = try pruner.prune(retentionDays: 365, now: now)

        XCTAssertEqual(deleted, 0)
        let remaining = try db.dbPool.read { try Activity.fetchCount($0) }
        XCTAssertEqual(remaining, 1)
    }

    func test_prune_cascadesToWebsiteVisits() throws {
        let now = Date()
        let oldId = try insertActivity(daysAgo: 400, now: now)
        try insertVisit(activityId: oldId, now: now.addingTimeInterval(-400 * 86_400))

        let pruner = RetentionPruner(dbPool: db.dbPool, defaults: defaults, clock: { now })
        _ = try pruner.prune(retentionDays: 365, now: now)

        let visits = try db.dbPool.read { try WebsiteVisit.fetchCount($0) }
        XCTAssertEqual(visits, 0)
    }

    func test_runIfDue_skipsWhenRecentlyRan() throws {
        let now = Date()
        defaults.set(now.addingTimeInterval(-3600), forKey: "retention.lastRunAt")
        _ = try insertActivity(daysAgo: 400, now: now)

        let pruner = RetentionPruner(dbPool: db.dbPool, defaults: defaults, clock: { now })
        let ran = try pruner.runIfDue()

        XCTAssertFalse(ran)
        let remaining = try db.dbPool.read { try Activity.fetchCount($0) }
        XCTAssertEqual(remaining, 1)
    }

    func test_runIfDue_runsWhenIntervalElapsed() throws {
        let now = Date()
        defaults.set(now.addingTimeInterval(-25 * 3600), forKey: "retention.lastRunAt")
        _ = try insertActivity(daysAgo: 400, now: now)

        let pruner = RetentionPruner(dbPool: db.dbPool, defaults: defaults, clock: { now })
        let ran = try pruner.runIfDue()

        XCTAssertTrue(ran)
        let remaining = try db.dbPool.read { try Activity.fetchCount($0) }
        XCTAssertEqual(remaining, 0)

        let stamp = defaults.object(forKey: "retention.lastRunAt") as? Date
        XCTAssertEqual(stamp?.timeIntervalSinceReferenceDate ?? -1,
                       now.timeIntervalSinceReferenceDate,
                       accuracy: 0.001)
    }

    func test_runIfDue_runsOnFirstEverInvocation() throws {
        let now = Date()
        _ = try insertActivity(daysAgo: 400, now: now)

        let pruner = RetentionPruner(dbPool: db.dbPool, defaults: defaults, clock: { now })
        let ran = try pruner.runIfDue()

        XCTAssertTrue(ran)
        let remaining = try db.dbPool.read { try Activity.fetchCount($0) }
        XCTAssertEqual(remaining, 0)
    }
}
