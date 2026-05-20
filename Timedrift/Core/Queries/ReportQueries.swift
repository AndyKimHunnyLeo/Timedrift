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
}
