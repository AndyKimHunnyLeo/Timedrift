import Foundation
import GRDB
import AppKit
import UserNotifications

final class ReportScheduler {
    private let store: ReportStore
    private let generator: ReportGenerator
    private let dbPool: DatabasePool
    private let clock: () -> Date

    static let retentionDays = 365
    private var timer: Timer?

    init(store: ReportStore,
         generator: ReportGenerator,
         dbPool: DatabasePool,
         clock: @escaping () -> Date = Date.init) {
        self.store = store
        self.generator = generator
        self.dbPool = dbPool
        self.clock = clock
    }

    func backfillOnLaunch() async throws {
        let now = clock()
        let cal = Calendar.current
        let cutoff = now.addingTimeInterval(-Double(Self.retentionDays) * 86_400)

        var weekStart = cal.date(byAdding: .day, value: -7, to: now.weekRange.start)!
        while weekStart >= cutoff {
            if store.load(weekStart: weekStart) == nil {
                try await tryGenerate(weekStart: weekStart, now: now)
            }
            weekStart = cal.date(byAdding: .day, value: -7, to: weekStart)!
        }
    }

    private func tryGenerate(weekStart: Date, now: Date) async throws {
        guard weekStart.isReportReady(now: now) else { return }
        let generator = self.generator
        let payload: WeeklyReportPayload? = try await dbPool.read { db in
            try generator.generate(weekStart: weekStart, in: db, now: now)
        }
        guard let payload else { return }
        try store.save(payload, weekStart: weekStart, now: now)
        await postReportReadyNotificationIfEnabled(weekStart: weekStart)
    }

    private func postReportReadyNotificationIfEnabled(weekStart: Date) async {
        let enabled = await MainActor.run { AppSettings.shared.weeklyReportNotificationEnabled }
        guard enabled else { return }

        let center = UNUserNotificationCenter.current()
        let granted = (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
        guard granted else { return }

        let content = UNMutableNotificationContent()
        content.title = "Your weekly report is ready"
        let fmt = DateFormatter()
        fmt.dateFormat = "MMM d"
        let end = Calendar.current.date(byAdding: .day, value: 6, to: weekStart) ?? weekStart
        content.body = "Week of \(fmt.string(from: weekStart)) – \(fmt.string(from: end))"
        content.sound = .default

        let request = UNNotificationRequest(
            identifier: "weekly-report-\(weekStart.timeIntervalSince1970)",
            content: content,
            trigger: nil
        )
        try? await center.add(request)
    }

    @MainActor
    func startHourlyCheck() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 3600, repeats: true) { [weak self] _ in
            guard let self else { return }
            Task { try? await self.runOnce() }
        }
        NotificationCenter.default.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil, queue: .main
        ) { [weak self] _ in
            Task { try? await self?.runOnce() }
        }
    }

    func runOnce() async throws {
        let now = clock()
        let cal = Calendar.current
        let lastWeek = cal.date(byAdding: .day, value: -7, to: now.weekRange.start)!
        if store.load(weekStart: lastWeek) == nil {
            try await tryGenerate(weekStart: lastWeek, now: now)
        }
    }
}
