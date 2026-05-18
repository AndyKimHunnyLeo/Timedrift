import Foundation
import GRDB

enum Seeds {
    static func run(in dbPool: DatabasePool, selfBundleId: String) throws {
        try dbPool.write { db in
            try seedCategories(db)
            try seedRules(db)
            try seedExcludedApps(db, selfBundleId: selfBundleId)
        }
    }

    private static func seedCategories(_ db: Database) throws {
        let now = Date()
        let defaults: [(key: String, name: String, color: String, order: Int)] = [
            ("work", "Work", "#4CAF50", 0),
            ("play", "Play", "#FF9800", 1),
            ("neutral", "Neutral", "#9E9E9E", 2),
        ]

        for value in defaults {
            let exists = try Category
                .filter(Category.Columns.key == value.key)
                .fetchCount(db) > 0
            if exists { continue }

            var category = Category(id: nil,
                                    uuid: UUID().uuidString,
                                    key: value.key,
                                    displayName: value.name,
                                    color: value.color,
                                    sortOrder: value.order,
                                    isSystem: true,
                                    createdAt: now)
            try category.insert(db)
        }
    }

    private static func seedRules(_ db: Database) throws {
        let now = Date()

        let workId = try Category
            .filter(Category.Columns.key == Category.SystemKey.work)
            .fetchOne(db)!.id!
        let playId = try Category
            .filter(Category.Columns.key == Category.SystemKey.play)
            .fetchOne(db)!.id!

        // App rules (priority 10/20)
        let appRules: [(priority: Int, bundleId: String, categoryId: Int64)] = [
            (10, "com.apple.dt.Xcode", workId),
            (10, "com.microsoft.VSCode", workId),
            (10, "com.todesktop.230313mzl4w4u92", workId),
            (10, "com.figma.Desktop", workId),
            (10, "com.tinyspeck.slackmacgap", workId),
            (10, "com.apple.Terminal", workId),
            (10, "com.googlecode.iterm2", workId),
            (20, "com.spotify.client", playId),
            (20, "com.colliderli.iina", playId),
            (20, "com.hnc.Discord", playId),
        ]
        for value in appRules {
            try insertSeededRuleIfMissing(db, matchType: .app,
                                          priority: value.priority,
                                          pattern: value.bundleId,
                                          categoryId: value.categoryId,
                                          now: now)
        }

        // Domain rules (priority 8, higher than app so browser usage of a
        // known site overrides the browser's own app rule).
        let domainRules: [(domain: String, categoryId: Int64)] = [
            ("github.com", workId),
            ("docs.google.com", workId),
            ("notion.so", workId),
            ("www.notion.so", workId),
            ("linear.app", workId),
            ("figma.com", workId),
            ("youtube.com", playId),
            ("netflix.com", playId),
            ("twitch.tv", playId),
            ("reddit.com", playId),
        ]
        for value in domainRules {
            try insertSeededRuleIfMissing(db, matchType: .domain,
                                          priority: 8,
                                          pattern: value.domain,
                                          categoryId: value.categoryId,
                                          now: now)
        }
    }

    private static func insertSeededRuleIfMissing(_ db: Database,
                                                  matchType: RuleMatchType,
                                                  priority: Int,
                                                  pattern: String,
                                                  categoryId: Int64,
                                                  now: Date) throws {
        let exists = try Rule
            .filter(Rule.Columns.matchType == matchType.rawValue)
            .filter(Rule.Columns.pattern == pattern)
            .filter(Rule.Columns.isSeeded == true)
            .fetchCount(db) > 0
        if exists { return }

        var rule = Rule(id: nil,
                        uuid: UUID().uuidString,
                        priority: priority,
                        matchType: matchType,
                        pattern: pattern,
                        categoryId: categoryId,
                        enabled: true,
                        isSeeded: true,
                        createdAt: now,
                        updatedAt: now)
        try rule.insert(db)
    }

    private static func seedExcludedApps(_ db: Database, selfBundleId: String) throws {
        let now = Date()
        let defaults: [(bundleId: String, reason: ExclusionReason)] = [
            ("com.1password.1password", .sensitive),
            ("com.apple.keychainaccess", .sensitive),
            ("com.apple.systempreferences", .system),
            ("com.apple.ActivityMonitor", .system),
            ("com.apple.loginwindow", .system),
            (selfBundleId, .self),
        ]

        for value in defaults {
            let exists = try ExcludedApp
                .filter(ExcludedApp.Columns.bundleId == value.bundleId)
                .fetchCount(db) > 0
            if exists { continue }

            var excludedApp = ExcludedApp(id: nil,
                                          bundleId: value.bundleId,
                                          reason: value.reason,
                                          createdAt: now)
            try excludedApp.insert(db)
        }
    }
}
