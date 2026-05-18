import Foundation
import GRDB

final class RuleEngine {
    private let dbPool: DatabasePool

    init(dbPool: DatabasePool) {
        self.dbPool = dbPool
    }

    /// V1: bundleId equality match on enabled rules, lowest priority wins.
    /// Falls back to the `neutral` category if no rule matches.
    func classify(bundleId: String, windowTitle: String?) -> Int64? {
        do {
            return try dbPool.read { db -> Int64? in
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
