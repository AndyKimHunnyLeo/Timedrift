import Foundation

extension Date {
    /// Returns the half-open interval [startOfDay, startOfDay + 1 day) for this date
    /// in the current calendar.
    var dayRange: (start: Date, end: Date) {
        let cal = Calendar.current
        let start = cal.startOfDay(for: self)
        let end = cal.date(byAdding: .day, value: 1, to: start)!
        return (start, end)
    }

    /// Returns [weekStart, weekStart + 7 days) using Calendar.current
    /// (respects firstWeekday and timeZone).
    var weekRange: (start: Date, end: Date) {
        let cal = Calendar.current
        let comps = cal.dateComponents([.yearForWeekOfYear, .weekOfYear], from: self)
        let start = cal.date(from: comps)!
        let end = cal.date(byAdding: .day, value: 7, to: start)!
        return (start, end)
    }

    /// True if `now` is at or past 05:00 local on the start day of the week
    /// immediately AFTER the week containing `self`.
    func isReportReady(now: Date = Date()) -> Bool {
        let cal = Calendar.current
        let nextWeekStart = cal.date(byAdding: .day, value: 7, to: weekRange.start)!
        let readyAt = cal.date(bySettingHour: 5, minute: 0, second: 0, of: nextWeekStart)!
        return now >= readyAt
    }
}
