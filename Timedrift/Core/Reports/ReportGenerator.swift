import Foundation
import GRDB

final class ReportGenerator {
    func generate(weekStart: Date, in db: Database, now: Date = Date()) throws -> WeeklyReportPayload? {
        guard weekStart.isReportReady(now: now) else { return nil }

        let dataDays = try ReportQueries.dataDays(db, weekStart: weekStart)
        guard dataDays >= 3 else { return nil }

        let cal = Calendar.current
        let weekEnd = cal.date(byAdding: .day, value: 7, to: weekStart)!
        let prevStart = cal.date(byAdding: .day, value: -7, to: weekStart)!

        let work = try Category.filter(Category.Columns.key == "work").fetchOne(db)
        let play = try Category.filter(Category.Columns.key == "play").fetchOne(db)
        let neutral = try Category.filter(Category.Columns.key == "neutral").fetchOne(db)
        guard let workId = work?.id, let playId = play?.id, let neutralId = neutral?.id else {
            return nil
        }

        let totals = try ReportQueries.totals(db, from: weekStart, to: weekEnd,
                                              workId: workId, playId: playId, neutralId: neutralId)
        let prevTotals = try ReportQueries.totals(db, from: prevStart, to: weekStart,
                                                  workId: workId, playId: playId, neutralId: neutralId)
        let heat = try ReportQueries.heatmap(db, weekStart: weekStart)
        let apps = try ReportQueries.topApps(db, weekStart: weekStart, limit: 5)
        let sites = try ReportQueries.topSites(db, weekStart: weekStart, limit: 5)
        let deep = try ReportQueries.deepWorkSessions(db, weekStart: weekStart,
                                                      workCategoryId: workId)
        let frag = try ReportQueries.fragmentationRatio(db, weekStart: weekStart)
        let (newcomers, departed) = try ReportQueries.newcomersAndDeparted(db, weekStart: weekStart)

        return WeeklyReportPayload(totals: totals,
                                   previousTotals: prevTotals,
                                   heatmap: heat,
                                   topApps: apps,
                                   topSites: sites,
                                   deepWorkSessions: deep,
                                   fragmentationRatio: frag,
                                   newcomers: newcomers,
                                   departed: departed,
                                   dataDays: dataDays)
    }
}
