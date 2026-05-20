import XCTest
import GRDB
@testable import Timedrift

final class DashboardQueriesCategoryDrilldownTests: XCTestCase {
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
    private func insertApp(_ bundle: String, _ name: String, cat: Int64, start: Date, end: Date) throws -> Int64 {
        try db.dbPool.write { db in
            var a = Activity(id: nil, uuid: UUID().uuidString,
                             bundleId: bundle, appName: name, windowTitle: nil,
                             startTime: start, endTime: end,
                             isIdle: false, categoryId: cat, createdAt: start)
            try a.insert(db)
            return a.id!
        }
    }

    private func insertVisit(activityId: Int64, domain: String, start: Date, end: Date) throws {
        try db.dbPool.write { db in
            var v = WebsiteVisit(id: nil, uuid: UUID().uuidString,
                                 activityId: activityId,
                                 url: "https://\(domain)/", domain: domain, title: nil,
                                 startTime: start, endTime: end)
            try v.insert(db)
        }
    }

    func test_appsForCategory_returnsOnlyApps_inThatCategory() throws {
        let day = Calendar.current.startOfDay(for: Date())
        try insertApp("A", "Alpha", cat: workId,
                      start: day.addingTimeInterval(3600),
                      end: day.addingTimeInterval(3600 + 1800))
        try insertApp("B", "Bravo", cat: playId,
                      start: day.addingTimeInterval(7200),
                      end: day.addingTimeInterval(7200 + 600))

        let result = try db.dbPool.read { db in
            try DashboardQueries.appsForCategory(db, day: day, categoryId: workId)
        }
        XCTAssertEqual(result.count, 1)
        XCTAssertEqual(result[0].bundleId, "A")
        XCTAssertEqual(result[0].seconds, 1800)
    }

    func test_appsForCategory_orderedBySecondsDesc() throws {
        let day = Calendar.current.startOfDay(for: Date())
        try insertApp("A", "Alpha", cat: workId,
                      start: day.addingTimeInterval(3600),
                      end: day.addingTimeInterval(3600 + 600))
        try insertApp("B", "Bravo", cat: workId,
                      start: day.addingTimeInterval(7200),
                      end: day.addingTimeInterval(7200 + 1800))

        let result = try db.dbPool.read { db in
            try DashboardQueries.appsForCategory(db, day: day, categoryId: workId)
        }
        XCTAssertEqual(result.map { $0.bundleId }, ["B", "A"])
    }

    func test_domainsForCategory_inheritsFromParentActivity() throws {
        let day = Calendar.current.startOfDay(for: Date())
        let workActId = try insertApp("Chrome", "Chrome", cat: workId,
                                       start: day.addingTimeInterval(3600),
                                       end: day.addingTimeInterval(3600 + 600))
        let playActId = try insertApp("Chrome", "Chrome", cat: playId,
                                       start: day.addingTimeInterval(7200),
                                       end: day.addingTimeInterval(7200 + 1200))
        try insertVisit(activityId: workActId, domain: "github.com",
                        start: day.addingTimeInterval(3600),
                        end: day.addingTimeInterval(3600 + 600))
        try insertVisit(activityId: playActId, domain: "youtube.com",
                        start: day.addingTimeInterval(7200),
                        end: day.addingTimeInterval(7200 + 1200))

        let workDomains = try db.dbPool.read { db in
            try DashboardQueries.domainsForCategory(db, day: day, categoryId: workId)
        }
        XCTAssertEqual(workDomains.count, 1)
        XCTAssertEqual(workDomains[0].domain, "github.com")
    }
}
