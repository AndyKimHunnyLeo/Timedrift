import Foundation
import GRDB

final class SessionRecorder {
    private let dbPool: DatabasePool
    private let classify: (String, String?) -> Int64?

    init(dbPool: DatabasePool, classify: @escaping (String, String?) -> Int64?) {
        self.dbPool = dbPool
        self.classify = classify
    }

    func record(app: ActiveApp, windowTitle: String?, now: Date = Date()) throws {
        try dbPool.write { db in
            let current = try Activity
                .filter(Activity.Columns.endTime == nil)
                .fetchOne(db)

            if let current,
               current.bundleId == app.bundleId,
               current.windowTitle == windowTitle {
                return
            }

            if var current {
                current.endTime = now
                try current.update(db)
            }

            var row = Activity(
                id: nil,
                uuid: UUID().uuidString,
                bundleId: app.bundleId,
                appName: app.name,
                windowTitle: windowTitle,
                startTime: now,
                endTime: nil,
                isIdle: false,
                categoryId: self.classify(app.bundleId, windowTitle),
                createdAt: now
            )
            try row.insert(db)
        }
    }

    func closePending(now: Date = Date(), isIdle: Bool = false) throws {
        try dbPool.write { db in
            guard var current = try Activity
                .filter(Activity.Columns.endTime == nil)
                .fetchOne(db) else { return }
            current.endTime = now
            current.isIdle = isIdle
            try current.update(db)
        }
    }

    /// Closes any orphaned sessions left by a previous crash with a 5-minute fallback.
    func cleanupOrphaned() throws {
        try dbPool.write { db in
            let pending = try Activity
                .filter(Activity.Columns.endTime == nil)
                .fetchAll(db)
            for var row in pending {
                row.endTime = row.startTime.addingTimeInterval(300)
                row.isIdle = true
                try row.update(db)
            }
        }
    }
}
