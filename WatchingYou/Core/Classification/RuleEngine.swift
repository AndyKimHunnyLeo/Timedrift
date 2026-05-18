import Foundation
import GRDB

final class RuleEngine {
    private let dbPool: DatabasePool

    init(dbPool: DatabasePool) {
        self.dbPool = dbPool
    }

    /// Resolves a categoryId for the given activity context. Match priority:
    /// 1. `.domain` rule for `domain` (only if domain is non-nil)
    /// 2. `.app` rule for `bundleId`
    /// 3. Fallback to the `neutral` system category.
    /// Within each match type, the lowest `priority` integer wins.
    func classify(bundleId: String, windowTitle: String?, domain: String? = nil) -> Int64? {
        do {
            return try dbPool.read { db -> Int64? in
                if let domain, !domain.isEmpty {
                    if let matched = try Rule
                        .filter(Rule.Columns.enabled == true)
                        .filter(Rule.Columns.matchType == RuleMatchType.domain.rawValue)
                        .filter(Rule.Columns.pattern == domain)
                        .order(Rule.Columns.priority)
                        .fetchOne(db) {
                        return matched.categoryId
                    }
                }

                if let matched = try Rule
                    .filter(Rule.Columns.enabled == true)
                    .filter(Rule.Columns.matchType == RuleMatchType.app.rawValue)
                    .filter(Rule.Columns.pattern == bundleId)
                    .order(Rule.Columns.priority)
                    .fetchOne(db) {
                    return matched.categoryId
                }

                return try Category
                    .filter(Category.Columns.key == Category.SystemKey.neutral)
                    .fetchOne(db)?.id
            }
        } catch {
            return nil
        }
    }
}
