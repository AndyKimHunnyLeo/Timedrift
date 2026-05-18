import SwiftUI
import AppKit

@main
struct WatchingYouApp: App {
    @StateObject private var tracker = ActivityTracker.shared

    var body: some Scene {
        MenuBarExtra("Watching You", systemImage: menuBarSymbol) {
            MenuBarView(tracker: tracker)
        }
        .menuBarExtraStyle(.window)

        Window("Dashboard", id: "dashboard") {
            DashboardView()
        }
        .defaultSize(width: 900, height: 600)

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
