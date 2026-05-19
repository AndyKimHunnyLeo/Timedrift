import Foundation
import GRDB

/// Deletes activity rows older than `retentionDays` and reclaims disk space.
/// `website_visits` rows are removed automatically via `ON DELETE CASCADE`.
/// Runs at most once every 24h, gated by a UserDefaults timestamp.
final class RetentionPruner {
    static let retentionDays: Int = 365
    static let runInterval: TimeInterval = 24 * 60 * 60

    private let dbPool: DatabasePool
    private let defaults: UserDefaults
    private let clock: () -> Date

    private enum Keys {
        static let lastRun = "retention.lastRunAt"
    }

    init(dbPool: DatabasePool,
         defaults: UserDefaults = .standard,
         clock: @escaping () -> Date = Date.init) {
        self.dbPool = dbPool
        self.defaults = defaults
        self.clock = clock
    }

    @discardableResult
    func runIfDue(retentionDays: Int = retentionDays) throws -> Bool {
        let now = clock()
        if let last = defaults.object(forKey: Keys.lastRun) as? Date,
           now.timeIntervalSince(last) < Self.runInterval {
            return false
        }
        try prune(retentionDays: retentionDays, now: now)
        defaults.set(now, forKey: Keys.lastRun)
        return true
    }

    /// Always runs regardless of throttle. Returns number of activities deleted.
    @discardableResult
    func prune(retentionDays: Int, now: Date = Date()) throws -> Int {
        let cutoff = now.addingTimeInterval(-Double(retentionDays) * 86_400)
        let deleted: Int = try dbPool.write { db in
            try Activity
                .filter(Activity.Columns.startTime < cutoff)
                .deleteAll(db)
        }
        if deleted > 0 {
            try dbPool.writeWithoutTransaction { db in
                try db.execute(sql: "VACUUM")
            }
        }
        return deleted
    }
}
