import SwiftUI
import AppKit
import Combine

@main
struct TimedriftApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var tracker = ActivityTracker.shared
    @StateObject private var menuBarReports = MenuBarReportsObserver()

    var body: some Scene {
        MenuBarExtra {
            MenuBarView(tracker: tracker, reportsObserver: menuBarReports)
        } label: {
            menuBarLabel
        }
        .menuBarExtraStyle(.window)

        Window("Dashboard", id: "dashboard") {
            DashboardView()
        }
        .defaultSize(width: 900, height: 600)

        Window("History", id: "history") {
            HistoryView()
        }
        .defaultSize(width: 900, height: 640)

        Window("Reports", id: "reports") {
            ReportArchiveView(vm: ReportArchiveViewModel(
                store: ReportStore(dbPool: DatabaseManager.shared.dbPool)))
        }
        .defaultSize(width: 900, height: 640)

        WindowGroup("Permissions", id: "permissions") {
            PermissionsView(permissions: tracker.permissions)
        }
        .defaultSize(width: 460, height: 360)

        Settings {
            SettingsView(tracker: tracker, settings: AppSettings.shared)
        }
    }

    @ViewBuilder
    private var menuBarLabel: some View {
        ZStack(alignment: .topTrailing) {
            baseMenuBarIcon
            if menuBarReports.unreadCount > 0 {
                Circle()
                    .fill(Color.accentColor)
                    .frame(width: 6, height: 6)
                    .offset(x: 2, y: -2)
            }
        }
    }

    @ViewBuilder
    private var baseMenuBarIcon: some View {
        switch tracker.status {
        case .running:
            Image("MenuBarIcon")
        case .stopped:
            Image("MenuBarIcon").opacity(0.45)
        case .pausedByUser, .pausedDeveloperMode:
            Image(systemName: "pause.circle.fill")
        case .pausedNoPermission, .error:
            Image(systemName: "exclamationmark.triangle.fill")
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var launchWindow: NSWindow?
    private var permissionsCancellable: AnyCancellable?
    private var reportScheduler: ReportScheduler?

    func applicationDidFinishLaunching(_ notification: Notification) {
        if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil {
            return
        }

        let tracker = ActivityTracker.shared
        tracker.start()

        let reportStore = ReportStore(dbPool: DatabaseManager.shared.dbPool)
        let scheduler = ReportScheduler(store: reportStore,
                                        generator: ReportGenerator(),
                                        dbPool: DatabaseManager.shared.dbPool)
        reportScheduler = scheduler
        scheduler.startHourlyCheck()
        Task { try? await scheduler.backfillOnLaunch() }

        let settings = AppSettings.shared

        if tracker.permissions.accessibility != .granted {
            presentPermissionsWindow(permissions: tracker.permissions)
            observePermissionGrant(permissions: tracker.permissions)
            return
        }

        guard !settings.hasShownWelcome else { return }
        presentWelcomeDashboard()
        settings.hasShownWelcome = true
    }

    private func presentPermissionsWindow(permissions: PermissionsManager) {
        let hosting = NSHostingController(rootView: PermissionsView(
            permissions: permissions,
            onOpenDashboard: { [weak self] in
                self?.transitionToDashboardFromPermissions()
            }
        ))
        let window = NSWindow(contentViewController: hosting)
        window.title = "Timedrift — Permission needed"
        window.styleMask = [.titled, .closable, .resizable]
        window.setContentSize(NSSize(width: 500, height: 420))
        window.center()
        window.isReleasedWhenClosed = false
        window.makeKeyAndOrderFront(nil)
        launchWindow = window
        NSApp.activate(ignoringOtherApps: true)
    }

    private func observePermissionGrant(permissions: PermissionsManager) {
        permissionsCancellable = permissions.$accessibility
            .receive(on: DispatchQueue.main)
            .removeDuplicates()
            .sink { [weak self] status in
                guard status == .granted else { return }
                NSApp.requestUserAttention(.informationalRequest)
                self?.launchWindow?.makeKeyAndOrderFront(nil)
                NSApp.activate(ignoringOtherApps: true)
            }
    }

    private func transitionToDashboardFromPermissions() {
        permissionsCancellable?.cancel()
        permissionsCancellable = nil
        launchWindow?.close()
        launchWindow = nil
        presentWelcomeDashboard()
        AppSettings.shared.hasShownWelcome = true
    }

    private func presentWelcomeDashboard() {
        let hosting = NSHostingController(rootView: WelcomeDashboardView(
            onClose: { [weak self] in
                self?.launchWindow?.close()
            }
        ))

        let window = NSWindow(contentViewController: hosting)
        window.title = "Timedrift"
        window.styleMask = [.titled, .closable, .resizable, .miniaturizable]
        window.setContentSize(NSSize(width: 920, height: 640))
        window.center()
        window.isReleasedWhenClosed = false
        window.makeKeyAndOrderFront(nil)
        launchWindow = window
        NSApp.activate(ignoringOtherApps: true)
    }
}
