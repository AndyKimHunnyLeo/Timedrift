import XCTest
import GRDB
@testable import Timedrift

final class DashboardQueriesUnclassifiedDomainsTests: XCTestCase {
    var db: DatabaseManager!
    var workId: Int64!
    var neutralId: Int64!

    override func setUpWithError() throws {
        db = try DatabaseManager(location: .inMemory)
        try Seeds.run(in: db.dbPool, selfBundleId: "ai.supahuman.Tests")
        try db.dbPool.read { db in
            workId    = try Category.filter(Category.Columns.key == "work").fetchOne(db)!.id!
            neutralId = try Category.filter(Category.Columns.key == "neutral").fetchOne(db)!.id!
        }
    }

    @discardableResult
    private func insertActivity(start: Date, end: Date?) throws -> Int64 {
        try db.dbPool.write { db in
            var row = Activity(id: nil,
                               uuid: UUID().uuidString,
                               bundleId: "com.google.Chrome",
                               appName: "Chrome",
                               windowTitle: nil,
                               startTime: start,
                               endTime: end,
                               isIdle: false,
                               categoryId: neutralId,
                               createdAt: start)
            try row.insert(db)
            return row.id!
        }
    }

    private func insertVisit(activityId: Int64,
                             domain: String,
                             start: Date,
                             end: Date?) throws {
        try db.dbPool.write { db in
            var row = WebsiteVisit(id: nil,
                                   uuid: UUID().uuidString,
                                   activityId: activityId,
                                   url: "https://\(domain)/",
                                   domain: domain,
                                   title: nil,
                                   startTime: start,
                                   endTime: end)
            try row.insert(db)
        }
    }

    func test_excludesDomainsThatHaveAnEnabledRule() throws {
        let day = Calendar.current.startOfDay(for: Date())
        // github.com is in the seed rules
        let actId = try insertActivity(start: day.addingTimeInterval(3600),
                                       end: day.addingTimeInterval(7200))
        try insertVisit(activityId: actId, domain: "github.com",
                        start: day.addingTimeInterval(3600),
                        end: day.addingTimeInterval(7200))

        let result = try db.dbPool.read {
            try DashboardQueries.unclassifiedDomains($0, day: day)
        }
        XCTAssertTrue(result.isEmpty)
    }

    func test_returnsDomainWithoutRule() throws {
        let day = Calendar.current.startOfDay(for: Date())
        let actId = try insertActivity(start: day.addingTimeInterval(3600),
                                       end: day.addingTimeInterval(3600 + 600))
        try insertVisit(activityId: actId, domain: "example.com",
                        start: day.addingTimeInterval(3600),
                        end: day.addingTimeInterval(3600 + 600))

        let result = try db.dbPool.read {
            try DashboardQueries.unclassifiedDomains($0, day: day)
        }
        XCTAssertEqual(result.count, 1)
        XCTAssertEqual(result[0].domain, "example.com")
        XCTAssertEqual(result[0].seconds, 600, accuracy: 0.5)
        XCTAssertNil(result[0].categoryId)
    }

    func test_sortsByDescendingSeconds() throws {
        let day = Calendar.current.startOfDay(for: Date())
        let actId = try insertActivity(start: day, end: day.addingTimeInterval(7200))
        try insertVisit(activityId: actId, domain: "a.com",
                        start: day.addingTimeInterval(0),
                        end: day.addingTimeInterval(300))            // 5m
        try insertVisit(activityId: actId, domain: "b.com",
                        start: day.addingTimeInterval(300),
                        end: day.addingTimeInterval(300 + 1800))     // 30m
        try insertVisit(activityId: actId, domain: "c.com",
                        start: day.addingTimeInterval(2100),
                        end: day.addingTimeInterval(2100 + 900))     // 15m

        let result = try db.dbPool.read {
            try DashboardQueries.unclassifiedDomains($0, day: day)
        }
        XCTAssertEqual(result.map(\.domain), ["b.com", "c.com", "a.com"])
    }

    func test_clipsAtDayBoundary() throws {
        let day = Calendar.current.startOfDay(for: Date())
        let actId = try insertActivity(start: day.addingTimeInterval(-600),
                                       end: day.addingTimeInterval(600))
        try insertVisit(activityId: actId, domain: "example.com",
                        start: day.addingTimeInterval(-600),
                        end: day.addingTimeInterval(600))

        let result = try db.dbPool.read {
            try DashboardQueries.unclassifiedDomains($0, day: day)
        }
        XCTAssertEqual(result.count, 1)
        XCTAssertEqual(result[0].seconds, 600, accuracy: 0.5)
    }

    func test_aggregatesSameDomainAcrossActivities() throws {
        let day = Calendar.current.startOfDay(for: Date())
        let act1 = try insertActivity(start: day.addingTimeInterval(0),
                                      end: day.addingTimeInterval(600))
        try insertVisit(activityId: act1, domain: "example.com",
                        start: day.addingTimeInterval(0),
                        end: day.addingTimeInterval(600))
        let act2 = try insertActivity(start: day.addingTimeInterval(3600),
                                      end: day.addingTimeInterval(3600 + 600))
        try insertVisit(activityId: act2, domain: "example.com",
                        start: day.addingTimeInterval(3600),
                        end: day.addingTimeInterval(3600 + 600))

        let result = try db.dbPool.read {
            try DashboardQueries.unclassifiedDomains($0, day: day)
        }
        XCTAssertEqual(result.count, 1)
        XCTAssertEqual(result[0].seconds, 1200, accuracy: 0.5)
    }
}
