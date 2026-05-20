import XCTest
import GRDB
@testable import Timedrift

final class MigrationsV2Tests: XCTestCase {
    func test_v2_createsReportsTable() throws {
        let db = try DatabaseManager(location: .inMemory)
        try db.dbPool.read { db in
            let exists = try db.tableExists("reports")
            XCTAssertTrue(exists)
        }
    }

    func test_v2_reportsHasUniqueWeekStart() throws {
        let db = try DatabaseManager(location: .inMemory)
        let now = Date()
        try db.dbPool.write { db in
            try db.execute(sql: """
                INSERT INTO reports (uuid, weekStart, generatedAt, payload, createdAt)
                VALUES (?, ?, ?, ?, ?)
                """, arguments: ["a", now, now, "{}", now])
        }
        XCTAssertThrowsError(try db.dbPool.write { db in
            try db.execute(sql: """
                INSERT INTO reports (uuid, weekStart, generatedAt, payload, createdAt)
                VALUES (?, ?, ?, ?, ?)
                """, arguments: ["b", now, now, "{}", now])
        })
    }

    func test_v2_readAtNullable() throws {
        let db = try DatabaseManager(location: .inMemory)
        let now = Date()
        try db.dbPool.write { db in
            try db.execute(sql: """
                INSERT INTO reports (uuid, weekStart, generatedAt, readAt, payload, createdAt)
                VALUES (?, ?, ?, NULL, ?, ?)
                """, arguments: ["x", now, now, "{}", now])
            let readAt = try Date?.fetchOne(db, sql: "SELECT readAt FROM reports") ?? nil
            XCTAssertNil(readAt)
        }
    }
}
