import SwiftUI
import AppKit
import Combine

@main
struct TimedriftApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var tracker = ActivityTracker.shared

    var body: some Scene {
        MenuBarExtra("Timedrift", systemImage: menuBarSymbol) {
            MenuBarView(tracker: tracker)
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

        WindowGroup("Permissions", id: "permissions") {
            PermissionsView(permissions: tracker.permissions)
        }
        .defaultSize(width: 460, height: 360)

        Settings {
            SettingsView(tracker: tracker, settings: AppSettings.shared)
        }
    }

    private var menuBarSymbol: String {
        switch tracker.status {
        case .running: return "clock.fill"
        case .pausedByUser, .pausedDeveloperMode: return "pause.circle.fill"
        case .pausedNoPermission: return "exclamationmark.triangle.fill"
        case .error: return "exclamationmark.triangle.fill"
        case .stopped: return "clock"
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var launchWindow: NSWindow?
    private var permissionsCancellable: AnyCancellable?

    func applicationDidFinishLaunching(_ notification: Notification) {
        if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil {
            return
        }

        let tracker = ActivityTracker.shared
        tracker.start()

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
