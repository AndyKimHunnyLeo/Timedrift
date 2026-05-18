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

    // MARK: - Domain matching

    func test_classify_returnsWork_forSeededGithubDomain() throws {
        let id = engine.classify(bundleId: "com.apple.Safari",
                                 windowTitle: nil,
                                 domain: "github.com")
        XCTAssertEqual(id, try categoryId(for: "work"))
    }

    func test_classify_returnsPlay_forSeededYoutubeDomain() throws {
        let id = engine.classify(bundleId: "com.google.Chrome",
                                 windowTitle: nil,
                                 domain: "youtube.com")
        XCTAssertEqual(id, try categoryId(for: "play"))
    }

    /// Domain rule (priority 8) overrides an app rule that would otherwise win.
    func test_classify_domainBeatsApp_whenBothMatch() throws {
        let workId = try categoryId(for: "work")
        // Seed a "Safari is play" app rule that would normally apply, then
        // verify that visiting github.com still classifies as work.
        try db.dbPool.write { db in
            var rule = Rule(id: nil,
                            uuid: UUID().uuidString,
                            priority: 10,
                            matchType: .app,
                            pattern: "com.apple.Safari",
                            categoryId: try categoryId(for: "play"),
                            enabled: true,
                            isSeeded: false,
                            createdAt: Date(),
                            updatedAt: Date())
            try rule.insert(db)
        }
        let id = engine.classify(bundleId: "com.apple.Safari",
                                 windowTitle: nil,
                                 domain: "github.com")
        XCTAssertEqual(id, workId)
    }

    /// No domain match: falls through to the app rule.
    func test_classify_domainMissingThenAppMatch() throws {
        let id = engine.classify(bundleId: "com.apple.dt.Xcode",
                                 windowTitle: nil,
                                 domain: "unknown-site.example")
        XCTAssertEqual(id, try categoryId(for: "work"))
    }

    func test_classify_nilDomain_behavesLikeBefore() throws {
        let id = engine.classify(bundleId: "com.spotify.client",
                                 windowTitle: nil,
                                 domain: nil)
        XCTAssertEqual(id, try categoryId(for: "play"))
    }
}
