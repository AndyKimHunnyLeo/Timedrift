import Foundation
import GRDB

// MARK: - Payload types (all Codable for JSON round-trip)

struct CategoryTotals: Codable, Equatable {
    var workSeconds: Int
    var playSeconds: Int
    var neutralSeconds: Int
    var totalSeconds: Int { workSeconds + playSeconds + neutralSeconds }
    static let zero = CategoryTotals(workSeconds: 0, playSeconds: 0, neutralSeconds: 0)
}

struct HeatmapCell: Codable, Equatable {
    let dayIndex: Int        // 0 = firstWeekday
    let hour: Int            // 0–23
    let totalSeconds: Int
    let dominantCategoryId: Int64?
}

enum RankChange: Codable, Equatable {
    case new
    case out
    case up(Int)
    case down(Int)
    case same
}

struct RankedItem: Codable, Equatable, Identifiable {
    let identifier: String
    let displayName: String
    let categoryId: Int64?
    let totalSeconds: Int
    let rankChange: RankChange
    var id: String { identifier }
}

struct DeepWorkSession: Codable, Equatable, Identifiable {
    let startTime: Date
    let endTime: Date
    let bundleId: String
    let appName: String
    var durationSeconds: Int { Int(endTime.timeIntervalSince(startTime)) }
    var id: String { "\(bundleId)-\(startTime.timeIntervalSince1970)" }
}

enum ReportEntity: Codable, Equatable, Identifiable {
    case app(bundleId: String, appName: String)
    case site(domain: String)
    var id: String {
        switch self {
        case .app(let b, _): return "app:\(b)"
        case .site(let d): return "site:\(d)"
        }
    }
}

struct WeeklyReportPayload: Codable, Equatable {
    let totals: CategoryTotals
    let previousTotals: CategoryTotals
    let heatmap: [[HeatmapCell]]
    let topApps: [RankedItem]
    let topSites: [RankedItem]
    let deepWorkSessions: [DeepWorkSession]
    let fragmentationRatio: Double
    let newcomers: [ReportEntity]
    let departed: [ReportEntity]
    let dataDays: Int
}

// MARK: - Queries

enum ReportQueries {
    static func totals(_ db: Database,
                       from start: Date,
                       to end: Date,
                       workId: Int64,
                       playId: Int64,
                       neutralId: Int64) throws -> CategoryTotals {
        let acts = try Activity
            .filter(Activity.Columns.isIdle == false)
            .filter(Activity.Columns.startTime < end)
            .filter(Activity.Columns.endTime == nil || Activity.Columns.endTime > start)
            .fetchAll(db)

        var work = 0.0, play = 0.0, neutral = 0.0
        for a in acts {
            let clipStart = max(a.startTime, start)
            let clipEnd = min(a.endTime ?? end, end)
            let seconds = max(0, clipEnd.timeIntervalSince(clipStart))
            switch a.categoryId {
            case workId: work += seconds
            case playId: play += seconds
            case neutralId: neutral += seconds
            default: break
            }
        }
        return CategoryTotals(workSeconds: Int(work),
                              playSeconds: Int(play),
                              neutralSeconds: Int(neutral))
    }

    static func topApps(_ db: Database, weekStart: Date, limit: Int) throws -> [RankedItem] {
        let cal = Calendar.current
        let weekEnd = cal.date(byAdding: .day, value: 7, to: weekStart)!
        let prevStart = cal.date(byAdding: .day, value: -7, to: weekStart)!

        let this = try appAggregates(db, from: weekStart, to: weekEnd)
        let prev = try appAggregates(db, from: prevStart, to: weekStart)
        return rankedItems(current: this, previous: prev, limit: limit)
    }

    static func topSites(_ db: Database, weekStart: Date, limit: Int) throws -> [RankedItem] {
        let cal = Calendar.current
        let weekEnd = cal.date(byAdding: .day, value: 7, to: weekStart)!
        let prevStart = cal.date(byAdding: .day, value: -7, to: weekStart)!

        let this = try domainAggregates(db, from: weekStart, to: weekEnd)
        let prev = try domainAggregates(db, from: prevStart, to: weekStart)
        return rankedItems(current: this, previous: prev, limit: limit)
    }

    static func heatmap(_ db: Database, weekStart: Date) throws -> [[HeatmapCell]] {
        let cal = Calendar.current
        let weekEnd = cal.date(byAdding: .day, value: 7, to: weekStart)!
        let acts = try Activity
            .filter(Activity.Columns.isIdle == false)
            .filter(Activity.Columns.startTime < weekEnd)
            .filter(Activity.Columns.endTime == nil || Activity.Columns.endTime > weekStart)
            .fetchAll(db)

        var totals = Array(repeating: Array(repeating: 0.0, count: 24), count: 7)
        var dominant = Array(repeating: Array(repeating: [Int64: Double](), count: 24), count: 7)

        for a in acts {
            let actStart = max(a.startTime, weekStart)
            let actEnd = min(a.endTime ?? weekEnd, weekEnd)
            guard actEnd > actStart else { continue }

            var cursor = actStart
            while cursor < actEnd {
                let hourStart = cal.date(bySettingHour: cal.component(.hour, from: cursor),
                                         minute: 0, second: 0, of: cursor)!
                let nextHour = cal.date(byAdding: .hour, value: 1, to: hourStart)!
                let cellEnd = min(nextHour, actEnd)
                let seconds = cellEnd.timeIntervalSince(cursor)

                let dayIndex = cal.dateComponents([.day], from: weekStart, to: hourStart).day ?? 0
                let hour = cal.component(.hour, from: hourStart)
                guard dayIndex >= 0, dayIndex < 7, hour >= 0, hour < 24 else {
                    cursor = cellEnd
                    continue
                }
                totals[dayIndex][hour] += seconds
                if let cat = a.categoryId {
                    dominant[dayIndex][hour][cat, default: 0] += seconds
                }
                cursor = cellEnd
            }
        }

        var grid: [[HeatmapCell]] = []
        for day in 0..<7 {
            var row: [HeatmapCell] = []
            for hour in 0..<24 {
                let total = Int(totals[day][hour])
                let dom = dominant[day][hour].max(by: { $0.value < $1.value })?.key
                row.append(HeatmapCell(dayIndex: day, hour: hour,
                                       totalSeconds: total,
                                       dominantCategoryId: dom))
            }
            grid.append(row)
        }
        return grid
    }

    static func deepWorkSessions(_ db: Database,
                                 weekStart: Date,
                                 workCategoryId: Int64,
                                 minSeconds: Int = 1800) throws -> [DeepWorkSession] {
        let cal = Calendar.current
        let weekEnd = cal.date(byAdding: .day, value: 7, to: weekStart)!
        let acts = try Activity
            .filter(Activity.Columns.isIdle == false)
            .filter(Activity.Columns.startTime < weekEnd)
            .filter(Activity.Columns.endTime == nil || Activity.Columns.endTime > weekStart)
            .order(Activity.Columns.startTime)
            .fetchAll(db)

        var sessions: [DeepWorkSession] = []
        var run: (bundleId: String, appName: String, start: Date, end: Date)?

        for a in acts {
            let clipStart = max(a.startTime, weekStart)
            let clipEnd = min(a.endTime ?? weekEnd, weekEnd)
            guard clipEnd > clipStart else { continue }

            let isWork = a.categoryId == workCategoryId && !a.isIdle

            if isWork, var current = run, current.bundleId == a.bundleId, clipStart <= current.end {
                current.end = max(current.end, clipEnd)
                run = current
            } else {
                if let current = run, current.end.timeIntervalSince(current.start) >= Double(minSeconds) {
                    sessions.append(DeepWorkSession(startTime: current.start,
                                                    endTime: current.end,
                                                    bundleId: current.bundleId,
                                                    appName: current.appName))
                }
                run = isWork ? (a.bundleId, a.appName, clipStart, clipEnd) : nil
            }
        }
        if let current = run, current.end.timeIntervalSince(current.start) >= Double(minSeconds) {
            sessions.append(DeepWorkSession(startTime: current.start,
                                            endTime: current.end,
                                            bundleId: current.bundleId,
                                            appName: current.appName))
        }
        return sessions
    }

    static func fragmentationRatio(_ db: Database,
                                   weekStart: Date,
                                   subSeconds: Int = 300) throws -> Double {
        let cal = Calendar.current
        let weekEnd = cal.date(byAdding: .day, value: 7, to: weekStart)!
        let acts = try Activity
            .filter(Activity.Columns.isIdle == false)
            .filter(Activity.Columns.startTime < weekEnd)
            .filter(Activity.Columns.endTime == nil || Activity.Columns.endTime > weekStart)
            .fetchAll(db)

        var totalSeconds = 0.0
        var fragmentSeconds = 0.0
        for a in acts {
            let s = max(0, min(a.endTime ?? weekEnd, weekEnd).timeIntervalSince(max(a.startTime, weekStart)))
            guard s > 0 else { continue }
            totalSeconds += s
            if s < Double(subSeconds) { fragmentSeconds += s }
        }
        return totalSeconds == 0 ? 0 : fragmentSeconds / totalSeconds
    }

    static func dataDays(_ db: Database, weekStart: Date) throws -> Int {
        let cal = Calendar.current
        let weekEnd = cal.date(byAdding: .day, value: 7, to: weekStart)!
        let acts = try Activity
            .filter(Activity.Columns.isIdle == false)
            .filter(Activity.Columns.startTime < weekEnd)
            .filter(Activity.Columns.endTime == nil || Activity.Columns.endTime > weekStart)
            .fetchAll(db)

        var days = Set<Int>()
        for a in acts {
            let s = max(a.startTime, weekStart)
            let dayIndex = cal.dateComponents([.day], from: weekStart, to: s).day ?? 0
            if dayIndex >= 0 && dayIndex < 7 { days.insert(dayIndex) }
        }
        return days.count
    }

    static func newcomersAndDeparted(_ db: Database, weekStart: Date)
        throws -> (newcomers: [ReportEntity], departed: [ReportEntity])
    {
        let cal = Calendar.current
        let weekEnd = cal.date(byAdding: .day, value: 7, to: weekStart)!
        let prevStart = cal.date(byAdding: .day, value: -7, to: weekStart)!

        let thisApps = try appsAndDomains(db, from: weekStart, to: weekEnd)
        let prevApps = try appsAndDomains(db, from: prevStart, to: weekStart)

        let thisIds = Set(thisApps.map(\.id))
        let prevIds = Set(prevApps.map(\.id))

        let newIds = thisIds.subtracting(prevIds)
        let outIds = prevIds.subtracting(thisIds)

        let newcomers = thisApps.filter { newIds.contains($0.id) }
        let departed = prevApps.filter { outIds.contains($0.id) }
        return (newcomers, departed)
    }

    static func hourBreakdown(_ db: Database,
                              weekStart: Date,
                              dayIndex: Int,
                              hour: Int,
                              limit: Int = 2) throws -> [RankedItem] {
        let cal = Calendar.current
        guard let dayStart = cal.date(byAdding: .day, value: dayIndex, to: weekStart),
              let hourStart = cal.date(bySettingHour: hour, minute: 0, second: 0, of: dayStart) else {
            return []
        }
        let hourEnd = cal.date(byAdding: .hour, value: 1, to: hourStart)!
        let aggs = try appAggregates(db, from: hourStart, to: hourEnd)
        return rankedItems(current: aggs, previous: [], limit: limit)
    }

    // MARK: - Private helpers

    private static func appsAndDomains(_ db: Database, from start: Date, to end: Date) throws -> [ReportEntity] {
        let acts = try Activity
            .filter(Activity.Columns.isIdle == false)
            .filter(Activity.Columns.startTime < end)
            .filter(Activity.Columns.endTime == nil || Activity.Columns.endTime > start)
            .fetchAll(db)
        var appsBy: [String: String] = [:]
        for a in acts { appsBy[a.bundleId] = a.appName }

        let visits = try WebsiteVisit
            .filter(WebsiteVisit.Columns.startTime < end)
            .filter(WebsiteVisit.Columns.endTime == nil || WebsiteVisit.Columns.endTime > start)
            .fetchAll(db)
        var domains = Set<String>()
        for v in visits { domains.insert(v.domain) }

        let appEntities = appsBy.map { ReportEntity.app(bundleId: $0.key, appName: $0.value) }
        let siteEntities = domains.map { ReportEntity.site(domain: $0) }
        return appEntities + siteEntities
    }

    private struct Aggregate {
        let identifier: String
        let displayName: String
        let categoryId: Int64?
        let seconds: Double
    }

    private static func appAggregates(_ db: Database, from start: Date, to end: Date) throws -> [Aggregate] {
        let acts = try Activity
            .filter(Activity.Columns.isIdle == false)
            .filter(Activity.Columns.startTime < end)
            .filter(Activity.Columns.endTime == nil || Activity.Columns.endTime > start)
            .fetchAll(db)
        struct Acc { var name: String; var seconds: Double; var cat: Int64? }
        var by: [String: Acc] = [:]
        for a in acts {
            let s = max(0, min(a.endTime ?? end, end).timeIntervalSince(max(a.startTime, start)))
            guard s > 0 else { continue }
            if var x = by[a.bundleId] {
                x.seconds += s
                if x.cat == nil { x.cat = a.categoryId }
                by[a.bundleId] = x
            } else {
                by[a.bundleId] = Acc(name: a.appName, seconds: s, cat: a.categoryId)
            }
        }
        return by.map { Aggregate(identifier: $0.key, displayName: $0.value.name,
                                  categoryId: $0.value.cat, seconds: $0.value.seconds) }
    }

    private static func domainAggregates(_ db: Database, from start: Date, to end: Date) throws -> [Aggregate] {
        let visits = try WebsiteVisit
            .filter(WebsiteVisit.Columns.startTime < end)
            .filter(WebsiteVisit.Columns.endTime == nil || WebsiteVisit.Columns.endTime > start)
            .fetchAll(db)
        var by: [String: Double] = [:]
        for v in visits {
            let s = max(0, min(v.endTime ?? end, end).timeIntervalSince(max(v.startTime, start)))
            guard s > 0 else { continue }
            by[v.domain, default: 0] += s
        }
        return by.map { Aggregate(identifier: $0.key, displayName: $0.key,
                                  categoryId: nil, seconds: $0.value) }
    }

    private static func rankedItems(current: [Aggregate],
                                    previous: [Aggregate],
                                    limit: Int) -> [RankedItem] {
        let sortedNow = current.sorted {
            if $0.seconds != $1.seconds { return $0.seconds > $1.seconds }
            return $0.identifier < $1.identifier
        }
        let sortedPrev = previous.sorted {
            if $0.seconds != $1.seconds { return $0.seconds > $1.seconds }
            return $0.identifier < $1.identifier
        }
        let prevRank: [String: Int] = Dictionary(uniqueKeysWithValues:
            sortedPrev.enumerated().map { ($1.identifier, $0) })

        return sortedNow.prefix(limit).enumerated().map { idx, agg in
            let change: RankChange
            if let p = prevRank[agg.identifier] {
                if p == idx { change = .same }
                else if p > idx { change = .up(p - idx) }
                else { change = .down(idx - p) }
            } else {
                change = .new
            }
            return RankedItem(identifier: agg.identifier,
                              displayName: agg.displayName,
                              categoryId: agg.categoryId,
                              totalSeconds: Int(agg.seconds),
                              rankChange: change)
        }
    }
}
