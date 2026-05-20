import Foundation
import Combine
import GRDB

enum ReportEmptyReason: Equatable {
    case currentWeekNotReady(readyAt: Date)
    case insufficientData
}

@MainActor
final class WeeklyReportViewModel: ObservableObject {
    @Published private(set) var report: WeeklyReport?
    @Published private(set) var emptyReason: ReportEmptyReason?
    @Published private(set) var weekStart: Date

    private let store: ReportStore

    init(store: ReportStore, weekStart: Date = Date().weekRange.start) {
        self.store = store
        self.weekStart = weekStart
        reload()
    }

    func reload(now: Date = Date()) {
        if let r = store.load(weekStart: weekStart) {
            report = r
            emptyReason = nil
        } else {
            report = nil
            if !weekStart.isReportReady(now: now) {
                let cal = Calendar.current
                let nextStart = cal.date(byAdding: .day, value: 7, to: weekStart)!
                let readyAt = cal.date(bySettingHour: 5, minute: 0, second: 0, of: nextStart)!
                emptyReason = .currentWeekNotReady(readyAt: readyAt)
            } else {
                emptyReason = .insufficientData
            }
        }
    }

    func onAppear() {
        if let r = report, r.isUnread {
            try? store.markRead(weekStart: weekStart)
            reload()
        }
    }

    func goPrevious() {
        weekStart = Calendar.current.date(byAdding: .day, value: -7, to: weekStart)!
        reload()
    }

    func goNext() {
        let candidate = Calendar.current.date(byAdding: .day, value: 7, to: weekStart)!
        let currentWeek = Date().weekRange.start
        guard candidate <= currentWeek else { return }
        weekStart = candidate
        reload()
    }

    func goCurrent() {
        weekStart = Date().weekRange.start
        reload()
    }
}
