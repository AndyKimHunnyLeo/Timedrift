import XCTest
import GRDB
@testable import Timedrift

final class VisitRecorderTests: XCTestCase {
    var db: DatabaseManager!
    var recorder: VisitRecorder!
    var activityId: Int64!

    override func setUpWithError() throws {
        db = try DatabaseManager(location: .inMemory)
        recorder = VisitRecorder(dbPool: db.dbPool)
        try db.dbPool.write { dbConn in
            var act = Activity(id: nil,
                               uuid: UUID().uuidString,
                               bundleId: "com.apple.Safari",
                               appName: "Safari",
                               windowTitle: nil,
                               startTime: Date(),
                               endTime: nil,
                               isIdle: false,
                               categoryId: nil,
                               createdAt: Date())
            try act.insert(dbConn)
            activityId = act.id
        }
    }

    private func fetchVisits() throws -> [WebsiteVisit] {
        try db.dbPool.read { db in
            try WebsiteVisit.order(WebsiteVisit.Columns.id).fetchAll(db)
        }
    }

    func test_record_createsFirstVisit() throws {
        let tab = BrowserTab(url: "https://www.youtube.com/watch?v=1", title: "Video 1")
        try recorder.record(activityId: activityId, tab: tab)

        let visits = try fetchVisits()
        XCTAssertEqual(visits.count, 1)
        XCTAssertEqual(visits[0].domain, "youtube.com")
        XCTAssertEqual(visits[0].url, tab.url)
        XCTAssertEqual(visits[0].title, "Video 1")
        XCTAssertNil(visits[0].endTime)
    }

    func test_record_isNoop_whenSameURLAndTitle() throws {
        let tab = BrowserTab(url: "https://www.example.com/", title: "Example")
        try recorder.record(activityId: activityId, tab: tab)
        try recorder.record(activityId: activityId, tab: tab)
        try recorder.record(activityId: activityId, tab: tab)

        let visits = try fetchVisits()
        XCTAssertEqual(visits.count, 1)
    }

    func test_record_closesAndOpens_onURLChange() throws {
        let t0 = Date()
        let t1 = t0.addingTimeInterval(60)
        try recorder.record(activityId: activityId,
                            tab: BrowserTab(url: "https://a.com/", title: "A"),
                            now: t0)
        try recorder.record(activityId: activityId,
                            tab: BrowserTab(url: "https://b.com/", title: "B"),
                            now: t1)

        let visits = try fetchVisits()
        XCTAssertEqual(visits.count, 2)
        XCTAssertEqual(visits[0].domain, "a.com")
        XCTAssertEqual(visits[0].endTime?.timeIntervalSinceReferenceDate ?? 0,
                       t1.timeIntervalSinceReferenceDate, accuracy: 0.01)
        XCTAssertEqual(visits[1].domain, "b.com")
        XCTAssertNil(visits[1].endTime)
    }

    func test_record_closesAndOpens_onTitleChange_sameDomain() throws {
        try recorder.record(activityId: activityId,
                            tab: BrowserTab(url: "https://docs.google.com/document/d/1",
                                            title: "Doc 1"))
        try recorder.record(activityId: activityId,
                            tab: BrowserTab(url: "https://docs.google.com/document/d/1",
                                            title: "Doc 1 (renamed)"))

        let visits = try fetchVisits()
        XCTAssertEqual(visits.count, 2)
        XCTAssertNotNil(visits[0].endTime)
        XCTAssertNil(visits[1].endTime)
    }

    func test_record_skipsChromeInternalURL_andClosesPending() throws {
        try recorder.record(activityId: activityId,
                            tab: BrowserTab(url: "https://github.com/", title: "GH"))
        try recorder.record(activityId: activityId,
                            tab: BrowserTab(url: "chrome://settings", title: "Settings"))

        let visits = try fetchVisits()
        XCTAssertEqual(visits.count, 1)
        XCTAssertNotNil(visits[0].endTime, "github visit should be closed by chrome:// URL")
    }

    func test_closePending_closesOpenVisit() throws {
        try recorder.record(activityId: activityId,
                            tab: BrowserTab(url: "https://example.com/", title: "Ex"))
        try recorder.closePending(activityId: activityId)

        let visits = try fetchVisits()
        XCTAssertEqual(visits.count, 1)
        XCTAssertNotNil(visits[0].endTime)
    }

    func test_closePending_isNoopWhenNoneOpen() throws {
        XCTAssertNoThrow(try recorder.closePending(activityId: activityId))
    }

    func test_record_closesPreviousActivityVisit_whenActivityRotates() throws {
        var otherId: Int64 = 0
        try db.dbPool.write { dbConn in
            var act = Activity(id: nil, uuid: UUID().uuidString,
                               bundleId: "com.google.Chrome",
                               appName: "Chrome",
                               windowTitle: nil,
                               startTime: Date(),
                               endTime: nil,
                               isIdle: false,
                               categoryId: nil,
                               createdAt: Date())
            try act.insert(dbConn)
            otherId = act.id!
        }
        let t0 = Date()
        let t1 = t0.addingTimeInterval(60)

        try recorder.record(activityId: activityId,
                            tab: BrowserTab(url: "https://a.com/", title: "A"),
                            now: t0)
        try recorder.record(activityId: otherId,
                            tab: BrowserTab(url: "https://b.com/", title: "B"),
                            now: t1)

        let visits = try fetchVisits()
        XCTAssertEqual(visits.count, 2)
        XCTAssertEqual(visits[0].activityId, activityId)
        XCTAssertNotNil(visits[0].endTime, "old activity's visit must be closed when a new activity opens a visit")
        XCTAssertEqual(visits[0].endTime?.timeIntervalSinceReferenceDate ?? 0,
                       t1.timeIntervalSinceReferenceDate, accuracy: 0.01)
        XCTAssertEqual(visits[1].activityId, otherId)
        XCTAssertNil(visits[1].endTime)
    }

    func test_cleanupOrphaned_usesParentActivityEndTime() throws {
        let start = Date().addingTimeInterval(-3600)
        let parentEnd = start.addingTimeInterval(600)
        var parentId: Int64 = 0
        try db.dbPool.write { dbConn in
            var act = Activity(id: nil, uuid: UUID().uuidString,
                               bundleId: "com.google.Chrome",
                               appName: "Chrome",
                               windowTitle: nil,
                               startTime: start,
                               endTime: parentEnd,
                               isIdle: false,
                               categoryId: nil,
                               createdAt: start)
            try act.insert(dbConn)
            parentId = act.id!

            var visit = WebsiteVisit(id: nil,
                                     uuid: UUID().uuidString,
                                     activityId: parentId,
                                     url: "https://orphan.com/",
                                     domain: "orphan.com",
                                     title: nil,
                                     startTime: start,
                                     endTime: nil)
            try visit.insert(dbConn)
        }

        try recorder.cleanupOrphaned()

        let visits = try fetchVisits()
        XCTAssertEqual(visits.count, 1)
        XCTAssertEqual(visits[0].endTime?.timeIntervalSinceReferenceDate ?? 0,
                       parentEnd.timeIntervalSinceReferenceDate, accuracy: 0.01)
    }

    func test_cleanupOrphaned_fallsBackToStartPlus5Minutes_whenParentAlsoOrphaned() throws {
        let start = Date().addingTimeInterval(-3600)
        try db.dbPool.write { dbConn in
            var act = Activity(id: nil, uuid: UUID().uuidString,
                               bundleId: "com.google.Chrome",
                               appName: "Chrome",
                               windowTitle: nil,
                               startTime: start,
                               endTime: nil,
                               isIdle: false,
                               categoryId: nil,
                               createdAt: start)
            try act.insert(dbConn)
            var visit = WebsiteVisit(id: nil,
                                     uuid: UUID().uuidString,
                                     activityId: act.id!,
                                     url: "https://orphan.com/",
                                     domain: "orphan.com",
                                     title: nil,
                                     startTime: start,
                                     endTime: nil)
            try visit.insert(dbConn)
        }

        try recorder.cleanupOrphaned()

        let visits = try fetchVisits()
        XCTAssertEqual(visits.count, 1)
        let elapsed = (visits[0].endTime?.timeIntervalSince(start)) ?? 0
        XCTAssertEqual(elapsed, 300, accuracy: 1.0, "fallback should be startTime + 5 minutes")
    }

    func test_closeAllPending_closesAcrossActivities() throws {
        var otherId: Int64 = 0
        try db.dbPool.write { dbConn in
            var act = Activity(id: nil, uuid: UUID().uuidString,
                               bundleId: "com.google.Chrome",
                               appName: "Chrome",
                               windowTitle: nil,
                               startTime: Date(),
                               endTime: nil,
                               isIdle: false,
                               categoryId: nil,
                               createdAt: Date())
            try act.insert(dbConn)
            otherId = act.id!
        }
        try recorder.record(activityId: activityId,
                            tab: BrowserTab(url: "https://a.com/", title: "A"))
        try recorder.record(activityId: otherId,
                            tab: BrowserTab(url: "https://b.com/", title: "B"))

        try recorder.closeAllPending()

        let visits = try fetchVisits()
        XCTAssertEqual(visits.count, 2)
        XCTAssertTrue(visits.allSatisfy { $0.endTime != nil })
    }
}
