import Foundation
import GRDB

/// Mirrors SessionRecorder but for `website_visits`. Invariant: at most one
/// open visit exists across the whole table — only the active foreground
/// browser tab can be open. Same activity+URL+title is a no-op; any other
/// change closes ALL open visits (defends against orphans left behind when
/// SessionRecorder rotates activities without us being told). Non-http(s)
/// URLs (chrome://, about:, file:) close any pending visit.
final class VisitRecorder {
    private let dbPool: DatabasePool

    init(dbPool: DatabasePool) {
        self.dbPool = dbPool
    }

    func record(activityId: Int64, tab: BrowserTab, now: Date = Date()) throws {
        guard let domain = URLDomain.normalized(from: tab.url) else {
            try closeAllPending(now: now)
            return
        }
        try dbPool.write { db in
            let current = try WebsiteVisit
                .filter(WebsiteVisit.Columns.endTime == nil)
                .fetchOne(db)

            if let current,
               current.activityId == activityId,
               current.url == tab.url,
               current.title == tab.title {
                return
            }

            // Close ALL open visits, not just one. When SessionRecorder
            // rotates the activity, visits attached to the previous activity
            // would otherwise stay open and overlap with the new one.
            try db.execute(
                sql: "UPDATE website_visits SET endTime = ? WHERE endTime IS NULL",
                arguments: [now]
            )

            var row = WebsiteVisit(
                id: nil,
                uuid: UUID().uuidString,
                activityId: activityId,
                url: tab.url,
                domain: domain,
                title: tab.title,
                startTime: now,
                endTime: nil
            )
            try row.insert(db)
        }
    }

    func closePending(activityId: Int64, now: Date = Date()) throws {
        try dbPool.write { db in
            guard var current = try WebsiteVisit
                .filter(WebsiteVisit.Columns.endTime == nil)
                .filter(WebsiteVisit.Columns.activityId == activityId)
                .fetchOne(db) else { return }
            current.endTime = now
            try current.update(db)
        }
    }

    func closeAllPending(now: Date = Date()) throws {
        try dbPool.write { db in
            let pending = try WebsiteVisit
                .filter(WebsiteVisit.Columns.endTime == nil)
                .fetchAll(db)
            for var row in pending {
                row.endTime = now
                try row.update(db)
            }
        }
    }

    /// Closes orphan visits left by a prior crash or stale activity rotation.
    /// Prefers the parent activity's endTime (so visit duration tracks the
    /// real activity window), and falls back to startTime + 5min when the
    /// parent is also orphaned.
    func cleanupOrphaned() throws {
        try dbPool.write { db in
            try db.execute(sql: """
                UPDATE website_visits
                SET endTime = COALESCE(
                    (SELECT endTime FROM activities WHERE id = website_visits.activityId),
                    datetime(startTime, '+5 minutes')
                )
                WHERE endTime IS NULL
            """)
        }
    }
}
