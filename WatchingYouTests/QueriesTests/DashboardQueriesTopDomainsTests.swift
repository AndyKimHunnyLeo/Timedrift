import XCTest
import GRDB
@testable import WatchingYou

final class DashboardQueriesTopDomainsTests: XCTestCase {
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

    @discardableResult
    private func insertActivity(bundleId: String,
                                categoryId: Int64?,
                                start: Date,
                                end: Date?) throws -> Int64 {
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

    private func insertVisit(activityId: Int64,
                             domain: String,
                             url: String? = nil,
                             title: String? = nil,
                             start: Date,
                             end: Date?) throws {
        try db.dbPool.write { db in
            var row = WebsiteVisit(id: nil,
                                   uuid: UUID().uuidString,
                                   activityId: activityId,
                                   url: url ?? "https://\(domain)/",
                                   domain: domain,
                                   title: title,
                                   startTime: start,
                                   endTime: end)
            try row.insert(db)
        }
    }

    func test_topDomains_empty_returnsEmpty() throws {
        let day = Calendar.current.startOfDay(for: Date())
        let result = try db.dbPool.read {
            try DashboardQueries.topDomains($0, day: day, limit: 10)
        }
        XCTAssertTrue(result.isEmpty)
    }

    func test_topDomains_singleVisit_returnsItsDomain() throws {
        let day = Calendar.current.startOfDay(for: Date())
        let actId = try insertActivity(bundleId: "com.apple.Safari",
                                       categoryId: workId,
                                       start: day.addingTimeInterval(3600),
                                       end: day.addingTimeInterval(3600 + 600))
        try insertVisit(activityId: actId, domain: "github.com",
                        start: day.addingTimeInterval(3600),
                        end: day.addingTimeInterval(3600 + 600))

        let result = try db.dbPool.read {
            try DashboardQueries.topDomains($0, day: day, limit: 10)
        }
        XCTAssertEqual(result.count, 1)
        XCTAssertEqual(result[0].domain, "github.com")
        XCTAssertEqual(result[0].seconds, 600, accuracy: 0.5)
        XCTAssertEqual(result[0].categoryId, workId)
    }

    func test_topDomains_sumsAcrossVisitsToSameDomain() throws {
        let day = Calendar.current.startOfDay(for: Date())
        let actId = try insertActivity(bundleId: "com.apple.Safari",
                                       categoryId: workId,
                                       start: day,
                                       end: day.addingTimeInterval(7200))
        try insertVisit(activityId: actId, domain: "github.com",
                        start: day.addingTimeInterval(0),
                        end: day.addingTimeInterval(300))
        try insertVisit(activityId: actId, domain: "github.com",
                        start: day.addingTimeInterval(600),
                        end: day.addingTimeInterval(900))

        let result = try db.dbPool.read {
            try DashboardQueries.topDomains($0, day: day, limit: 10)
        }
        XCTAssertEqual(result.count, 1)
        XCTAssertEqual(result[0].seconds, 600, accuracy: 0.5)
    }

    func test_topDomains_sortsByDurationDescending_andLimits() throws {
        let day = Calendar.current.startOfDay(for: Date())
        let actId = try insertActivity(bundleId: "com.apple.Safari",
                                       categoryId: workId,
                                       start: day, end: day.addingTimeInterval(7200))
        try insertVisit(activityId: actId, domain: "a.com",
                        start: day, end: day.addingTimeInterval(100))
        try insertVisit(activityId: actId, domain: "b.com",
                        start: day.addingTimeInterval(100), end: day.addingTimeInterval(500))
        try insertVisit(activityId: actId, domain: "c.com",
                        start: day.addingTimeInterval(500), end: day.addingTimeInterval(700))

        let result = try db.dbPool.read {
            try DashboardQueries.topDomains($0, day: day, limit: 2)
        }
        XCTAssertEqual(result.map(\.domain), ["b.com", "c.com"])
    }

    func test_topDomains_openVisitClipsToNow() throws {
        let now = Date()
        let day = Calendar.current.startOfDay(for: now)
        let actId = try insertActivity(bundleId: "com.apple.Safari",
                                       categoryId: workId,
                                       start: now.addingTimeInterval(-1800),
                                       end: nil)
        try insertVisit(activityId: actId, domain: "github.com",
                        start: now.addingTimeInterval(-1800),
                        end: nil)

        let result = try db.dbPool.read {
            try DashboardQueries.topDomains($0, day: day, limit: 10, now: now)
        }
        XCTAssertEqual(result.first?.seconds ?? 0, 1800, accuracy: 1.0)
    }

    func test_topDomains_inheritsCategoryFromParentActivity() throws {
        let day = Calendar.current.startOfDay(for: Date())
        let safariId = try insertActivity(bundleId: "com.apple.Safari",
                                          categoryId: workId,
                                          start: day, end: day.addingTimeInterval(600))
        try insertVisit(activityId: safariId, domain: "github.com",
                        start: day, end: day.addingTimeInterval(600))

        let chromeId = try insertActivity(bundleId: "com.google.Chrome",
                                          categoryId: playId,
                                          start: day.addingTimeInterval(600),
                                          end: day.addingTimeInterval(900))
        try insertVisit(activityId: chromeId, domain: "youtube.com",
                        start: day.addingTimeInterval(600),
                        end: day.addingTimeInterval(900))

        let result = try db.dbPool.read {
            try DashboardQueries.topDomains($0, day: day, limit: 10)
        }
        let github = result.first(where: { $0.domain == "github.com" })
        let youtube = result.first(where: { $0.domain == "youtube.com" })
        XCTAssertEqual(github?.categoryId, workId)
        XCTAssertEqual(youtube?.categoryId, playId)
    }
}
