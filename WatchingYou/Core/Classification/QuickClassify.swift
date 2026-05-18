import Foundation
import GRDB

enum QuickClassify {
    /// Creates a high-priority user rule (priority 5) for the given bundleId,
    /// and re-classifies all existing activities with that bundleId across all time.
    static func assign(bundleId: String,
                       to categoryId: Int64,
                       in dbPool: DatabasePool) throws {
        try dbPool.write { db in
            let now = Date()

            if var existing = try Rule
                .filter(Rule.Columns.pattern == bundleId)
                .filter(Rule.Columns.isSeeded == false)
                .filter(Rule.Columns.matchType == RuleMatchType.app.rawValue)
                .fetchOne(db) {
                existing.categoryId = categoryId
                existing.enabled = true
                existing.updatedAt = now
                try existing.update(db)
            } else {
                var rule = Rule(id: nil,
                                uuid: UUID().uuidString,
                                priority: 5,
                                matchType: .app,
                                pattern: bundleId,
                                categoryId: categoryId,
                                enabled: true,
                                isSeeded: false,
                                createdAt: now,
                                updatedAt: now)
                try rule.insert(db)
            }

            try db.execute(
                sql: "UPDATE activities SET categoryId = ? WHERE bundleId = ?",
                arguments: [categoryId, bundleId]
            )
        }
    }
}
