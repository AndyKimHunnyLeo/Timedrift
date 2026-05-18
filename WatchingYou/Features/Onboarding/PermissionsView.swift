import SwiftUI
import AppKit

struct PermissionsView: View {
    @ObservedObject var permissions: PermissionsManager
    var onOpenDashboard: (() -> Void)? = nil

    var body: some View {
        Group {
            if permissions.accessibility == .granted {
                grantedView
            } else {
                deniedView
            }
        }
        .padding(24)
        .frame(width: 480)
    }

    // MARK: - Denied state

    private var deniedView: some View {
        VStack(alignment: .leading, spacing: 16) {
            Image(systemName: "lock.shield")
                .font(.system(size: 36))
                .foregroundStyle(.tint)

            Text("Watching You needs Accessibility access")
                .font(.title2)
                .bold()

            Text("This lets the app see which application is currently active and read its window title. Without it, tracking cannot run.")
                .foregroundStyle(.secondary)

            VStack(alignment: .leading, spacing: 8) {
                Text("How to enable")
                    .font(.headline)
                Text("1. Click **Open System Settings** below.")
                Text("2. Find **WatchingYou** in the list and toggle it ON.")
                Text("3. Return here — this window updates automatically.")
                Text("4. If the green check doesn't appear within 5 seconds, click **Quit & Restart**.")
                    .foregroundStyle(.secondary)
            }
            .padding(.top, 4)

            HStack(spacing: 8) {
                Button("Open System Settings") {
                    permissions.requestAccessibility()
                    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
                        NSWorkspace.shared.open(url)
                    }
                }
                .keyboardShortcut(.defaultAction)

                Button("Refresh status") {
                    permissions.refresh()
                }

                Spacer()

                Button("Quit & Restart") {
                    Self.relaunchApp()
                }
                .foregroundStyle(.secondary)
            }

            HStack {
                Circle()
                    .fill(Color.orange)
                    .frame(width: 10, height: 10)
                Text("Not granted")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - Granted state

    private var grantedView: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 36))
                    .foregroundStyle(.green)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Accessibility access granted")
                        .font(.title3)
                        .bold()
                    Text("Tracking will start within a few seconds.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }

            Text("If the dashboard still shows zero after a minute, click **Quit & Restart** below. macOS sometimes needs the app to be re-launched after the permission toggle.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 8) {
                Button("Open Dashboard") {
                    onOpenDashboard?()
                }
                .keyboardShortcut(.defaultAction)

                Button("Quit & Restart") {
                    Self.relaunchApp()
                }
                .foregroundStyle(.secondary)

                Spacer()
            }
        }
    }

    // MARK: - Relaunch

    static func relaunchApp() {
        let bundleURL = Bundle.main.bundleURL
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        task.arguments = ["-n", bundleURL.path]
        do {
            try task.run()
        } catch {
            NSLog("[WatchingYou] relaunch failed: \(error)")
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
            NSApp.terminate(nil)
        }
    }
}
