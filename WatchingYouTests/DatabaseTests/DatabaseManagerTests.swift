import XCTest
@testable import WatchingYou

final class DatabaseManagerTests: XCTestCase {
    func test_onDiskLocation_runsSeedsAutomatically() throws {
        let manager = try DatabaseManager(location: .temporaryOnDisk,
                                          selfBundleId: "ai.supahuman.Tests")

        let categories = try manager.dbPool.read { try Category.fetchAll($0) }
        let excludedApps = try manager.dbPool.read { try ExcludedApp.fetchAll($0) }

        XCTAssertEqual(categories.count, 3)
        XCTAssertTrue(excludedApps.contains {
            $0.bundleId == "ai.supahuman.Tests" && $0.reason == .self
        })
    }

    func test_inMemoryLocation_doesNotRunSeedsAutomatically() throws {
        let manager = try DatabaseManager(location: .inMemory,
                                          selfBundleId: "ai.supahuman.Tests")

        let categories = try manager.dbPool.read { try Category.fetchAll($0) }

        XCTAssertTrue(categories.isEmpty)
    }
}
