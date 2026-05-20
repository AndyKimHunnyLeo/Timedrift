import XCTest
@testable import Timedrift

final class DateWeekRangeTests: XCTestCase {
    // These tests assert structural properties that hold regardless of
    // the system's firstWeekday (which differs between locales).

    func test_weekRange_isExactlySevenDaysWide() {
        let anyDate = Date(timeIntervalSince1970: 1_715_000_000) // 2024-05-06
        let (start, end) = anyDate.weekRange
        XCTAssertEqual(end.timeIntervalSince(start), 7 * 86_400, accuracy: 3600)
        // ±1h tolerance for DST weeks
    }

    func test_weekRange_startIsAtMidnightLocal() {
        let anyDate = Date(timeIntervalSince1970: 1_715_000_000)
        let (start, _) = anyDate.weekRange
        let comps = Calendar.current.dateComponents([.hour, .minute, .second], from: start)
        XCTAssertEqual(comps.hour, 0)
        XCTAssertEqual(comps.minute, 0)
        XCTAssertEqual(comps.second, 0)
    }

    func test_weekRange_startUsesFirstWeekdayOfCalendar() {
        let anyDate = Date(timeIntervalSince1970: 1_715_000_000)
        let (start, _) = anyDate.weekRange
        let weekday = Calendar.current.component(.weekday, from: start)
        XCTAssertEqual(weekday, Calendar.current.firstWeekday)
    }

    func test_isReportReady_falseBeforeFiveAMOnNextWeekStart() {
        let cal = Calendar.current
        let weekStart = Date(timeIntervalSince1970: 1_715_000_000).weekRange.start
        let nextWeekStart = cal.date(byAdding: .day, value: 7, to: weekStart)!
        let justBefore = cal.date(bySettingHour: 4, minute: 59, second: 0, of: nextWeekStart)!
        XCTAssertFalse(weekStart.isReportReady(now: justBefore))
    }

    func test_isReportReady_trueAtFiveAMOnNextWeekStart() {
        let cal = Calendar.current
        let weekStart = Date(timeIntervalSince1970: 1_715_000_000).weekRange.start
        let nextWeekStart = cal.date(byAdding: .day, value: 7, to: weekStart)!
        let justAt = cal.date(bySettingHour: 5, minute: 0, second: 0, of: nextWeekStart)!
        XCTAssertTrue(weekStart.isReportReady(now: justAt))
    }
}
