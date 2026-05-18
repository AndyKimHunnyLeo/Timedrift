import XCTest
import GRDB
@testable import WatchingYou

final class SessionRecorderTests: XCTestCase {
    var db: DatabaseManager!
    var recorder: SessionRecorder!
    var workId: Int64!
    var neutralId: Int64!

    override func setUpWithError() throws {
        db = try DatabaseManager(location: .inMemory)
        try Seeds.run(in: db.dbPool, selfBundleId: "ai.supahuman.Tests")

        workId = try db.dbPool.read {
            try Category.filter(Category.Columns.key == "work").fetchOne($0)
        }!.id!
        neutralId = try db.dbPool.read {
            try Category.filter(Category.Columns.key == "neutral").fetchOne($0)
        }!.id!

        let classifier: (String, String?, String?) -> Int64? = { [workId, neutralId] bundleId, _, _ in
            bundleId == "com.apple.dt.Xcode" ? workId : neutralId
        }
        recorder = SessionRecorder(dbPool: db.dbPool, classify: classifier)
    }

    private func activeApp(_ bundleId: String) -> ActiveApp {
        ActiveApp(bundleId: bundleId, name: bundleId, pid: 1)
    }

    func test_record_createsFirstSession_whenNoneExists() throws {
        try recorder.record(app: activeApp("com.apple.dt.Xcode"),
                            windowTitle: "ContentView.swift",
                            now: Date())

        let rows = try db.dbPool.read { try Activity.fetchAll($0) }
        XCTAssertEqual(rows.count, 1)
        XCTAssertNil(rows[0].endTime)
        XCTAssertEqual(rows[0].bundleId, "com.apple.dt.Xcode")
        XCTAssertEqual(rows[0].windowTitle, "ContentView.swift")
    }

    func test_record_isNoop_whenSameAppAndWindow() throws {
        let t = Date()
        try recorder.record(app: activeApp("com.apple.dt.Xcode"),
                            windowTitle: "ContentView.swift", now: t)
        try recorder.record(app: activeApp("com.apple.dt.Xcode"),
                            windowTitle: "ContentView.swift",
                            now: t.addingTimeInterval(5))

        let rows = try db.dbPool.read { try Activity.fetchAll($0) }
        XCTAssertEqual(rows.count, 1)
        XCTAssertNil(rows[0].endTime)
    }

    func test_record_closesPreviousAndOpensNew_whenAppChanges() throws {
        let t0 = Date()
        let t1 = t0.addingTimeInterval(10)
        try recorder.record(app: activeApp("com.apple.dt.Xcode"),
                            windowTitle: "A.swift", now: t0)
        try recorder.record(app: activeApp("com.spotify.client"),
                            windowTitle: nil, now: t1)

        let rows = try db.dbPool.read {
            try Activity.order(Activity.Columns.id).fetchAll($0)
        }
        XCTAssertEqual(rows.count, 2)
        XCTAssertEqual(rows[0].endTime?.timeIntervalSinceReferenceDate ?? -1,
                       t1.timeIntervalSinceReferenceDate,
                       accuracy: 0.001)
        XCTAssertNil(rows[1].endTime)
    }

    func test_record_closesPreviousAndOpensNew_whenWindowTitleChanges() throws {
        let t0 = Date()
        let t1 = t0.addingTimeInterval(5)
        try recorder.record(app: activeApp("com.apple.dt.Xcode"),
                            windowTitle: "A.swift", now: t0)
        try recorder.record(app: activeApp("com.apple.dt.Xcode"),
                            windowTitle: "B.swift", now: t1)

        let rows = try db.dbPool.read {
            try Activity.order(Activity.Columns.id).fetchAll($0)
        }
        XCTAssertEqual(rows.count, 2)
    }

    func test_closePending_marksIdle_andLeavesNoOpenSession() throws {
        try recorder.record(app: activeApp("com.apple.dt.Xcode"),
                            windowTitle: "A.swift", now: Date())
        try recorder.closePending(now: Date().addingTimeInterval(60), isIdle: true)

        let pending = try db.dbPool.read {
            try Activity.filter(Activity.Columns.endTime == nil).fetchCount($0)
        }
        XCTAssertEqual(pending, 0)

        let idle = try db.dbPool.read {
            try Activity.filter(Activity.Columns.isIdle == true).fetchCount($0)
        }
        XCTAssertEqual(idle, 1)
    }

    func test_cleanupOrphaned_setsFallbackEndTime() throws {
        let t0 = Date(timeIntervalSinceReferenceDate: 100_000)
        try recorder.record(app: activeApp("com.apple.dt.Xcode"),
                            windowTitle: "A.swift", now: t0)
        try recorder.cleanupOrphaned()

        let rows = try db.dbPool.read { try Activity.fetchAll($0) }
        XCTAssertEqual(rows.count, 1)
        let r = rows[0]
        XCTAssertNotNil(r.endTime)
        XCTAssertEqual(r.endTime?.timeIntervalSinceReferenceDate ?? -1,
                       r.startTime.addingTimeInterval(300).timeIntervalSinceReferenceDate,
                       accuracy: 0.001)
        XCTAssertTrue(r.isIdle)
    }

    func test_record_classifiesNewSession() throws {
        try recorder.record(app: activeApp("com.apple.dt.Xcode"),
                            windowTitle: nil, now: Date())

        let row = try db.dbPool.read { try Activity.fetchOne($0) }!
        XCTAssertEqual(row.categoryId, workId)
    }
}
