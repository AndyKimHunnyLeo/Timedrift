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

    /// Domains visited within `day` that have no enabled domain rule.
    /// These are the sites that fell back to the browser app's category
    /// (or neutral). Sorted by clipped seconds descending.
    static func unclassifiedDomains(_ db: Database, day: Date, now: Date = Date()) throws -> [DomainUsage] {
        let (start, end) = day.dayRange
        let visits = try WebsiteVisit
            .filter(WebsiteVisit.Columns.startTime < end)
            .filter(WebsiteVisit.Columns.endTime == nil || WebsiteVisit.Columns.endTime > start)
            .fetchAll(db)

        guard !visits.isEmpty else { return [] }

        let ruledDomains: Set<String> = Set(try Rule
            .filter(Rule.Columns.enabled == true)
            .filter(Rule.Columns.matchType == RuleMatchType.domain.rawValue)
            .fetchAll(db)
            .map { $0.pattern })

        var byDomain: [String: TimeInterval] = [:]
        for visit in visits {
            if ruledDomains.contains(visit.domain) { continue }
            let clipStart = max(visit.startTime, start)
            let effectiveEnd = visit.endTime ?? now
            let clipEnd = min(effectiveEnd, end, now)
            let seconds = max(0, clipEnd.timeIntervalSince(clipStart))
            guard seconds > 0 else { continue }
            byDomain[visit.domain, default: 0] += seconds
        }

        return byDomain
            .map { DomainUsage(domain: $0.key, seconds: $0.value, categoryId: nil) }
            .sorted { $0.seconds > $1.seconds }
    }

    /// All apps ever seen with total seconds across all time. categoryId is taken
    /// from the most-recent activity for each bundleId. Sorted by seconds desc.
    static func allApps(_ db: Database, now: Date = Date()) throws -> [AppUsage] {
        let activities = try Activity
            .order(Activity.Columns.startTime)
            .fetchAll(db)
        struct Acc {
            var bundleId: String
            var appName: String
            var seconds: TimeInterval
            var categoryId: Int64?
            var latestStart: Date
        }
        var byBundle: [String: Acc] = [:]
        for activity in activities {
            let effectiveEnd = activity.endTime ?? now
            let seconds = max(0, effectiveEnd.timeIntervalSince(activity.startTime))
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
                byBundle[activity.bundleId] = Acc(
                    bundleId: activity.bundleId,
                    appName: activity.appName,
                    seconds: seconds,
                    categoryId: activity.categoryId,
                    latestStart: activity.startTime
                )
            }
        }
        return byBundle.values
            .map { AppUsage(bundleId: $0.bundleId, appName: $0.appName, seconds: $0.seconds, categoryId: $0.categoryId) }
            .sorted { $0.seconds > $1.seconds }
    }

    /// All domains ever seen with total seconds across all time. categoryId is
    /// taken from the active domain rule (if any), falling back to the most-recent
    /// parent activity's category. Sorted by seconds desc.
    static func allDomains(_ db: Database, now: Date = Date()) throws -> [DomainUsage] {
        let visits = try WebsiteVisit
            .order(WebsiteVisit.Columns.startTime)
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

        let domainRules = try Rule
            .filter(Rule.Columns.enabled == true)
            .filter(Rule.Columns.matchType == RuleMatchType.domain.rawValue)
            .order(Rule.Columns.priority)
            .fetchAll(db)
        var ruleCategoryByDomain: [String: Int64] = [:]
        for rule in domainRules where ruleCategoryByDomain[rule.pattern] == nil {
            ruleCategoryByDomain[rule.pattern] = rule.categoryId
        }

        struct Acc {
            var seconds: TimeInterval
            var fallbackCategoryId: Int64?
            var latestStart: Date
        }
        var byDomain: [String: Acc] = [:]
        for visit in visits {
            let effectiveEnd = visit.endTime ?? now
            let seconds = max(0, effectiveEnd.timeIntervalSince(visit.startTime))
            guard seconds > 0 else { continue }
            let parentCategory = categoryByActivity[visit.activityId] ?? nil
            if var existing = byDomain[visit.domain] {
                existing.seconds += seconds
                if visit.startTime >= existing.latestStart {
                    existing.latestStart = visit.startTime
                    existing.fallbackCategoryId = parentCategory
                }
                byDomain[visit.domain] = existing
            } else {
                byDomain[visit.domain] = Acc(
                    seconds: seconds,
                    fallbackCategoryId: parentCategory,
                    latestStart: visit.startTime
                )
            }
        }
        return byDomain
            .map { domain, acc -> DomainUsage in
                let category = ruleCategoryByDomain[domain] ?? acc.fallbackCategoryId
                return DomainUsage(domain: domain, seconds: acc.seconds, categoryId: category)
            }
            .sorted { $0.seconds > $1.seconds }
    }

    /// All apps that contributed to `categoryId` on the given `day`, sorted by seconds desc.
    /// Unlike topApps, NO limit — this is for the drill-down panel showing why the total is what it is.
    static func appsForCategory(_ db: Database, day: Date, categoryId: Int64, now: Date = Date()) throws -> [AppUsage] {
        let acts = try overlappingActivities(db, day: day, now: now)
            .filter { $0.categoryId == categoryId }
        return aggregate(activities: acts, day: day, now: now)
            .sorted { $0.seconds > $1.seconds }
    }

    /// All domains that contributed to `categoryId` on the given `day`.
    /// A domain inherits its category from the parent activity (most-recent wins).
    static func domainsForCategory(_ db: Database, day: Date, categoryId: Int64, now: Date = Date()) throws -> [DomainUsage] {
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
            let parentCategory = categoryByActivity[visit.activityId] ?? nil
            guard parentCategory == categoryId else { continue }
            let clipStart = max(visit.startTime, start)
            let effectiveEnd = visit.endTime ?? now
            let clipEnd = min(effectiveEnd, end, now)
            let seconds = max(0, clipEnd.timeIntervalSince(clipStart))
            guard seconds > 0 else { continue }
            byDomain[visit.domain, default: Acc(seconds: 0, categoryId: categoryId)].seconds += seconds
        }

        return byDomain
            .map { DomainUsage(domain: $0.key, seconds: $0.value.seconds, categoryId: $0.value.categoryId) }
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
