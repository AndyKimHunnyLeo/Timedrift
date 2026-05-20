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
}
