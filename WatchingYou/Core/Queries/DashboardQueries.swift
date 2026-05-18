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

struct DomainUsage: Equatable, Identifiable {
    var id: String { domain }
    let domain: String
    let seconds: TimeInterval
    let categoryId: Int64?
}

enum DashboardQueries {
    /// Returns total seconds spent in `day` per categoryId, clipped to the day's bounds
    /// and to `now` (so an open session doesn't claim time until midnight).
    static func summary(_ db: Database, day: Date, now: Date = Date()) throws -> DaySummary {
        var summary = DaySummary()
        for activity in try overlappingActivities(db, day: day, now: now) {
            let seconds = clippedDuration(activity, day: day, now: now)
            guard seconds > 0, let categoryId = activity.categoryId else { continue }
            summary.byCategory[categoryId, default: 0] += seconds
        }
        return summary
    }

    /// Apps ranked by total seconds within the day; top `limit` results.
    static func topApps(_ db: Database, day: Date, limit: Int, now: Date = Date()) throws -> [AppUsage] {
        let acts = try overlappingActivities(db, day: day, now: now)
        return aggregate(activities: acts, day: day, now: now)
            .sorted { $0.seconds > $1.seconds }
            .prefix(limit)
            .map { $0 }
    }

    /// Top website domains by clipped seconds within the day. Domain entries
    /// inherit their `categoryId` from the parent activity (first seen wins).
    static func topDomains(_ db: Database, day: Date, limit: Int, now: Date = Date()) throws -> [DomainUsage] {
        let (start, end) = day.dayRange
        let visits = try WebsiteVisit
            .filter(WebsiteVisit.Columns.startTime < end)
            .filter(WebsiteVisit.Columns.endTime == nil || WebsiteVisit.Columns.endTime > start)
            .fetchAll(db)

        guard !visits.isEmpty else { return [] }

        let activityIds = Set(visits.map { $0.activityId })
        let activities = try Activity
            .filter(activityIds.contains(Activity.Columns.id))
            .fetchAll(db)
        var categoryByActivity: [Int64: Int64?] = [:]
        for a in activities {
            if let id = a.id { categoryByActivity[id] = a.categoryId }
        }

        struct Acc { var seconds: TimeInterval; var categoryId: Int64? }
        var byDomain: [String: Acc] = [:]
        for visit in visits {
            let clipStart = max(visit.startTime, start)
            let effectiveEnd = visit.endTime ?? now
            let clipEnd = min(effectiveEnd, end, now)
            let seconds = max(0, clipEnd.timeIntervalSince(clipStart))
            guard seconds > 0 else { continue }
            let category = categoryByActivity[visit.activityId] ?? nil
            if var existing = byDomain[visit.domain] {
                existing.seconds += seconds
                if existing.categoryId == nil { existing.categoryId = category }
                byDomain[visit.domain] = existing
            } else {
                byDomain[visit.domain] = Acc(seconds: seconds, categoryId: category)
            }
        }

        return byDomain
            .map { DomainUsage(domain: $0.key, seconds: $0.value.seconds, categoryId: $0.value.categoryId) }
            .sorted { $0.seconds > $1.seconds }
            .prefix(limit)
            .map { $0 }
    }

    /// Activities with NULL categoryId in the given day, grouped by app.
    static func unclassifiedApps(_ db: Database, day: Date, now: Date = Date()) throws -> [AppUsage] {
        let pool = try overlappingActivities(db, day: day, now: now).filter { $0.categoryId == nil }
        return aggregate(activities: pool, day: day, now: now)
            .sorted { $0.seconds > $1.seconds }
    }

    // MARK: - Helpers

    private static func overlappingActivities(_ db: Database, day: Date, now: Date) throws -> [Activity] {
        let (start, end) = day.dayRange
        return try Activity
            .filter(Activity.Columns.startTime < end)
            .filter(Activity.Columns.endTime == nil || Activity.Columns.endTime > start)
            .fetchAll(db)
    }

    private static func clippedDuration(_ activity: Activity, day: Date, now: Date) -> TimeInterval {
        let (start, end) = day.dayRange
        let clipStart = max(activity.startTime, start)
        let effectiveEnd = activity.endTime ?? now
        let clipEnd = min(effectiveEnd, end, now)
        return max(0, clipEnd.timeIntervalSince(clipStart))
    }

    private static func aggregate(activities: [Activity], day: Date, now: Date) -> [AppUsage] {
        struct Accumulator {
            var bundleId: String
            var appName: String
            var seconds: TimeInterval
            var categoryId: Int64?
        }
        var byBundle: [String: Accumulator] = [:]
        for activity in activities {
            let seconds = clippedDuration(activity, day: day, now: now)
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
