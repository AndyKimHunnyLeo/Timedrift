import SwiftUI
import AppKit

@main
struct WatchingYouApp: App {
    @StateObject private var tracker = ActivityTracker.shared

    var body: some Scene {
        MenuBarExtra("Watching You", systemImage: menuBarSymbol) {
            MinimalMenuBarView(tracker: tracker)
        }
        .menuBarExtraStyle(.window)

        WindowGroup("Permissions", id: "permissions") {
            PermissionsView(permissions: tracker.permissions)
        }
        .defaultSize(width: 460, height: 360)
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

struct MinimalMenuBarView: View {
    @ObservedObject var tracker: ActivityTracker
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Watching You").font(.headline)
                Spacer()
                Text(statusLabel).font(.caption).foregroundStyle(.secondary)
            }
            Divider()

            if tracker.permissions.accessibility != .granted {
                Button("Grant Accessibility Permission") {
                    openWindow(id: "permissions")
                }
            } else {
                Button(tracker.isPaused ? "Resume Tracking" : "Pause Tracking") {
                    tracker.isPaused.toggle()
                }
            }

            Button("Quit") { NSApplication.shared.terminate(nil) }
                .keyboardShortcut("q")
        }
        .padding(12)
        .frame(width: 240)
        .onAppear { tracker.start() }
    }

    private var statusLabel: String {
        switch tracker.status {
        case .running: return "Tracking"
        case .pausedByUser: return "Paused"
        case .pausedDeveloperMode: return "Dev mode"
        case .pausedNoPermission: return "Needs permission"
        case .stopped: return "Stopped"
        case .error(let msg): return "Error: \(msg)"
        }
    }
}
