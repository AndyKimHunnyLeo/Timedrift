import XCTest
import GRDB
@testable import Timedrift

final class ReportRecordTests: XCTestCase {
    func test_insertAndFetch_roundTrip() throws {
        let db = try DatabaseManager(location: .inMemory)
        let now = Date()
        let id: Int64 = try db.dbPool.write { db in
            var rec = ReportRecord(id: nil,
                                   uuid: "uid-1",
                                   weekStart: now,
                                   generatedAt: now,
                                   readAt: nil,
                                   payload: "{\"v\":1}",
                                   createdAt: now)
            try rec.insert(db)
            return rec.id!
        }
        let fetched = try db.dbPool.read { db in
            try ReportRecord.fetchOne(db, key: id)
        }
        XCTAssertEqual(fetched?.uuid, "uid-1")
        XCTAssertEqual(fetched?.payload, "{\"v\":1}")
        XCTAssertNil(fetched?.readAt)
    }
}
