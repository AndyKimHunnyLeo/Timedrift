import XCTest
import GRDB
@testable import WatchingYou

final class SeedsTests: XCTestCase {
    var db: DatabaseManager!

    override func setUpWithError() throws {
        db = try DatabaseManager(location: .inMemory)
    }

    func test_runSeeds_insertsThreeCategories() throws {
        try Seeds.run(in: db.dbPool, selfBundleId: "ai.supahuman.Tests")

        let rows = try db.dbPool.read { try Category.fetchAll($0) }

        XCTAssertEqual(rows.count, 3)
        XCTAssertEqual(Set(rows.map(\.key)), ["work", "play", "neutral"])
    }

    func test_runSeeds_isIdempotent() throws {
        try Seeds.run(in: db.dbPool, selfBundleId: "ai.supahuman.Tests")
        try Seeds.run(in: db.dbPool, selfBundleId: "ai.supahuman.Tests")

        let categories = try db.dbPool.read { try Category.fetchAll($0) }
        let rules = try db.dbPool.read { try Rule.fetchAll($0) }
        let excludedApps = try db.dbPool.read { try ExcludedApp.fetchAll($0) }

        XCTAssertEqual(categories.count, 3)
        XCTAssertEqual(rules.count, 20)  // 10 app + 10 domain
        XCTAssertEqual(excludedApps.count, 6)
    }

    func test_runSeeds_includesSelfBundleIdInExcluded() throws {
        try Seeds.run(in: db.dbPool, selfBundleId: "ai.supahuman.WatchingYou")

        let excludedApps = try db.dbPool.read { try ExcludedApp.fetchAll($0) }

        XCTAssertTrue(excludedApps.contains {
            $0.bundleId == "ai.supahuman.WatchingYou" && $0.reason == .self
        })
    }
}
