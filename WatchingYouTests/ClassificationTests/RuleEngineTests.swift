import XCTest
import GRDB
@testable import WatchingYou

final class RuleEngineTests: XCTestCase {
    var db: DatabaseManager!
    var engine: RuleEngine!

    override func setUpWithError() throws {
        db = try DatabaseManager(location: .inMemory)
        try Seeds.run(in: db.dbPool, selfBundleId: "ai.supahuman.Tests")
        engine = RuleEngine(dbPool: db.dbPool)
    }

    private func categoryId(for key: String) throws -> Int64 {
        try db.dbPool.read {
            try Category.filter(Category.Columns.key == key).fetchOne($0)!.id!
        }
    }

    func test_classify_returnsWork_forSeededXcode() throws {
        let id = engine.classify(bundleId: "com.apple.dt.Xcode", windowTitle: nil)
        XCTAssertEqual(id, try categoryId(for: "work"))
    }

    func test_classify_returnsPlay_forSeededSpotify() throws {
        let id = engine.classify(bundleId: "com.spotify.client", windowTitle: nil)
        XCTAssertEqual(id, try categoryId(for: "play"))
    }

    func test_classify_returnsNeutral_forUnknownApp() throws {
        let id = engine.classify(bundleId: "com.example.unknown", windowTitle: nil)
        XCTAssertEqual(id, try categoryId(for: "neutral"))
    }

    func test_classify_disabledRule_isIgnored() throws {
        try db.dbPool.write { db in
            try db.execute(sql: "UPDATE rules SET enabled = 0 WHERE pattern = ?",
                           arguments: ["com.apple.dt.Xcode"])
        }
        let id = engine.classify(bundleId: "com.apple.dt.Xcode", windowTitle: nil)
        XCTAssertEqual(id, try categoryId(for: "neutral"))
    }

    func test_classify_lowerPriorityWins() throws {
        let neutralId = try categoryId(for: "neutral")
        try db.dbPool.write { db in
            var rule = Rule(id: nil,
                            uuid: UUID().uuidString,
                            priority: 1,
                            matchType: .app,
                            pattern: "com.apple.dt.Xcode",
                            categoryId: neutralId,
                            enabled: true,
                            isSeeded: false,
                            createdAt: Date(),
                            updatedAt: Date())
            try rule.insert(db)
        }
        let id = engine.classify(bundleId: "com.apple.dt.Xcode", windowTitle: nil)
        XCTAssertEqual(id, neutralId)
    }
}
