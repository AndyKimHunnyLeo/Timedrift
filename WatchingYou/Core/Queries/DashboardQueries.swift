import Foundation
import GRDB

struct DaySummary: Equatable {
    var byCategory: [Int64: TimeInterval] = [:]
    var totalSeconds: TimeInterval { byCategory.values.reduce(0, +) }
    static let empty = DaySummary()
}

struct AppUsage: Equatable, Identifiable {
    var id: String { bundleId }
    let bundleId: String
    let appName: String
    let seconds: TimeInterval
    let categoryId: Int64?
}

enum DashboardQueries {
    /// Returns total seconds spent in `day` per categoryId, clipped to the day's bounds.
    static func summary(_ db: Database, day: Date) throws -> DaySummary {
        var summary = DaySummary()
        for activity in try overlappingActivities(db, day: day) {
            let seconds = clippedDuration(activity, day: day)
            guard seconds > 0, let categoryId = activity.categoryId else { continue }
            summary.byCategory[categoryId, default: 0] += seconds
        }
        return summary
    }

    /// Apps ranked by total seconds within the day; top `limit` results.
    static func topApps(_ db: Database, day: Date, limit: Int) throws -> [AppUsage] {
        try aggregate(activities: try overlappingActivities(db, day: day), day: day)
            .sorted { $0.seconds > $1.seconds }
            .prefix(limit)
            .map { $0 }
    }

    /// Activities with NULL categoryId in the given day, grouped by app.
    static func unclassifiedApps(_ db: Database, day: Date) throws -> [AppUsage] {
        let pool = try overlappingActivities(db, day: day).filter { $0.categoryId == nil }
        return try aggregate(activities: pool, day: day)
            .sorted { $0.seconds > $1.seconds }
    }

    // MARK: - Helpers

    private static func overlappingActivities(_ db: Database, day: Date) throws -> [Activity] {
        let (start, end) = day.dayRange
        return try Activity
            .filter(Activity.Columns.startTime < end)
            .filter(Activity.Columns.endTime == nil || Activity.Columns.endTime > start)
            .fetchAll(db)
    }

    private static func clippedDuration(_ activity: Activity, day: Date) -> TimeInterval {
        let (start, end) = day.dayRange
        let clipStart = max(activity.startTime, start)
        let clipEnd = min(activity.endTime ?? end, end)
        return clipEnd.timeIntervalSince(clipStart)
    }

    private static func aggregate(activities: [Activity], day: Date) -> [AppUsage] {
        struct Accumulator {
            var bundleId: String
            var appName: String
            var seconds: TimeInterval
            var categoryId: Int64?
        }
        var byBundle: [String: Accumulator] = [:]
        for activity in activities {
            let seconds = clippedDuration(activity, day: day)
            guard seconds > 0 else { continue }
            if var existing = byBundle[activity.bundleId] {
                existing.seconds += seconds
                if existing.categoryId == nil { existing.categoryId = activity.categoryId }
                byBundle[activity.bundleId] = existing
            } else {
                byBundle[activity.bundleId] = Accumulator(
                    bundleId: activity.bundleId,
                    appName: activity.appName,
                    seconds: seconds,
                    categoryId: activity.categoryId
                )
            }
        }
        return byBundle.values.map { a in
            AppUsage(bundleId: a.bundleId,
                     appName: a.appName,
                     seconds: a.seconds,
                     categoryId: a.categoryId)
        }
    }
}
