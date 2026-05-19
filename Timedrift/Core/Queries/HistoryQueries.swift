import Foundation
import GRDB

struct RangeSummary: Equatable {
    var byCategory: [Int64: TimeInterval] = [:]
    var totalSeconds: TimeInterval { byCategory.values.reduce(0, +) }
    static let empty = RangeSummary()
}

enum HistoryRange: Equatable {
    case last7Days
    case last30Days
    case last90Days
    case custom(start: Date, end: Date)

    /// Resolves the half-open interval [start, end) used by all history queries,
    /// anchored to the current calendar's start-of-day boundaries.
    func resolve(now: Date = Date(), calendar: Calendar = .current) -> DateInterval {
        switch self {
        case .last7Days:  return Self.trailingDays(7,  now: now, calendar: calendar)
        case .last30Days: return Self.trailingDays(30, now: now, calendar: calendar)
        case .last90Days: return Self.trailingDays(90, now: now, calendar: calendar)
        case .custom(let s, let e):
            let start = calendar.startOfDay(for: min(s, e))
            let endDay = calendar.startOfDay(for: max(s, e))
            let end = calendar.date(byAdding: .day, value: 1, to: endDay)!
            return DateInterval(start: start, end: end)
        }
    }

    private static func trailingDays(_ days: Int, now: Date, calendar: Calendar) -> DateInterval {
        let endOfToday = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now))!
        let start = calendar.date(byAdding: .day, value: -days + 1, to: calendar.startOfDay(for: now))!
        return DateInterval(start: start, end: endOfToday)
    }
}

enum HistoryQueries {
    /// Returns total seconds per categoryId across the supplied range,
    /// clipping each activity to the range bounds and `now`.
    static func rangeSummary(_ db: Database,
                             range: DateInterval,
                             now: Date = Date()) throws -> RangeSummary {
        var summary = RangeSummary()
        for activity in try overlappingActivities(db, range: range) {
            let seconds = clipped(activity, range: range, now: now)
            guard seconds > 0, let categoryId = activity.categoryId else { continue }
            summary.byCategory[categoryId, default: 0] += seconds
        }
        return summary
    }

    /// Top `limit` apps by clipped seconds across the supplied range.
    /// Each app's `categoryId` comes from the most-recent activity in the range.
    static func rangeTopApps(_ db: Database,
                             range: DateInterval,
                             limit: Int,
                             now: Date = Date()) throws -> [AppUsage] {
        let activities = try overlappingActivities(db, range: range)
        return aggregateApps(activities, range: range, now: now)
            .sorted { $0.seconds > $1.seconds }
            .prefix(limit)
            .map { $0 }
    }

    /// Top `limit` apps per category in the supplied range.
    /// Returns `[categoryId: [AppUsage]]`. Apps with `nil` categoryId are dropped.
    static func rangeTopAppsPerCategory(_ db: Database,
                                        range: DateInterval,
                                        limit: Int,
                                        now: Date = Date()) throws -> [Int64: [AppUsage]] {
        let activities = try overlappingActivities(db, range: range)

        struct Acc {
            var bundleId: String
            var appName: String
            var seconds: TimeInterval
            var latestStart: Date
        }
        var byCatBundle: [Int64: [String: Acc]] = [:]

        for activity in activities {
            guard let categoryId = activity.categoryId else { continue }
            let seconds = clipped(activity, range: range, now: now)
            guard seconds > 0 else { continue }
            var bucket = byCatBundle[categoryId] ?? [:]
            if var existing = bucket[activity.bundleId] {
                existing.seconds += seconds
                if activity.startTime >= existing.latestStart {
                    existing.latestStart = activity.startTime
                    existing.appName = activity.appName
                }
                bucket[activity.bundleId] = existing
            } else {
                bucket[activity.bundleId] = Acc(bundleId: activity.bundleId,
                                                appName: activity.appName,
                                                seconds: seconds,
                                                latestStart: activity.startTime)
            }
            byCatBundle[categoryId] = bucket
        }

        var result: [Int64: [AppUsage]] = [:]
        for (categoryId, bucket) in byCatBundle {
            result[categoryId] = bucket.values
                .map { AppUsage(bundleId: $0.bundleId,
                                appName: $0.appName,
                                seconds: $0.seconds,
                                categoryId: categoryId) }
                .sorted { $0.seconds > $1.seconds }
                .prefix(limit)
                .map { $0 }
        }
        return result
    }

    // MARK: - Helpers

    private static func overlappingActivities(_ db: Database, range: DateInterval) throws -> [Activity] {
        try Activity
            .filter(Activity.Columns.startTime < range.end)
            .filter(Activity.Columns.endTime == nil || Activity.Columns.endTime > range.start)
            .fetchAll(db)
    }

    private static func clipped(_ activity: Activity, range: DateInterval, now: Date) -> TimeInterval {
        let clipStart = max(activity.startTime, range.start)
        let effectiveEnd = activity.endTime ?? now
        let clipEnd = min(effectiveEnd, range.end, now)
        return max(0, clipEnd.timeIntervalSince(clipStart))
    }

    private static func aggregateApps(_ activities: [Activity],
                                      range: DateInterval,
                                      now: Date) -> [AppUsage] {
        struct Acc {
            var bundleId: String
            var appName: String
            var seconds: TimeInterval
            var categoryId: Int64?
            var latestStart: Date
        }
        var byBundle: [String: Acc] = [:]
        for activity in activities {
            let seconds = clipped(activity, range: range, now: now)
            guard seconds > 0 else { continue }
            if var existing = byBundle[activity.bundleId] {
                existing.seconds += seconds
                if activity.startTime >= existing.latestStart {
                    existing.latestStart = activity.startTime
                    existing.categoryId = activity.categoryId
                    existing.appName = activity.appName
                }
                byBundle[activity.bundleId] = existing
            } else {
                byBundle[activity.bundleId] = Acc(bundleId: activity.bundleId,
                                                  appName: activity.appName,
                                                  seconds: seconds,
                                                  categoryId: activity.categoryId,
                                                  latestStart: activity.startTime)
            }
        }
        return byBundle.values.map {
            AppUsage(bundleId: $0.bundleId,
                     appName: $0.appName,
                     seconds: $0.seconds,
                     categoryId: $0.categoryId)
        }
    }
}
