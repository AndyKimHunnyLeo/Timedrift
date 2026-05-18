import Foundation
import GRDB

/// Mirrors SessionRecorder but for `website_visits`. One open visit per
/// activity at a time. Same URL+title is a no-op; any other change closes
/// the current visit and opens a new one. Non-http(s) URLs (chrome://,
/// about:, file:) are ignored and close any pending visit for the activity.
final class VisitRecorder {
    private let dbPool: DatabasePool

    init(dbPool: DatabasePool) {
        self.dbPool = dbPool
    }

    func record(activityId: Int64, tab: BrowserTab, now: Date = Date()) throws {
        guard let domain = URLDomain.normalized(from: tab.url) else {
            try closePending(activityId: activityId, now: now)
            return
        }
        try dbPool.write { db in
            let current = try WebsiteVisit
                .filter(WebsiteVisit.Columns.endTime == nil)
                .filter(WebsiteVisit.Columns.activityId == activityId)
                .fetchOne(db)

            if let current,
               current.url == tab.url,
               current.title == tab.title {
                return
            }

            if var current {
                current.endTime = now
                try current.update(db)
            }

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
}
