import Foundation
import GRDB
import Combine

struct WeeklyReport: Equatable {
    let weekStart: Date
    let generatedAt: Date
    let readAt: Date?
    let payload: WeeklyReportPayload
    var isUnread: Bool { readAt == nil }
}

final class ReportStore {
    let dbPool: DatabasePool
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    init(dbPool: DatabasePool) {
        self.dbPool = dbPool
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        self.encoder = enc
        self.decoder = dec
    }

    func save(_ payload: WeeklyReportPayload, weekStart: Date, now: Date = Date()) throws {
        let json = try encoder.encode(payload)
        let payloadString = String(data: json, encoding: .utf8) ?? "{}"
        try dbPool.write { db in
            if var existing = try ReportRecord
                .filter(ReportRecord.Columns.weekStart == weekStart)
                .fetchOne(db) {
                existing.payload = payloadString
                existing.generatedAt = now
                try existing.update(db)
            } else {
                var rec = ReportRecord(id: nil,
                                       uuid: UUID().uuidString,
                                       weekStart: weekStart,
                                       generatedAt: now,
                                       readAt: nil,
                                       payload: payloadString,
                                       createdAt: now)
                try rec.insert(db)
            }
        }
    }

    func load(weekStart: Date) -> WeeklyReport? {
        let result: WeeklyReport?? = try? dbPool.read { db -> WeeklyReport? in
            guard let rec = try ReportRecord
                .filter(ReportRecord.Columns.weekStart == weekStart)
                .fetchOne(db) else { return nil }
            return try self.hydrate(rec)
        }
        return result ?? nil
    }

    func recent(limit: Int) -> [WeeklyReport] {
        (try? dbPool.read { db in
            try ReportRecord
                .order(ReportRecord.Columns.weekStart.desc)
                .limit(limit)
                .fetchAll(db)
                .compactMap { try? self.hydrate($0) }
        }) ?? []
    }

    func markRead(weekStart: Date, now: Date = Date()) throws {
        try dbPool.write { db in
            try db.execute(sql: """
                UPDATE reports SET readAt = ? WHERE weekStart = ? AND readAt IS NULL
                """, arguments: [now, weekStart])
        }
    }

    func unreadCount() -> Int {
        (try? dbPool.read { db in
            try ReportRecord
                .filter(ReportRecord.Columns.readAt == nil)
                .fetchCount(db)
        }) ?? 0
    }

    func observeUnreadCount() -> AnyPublisher<Int, Never> {
        ValueObservation
            .tracking { db in
                try ReportRecord
                    .filter(ReportRecord.Columns.readAt == nil)
                    .fetchCount(db)
            }
            .publisher(in: dbPool)
            .replaceError(with: 0)
            .eraseToAnyPublisher()
    }

    func observeRecent(limit: Int) -> AnyPublisher<[WeeklyReport], Never> {
        let decoder = self.decoder
        return ValueObservation
            .tracking { db -> [WeeklyReport] in
                let recs = try ReportRecord
                    .order(ReportRecord.Columns.weekStart.desc)
                    .limit(limit)
                    .fetchAll(db)
                return recs.compactMap { rec -> WeeklyReport? in
                    guard let data = rec.payload.data(using: .utf8),
                          let payload = try? decoder.decode(WeeklyReportPayload.self, from: data)
                    else { return nil }
                    return WeeklyReport(weekStart: rec.weekStart,
                                        generatedAt: rec.generatedAt,
                                        readAt: rec.readAt,
                                        payload: payload)
                }
            }
            .publisher(in: dbPool)
            .replaceError(with: [])
            .eraseToAnyPublisher()
    }

    private func hydrate(_ rec: ReportRecord) throws -> WeeklyReport {
        let data = rec.payload.data(using: .utf8) ?? Data()
        let payload = try decoder.decode(WeeklyReportPayload.self, from: data)
        return WeeklyReport(weekStart: rec.weekStart,
                            generatedAt: rec.generatedAt,
                            readAt: rec.readAt,
                            payload: payload)
    }
}
