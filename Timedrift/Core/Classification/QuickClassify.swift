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

    /// Creates or updates a high-priority user domain rule (priority 5).
    /// Also re-classifies any past activity whose only website visit was to this
    /// domain — so the dashboard reflects the change. Activities that span
    /// multiple domains are left untouched (their category was set by the app
    /// rule, not the domain).
    static func assignDomain(domain: String,
                             to categoryId: Int64,
                             in dbPool: DatabasePool) throws {
        let normalized = domain.trimmingCharacters(in: .whitespaces).lowercased()
        guard !normalized.isEmpty else { return }

        try dbPool.write { db in
            let now = Date()

            if var existing = try Rule
                .filter(Rule.Columns.pattern == normalized)
                .filter(Rule.Columns.isSeeded == false)
                .filter(Rule.Columns.matchType == RuleMatchType.domain.rawValue)
                .fetchOne(db) {
                existing.categoryId = categoryId
                existing.enabled = true
                existing.updatedAt = now
                try existing.update(db)
            } else {
                var rule = Rule(id: nil,
                                uuid: UUID().uuidString,
                                priority: 5,
                                matchType: .domain,
                                pattern: normalized,
                                categoryId: categoryId,
                                enabled: true,
                                isSeeded: false,
                                createdAt: now,
                                updatedAt: now)
                try rule.insert(db)
            }

            try db.execute(
                sql: """
                UPDATE activities
                SET categoryId = ?
                WHERE id IN (
                    SELECT activityId FROM website_visits WHERE domain = ?
                    EXCEPT
                    SELECT activityId FROM website_visits WHERE domain != ?
                )
                """,
                arguments: [categoryId, normalized, normalized]
            )
        }
    }
}
