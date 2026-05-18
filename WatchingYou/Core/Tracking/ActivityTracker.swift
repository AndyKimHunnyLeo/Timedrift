import Foundation
import AppKit
import Combine
import GRDB

@MainActor
final class ActivityTracker: ObservableObject {
    static let shared: ActivityTracker = {
        let dbPool = DatabaseManager.shared.dbPool
        return ActivityTracker(
            dbPool: dbPool,
            appMonitor: AppMonitor(),
            windowMonitor: WindowMonitor(),
            idleDetector: IdleDetector(),
            permissions: PermissionsManager(),
            browserMonitor: BrowserMonitor(),
            visitRecorder: VisitRecorder(dbPool: dbPool)
        )
    }()

    enum Status: Equatable {
        case stopped
        case running
        case pausedByUser
        case pausedNoPermission
        case pausedDeveloperMode
        case error(String)
    }

    @Published private(set) var status: Status = .stopped
    @Published var isPaused: Bool = false {
        didSet { updateStatus() }
    }
    @Published var developerMode: Bool = false {
        didSet { updateStatus() }
    }

    let permissions: PermissionsManager

    private let dbPool: DatabasePool
    private let appMonitor: AppMonitoring
    private let windowMonitor: WindowMonitoring
    private let idleDetector: IdleDetecting
    private let recorder: SessionRecorder
    private let browserMonitor: BrowserMonitoring
    private let visitRecorder: VisitRecorder

    private var pollTimer: Timer?
    private var permissionTimer: Timer?
    private var notificationTokens: [NSObjectProtocol] = []
    private var permissionsCancellable: AnyCancellable?
    private var lastAccessibilityStatus: PermissionStatus = .denied
    private var lastBrowserActivityId: Int64?

    var pollingInterval: TimeInterval = 5.0
    var idleThreshold: TimeInterval = 180.0

    init(dbPool: DatabasePool,
         appMonitor: AppMonitoring,
         windowMonitor: WindowMonitoring,
         idleDetector: IdleDetecting,
         permissions: PermissionsManager,
         browserMonitor: BrowserMonitoring,
         visitRecorder: VisitRecorder) {
        self.dbPool = dbPool
        self.appMonitor = appMonitor
        self.windowMonitor = windowMonitor
        self.idleDetector = idleDetector
        self.permissions = permissions
        self.browserMonitor = browserMonitor
        self.visitRecorder = visitRecorder
        let engine = RuleEngine(dbPool: dbPool)
        self.recorder = SessionRecorder(
            dbPool: dbPool,
            classify: { bundleId, title in
                engine.classify(bundleId: bundleId, windowTitle: title)
            }
        )
    }

    func start() {
        guard pollTimer == nil else { return }

        let settings = AppSettings.shared
        pollingInterval = settings.pollingInterval
        idleThreshold = settings.idleThreshold
        developerMode = settings.developerMode

        do {
            try recorder.cleanupOrphaned()
        } catch {
            status = .error("Cleanup failed: \(error.localizedDescription)")
            return
        }

        subscribeToWorkspaceNotifications()
        schedulePolling()
        schedulePermissionCheck()
        observePermissionTransitions()
        updateStatus()
    }

    private func observePermissionTransitions() {
        lastAccessibilityStatus = permissions.accessibility
        permissionsCancellable = permissions.$accessibility
            .receive(on: DispatchQueue.main)
            .sink { [weak self] status in
                guard let self else { return }
                let previous = self.lastAccessibilityStatus
                self.lastAccessibilityStatus = status
                self.updateStatus()
                if previous != .granted, status == .granted {
                    self.tick()
                }
            }
    }

    func stop() {
        pollTimer?.invalidate()
        pollTimer = nil
        permissionTimer?.invalidate()
        permissionTimer = nil
        notificationTokens.forEach { NSWorkspace.shared.notificationCenter.removeObserver($0) }
        notificationTokens.removeAll()
        permissionsCancellable?.cancel()
        permissionsCancellable = nil
        try? visitRecorder.closeAllPending()
        try? recorder.closePending()
        lastBrowserActivityId = nil
        status = .stopped
    }

    // MARK: - Status

    private func updateStatus() {
        if pollTimer == nil { status = .stopped; return }
        if developerMode { status = .pausedDeveloperMode; return }
        if isPaused { status = .pausedByUser; return }
        if permissions.accessibility != .granted { status = .pausedNoPermission; return }
        status = .running
    }

    // MARK: - Polling

    private func schedulePolling() {
        let timer = Timer(timeInterval: pollingInterval, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
        RunLoop.main.add(timer, forMode: .common)
        pollTimer = timer
    }

    private func schedulePermissionCheck() {
        let timer = Timer(timeInterval: 2.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.permissions.pollAndUpdate()
                self?.updateStatus()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        permissionTimer = timer
    }

    func tick() {
        guard !developerMode, !isPaused else { return }
        guard permissions.accessibility == .granted else { return }

        if idleDetector.isIdle(threshold: idleThreshold) {
            closePendingBrowserVisit()
            try? recorder.closePending(isIdle: true)
            return
        }

        guard let app = appMonitor.currentApp() else { return }

        do {
            if try isExcluded(bundleId: app.bundleId) {
                closePendingBrowserVisit()
                try recorder.closePending()
                return
            }
        } catch {
            status = .error("Exclusion check failed: \(error.localizedDescription)")
            return
        }

        let title = windowMonitor.windowTitle(forPID: app.pid)

        let activityId: Int64?
        do {
            activityId = try recorder.record(app: app, windowTitle: title)
        } catch {
            status = .error("Record failed: \(error.localizedDescription)")
            return
        }

        recordBrowserTabIfApplicable(app: app, activityId: activityId)
    }

    private func recordBrowserTabIfApplicable(app: ActiveApp, activityId: Int64?) {
        guard let activityId else {
            closePendingBrowserVisit()
            return
        }
        guard let browser = KnownBrowser(bundleId: app.bundleId) else {
            closePendingBrowserVisit()
            return
        }
        guard permissions.automation == .granted else {
            closePendingBrowserVisit()
            return
        }

        if let tab = browserMonitor.currentTab(for: browser) {
            try? visitRecorder.record(activityId: activityId, tab: tab)
            lastBrowserActivityId = activityId
        } else {
            closePendingBrowserVisit()
        }
    }

    private func closePendingBrowserVisit() {
        if let lastId = lastBrowserActivityId {
            try? visitRecorder.closePending(activityId: lastId)
            lastBrowserActivityId = nil
        }
    }

    private func isExcluded(bundleId: String) throws -> Bool {
        try dbPool.read { db in
            try ExcludedApp
                .filter(ExcludedApp.Columns.bundleId == bundleId)
                .fetchCount(db) > 0
        }
    }

    // MARK: - Workspace notifications

    private func subscribeToWorkspaceNotifications() {
        let nc = NSWorkspace.shared.notificationCenter
        let names: [NSNotification.Name] = [
            NSWorkspace.willSleepNotification,
            NSWorkspace.screensDidSleepNotification,
            NSWorkspace.sessionDidResignActiveNotification,
        ]
        for name in names {
            let token = nc.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor [weak self] in
                    try? self?.visitRecorder.closeAllPending()
                    try? self?.recorder.closePending()
                    self?.lastBrowserActivityId = nil
                }
            }
            notificationTokens.append(token)
        }
        let wakeToken = nc.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { _ in /* next tick handles it */ }
        notificationTokens.append(wakeToken)
    }
}
