import SwiftUI
import AppKit

struct PermissionsView: View {
    @ObservedObject var permissions: PermissionsManager

    var body: some View {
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
                Text("3. Return here — tracking starts automatically.")
            }
            .padding(.top, 4)

            HStack {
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
            }

            HStack {
                Circle()
                    .fill(permissions.accessibility == .granted ? Color.green : Color.orange)
                    .frame(width: 10, height: 10)
                Text(permissions.accessibility == .granted ? "Granted" : "Not granted")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(24)
        .frame(width: 460)
    }
}
