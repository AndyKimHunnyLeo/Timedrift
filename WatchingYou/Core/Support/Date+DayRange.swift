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
}
