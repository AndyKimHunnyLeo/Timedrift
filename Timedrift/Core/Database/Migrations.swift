import Foundation
import GRDB

enum Migrations {
    static func registerAll(in migrator: inout DatabaseMigrator) {
        migrator.registerMigration("v1") { db in
            try db.create(table: "categories") { table in
                table.autoIncrementedPrimaryKey("id")
                table.column("uuid", .text).notNull().unique()
                table.column("key", .text).notNull().unique()
                table.column("displayName", .text).notNull()
                table.column("color", .text).notNull()
                table.column("sortOrder", .integer).notNull()
                table.column("isSystem", .boolean).notNull()
                table.column("createdAt", .datetime).notNull()
            }

            try db.create(table: "rules") { table in
                table.autoIncrementedPrimaryKey("id")
                table.column("uuid", .text).notNull().unique()
                table.column("priority", .integer).notNull()
                table.column("matchType", .text).notNull()
                table.column("pattern", .text).notNull()
                table.column("categoryId", .integer)
                    .notNull()
                    .references("categories", onDelete: .restrict)
                table.column("enabled", .boolean).notNull().defaults(to: true)
                table.column("isSeeded", .boolean).notNull()
                table.column("createdAt", .datetime).notNull()
                table.column("updatedAt", .datetime).notNull()
            }

            try db.create(table: "excluded_apps") { table in
                table.autoIncrementedPrimaryKey("id")
                table.column("bundleId", .text).notNull().unique()
                table.column("reason", .text).notNull()
                table.column("createdAt", .datetime).notNull()
            }

            try db.create(table: "activities") { table in
                table.autoIncrementedPrimaryKey("id")
                table.column("uuid", .text).notNull().unique()
                table.column("bundleId", .text).notNull()
                table.column("appName", .text).notNull()
                table.column("windowTitle", .text)
                table.column("startTime", .datetime).notNull()
                table.column("endTime", .datetime)
                table.column("isIdle", .boolean).notNull().defaults(to: false)
                table.column("categoryId", .integer)
                    .references("categories", onDelete: .setNull)
                table.column("createdAt", .datetime).notNull()
            }

            try db.create(table: "website_visits") { table in
                table.autoIncrementedPrimaryKey("id")
                table.column("uuid", .text).notNull().unique()
                table.column("activityId", .integer)
                    .notNull()
                    .references("activities", onDelete: .cascade)
                table.column("url", .text).notNull()
                table.column("domain", .text).notNull()
                table.column("title", .text)
                table.column("startTime", .datetime).notNull()
                table.column("endTime", .datetime)
            }

            try db.create(index: "idx_activities_startTime",
                          on: "activities",
                          columns: ["startTime"])
            try db.create(index: "idx_activities_bundleId_start",
                          on: "activities",
                          columns: ["bundleId", "startTime"])
            try db.create(index: "idx_activities_category_start",
                          on: "activities",
                          columns: ["categoryId", "startTime"])
            try db.create(index: "idx_activities_endTime_null",
                          on: "activities",
                          columns: ["endTime"],
                          condition: Column("endTime") == nil)
            try db.create(index: "idx_rules_priority_enabled",
                          on: "rules",
                          columns: ["priority", "enabled"])
            try db.create(index: "idx_website_visits_domain_start",
                          on: "website_visits",
                          columns: ["domain", "startTime"])
        }

        migrator.registerMigration("v2") { db in
            try db.create(table: "reports") { table in
                table.autoIncrementedPrimaryKey("id")
                table.column("uuid", .text).notNull().unique()
                table.column("weekStart", .datetime).notNull().unique()
                table.column("generatedAt", .datetime).notNull()
                table.column("readAt", .datetime)
                table.column("payload", .text).notNull()
                table.column("createdAt", .datetime).notNull()
            }
            try db.create(index: "idx_reports_weekStart",
                          on: "reports",
                          columns: ["weekStart"])
            try db.create(index: "idx_reports_readAt_null",
                          on: "reports",
                          columns: ["readAt"],
                          condition: Column("readAt") == nil)
        }
    }
}
