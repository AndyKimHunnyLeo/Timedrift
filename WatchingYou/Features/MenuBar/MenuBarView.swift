import SwiftUI
import AppKit

struct MenuBarView: View {
    @ObservedObject var tracker: ActivityTracker
    @StateObject private var viewModel = MenuBarViewModel()
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            statusRow
            Divider()
            todayBlock
            Divider()
            actions
        }
        .padding(12)
        .frame(width: 260)
        .onAppear { tracker.start() }
    }

    private var statusRow: some View {
        HStack {
            Circle().fill(statusColor).frame(width: 8, height: 8)
            Text(statusText).font(.subheadline)
            Spacer()
            if tracker.permissions.accessibility == .granted {
                Button {
                    tracker.isPaused.toggle()
                } label: {
                    Image(systemName: tracker.isPaused ? "play.fill" : "pause.fill")
                }
                .buttonStyle(.borderless)
            }
        }
    }

    private var statusColor: Color {
        switch tracker.status {
        case .running: return .green
        case .pausedByUser, .pausedDeveloperMode: return .orange
        case .pausedNoPermission, .error: return .red
        case .stopped: return .gray
        }
    }

    private var statusText: String {
        switch tracker.status {
        case .running: return "Tracking"
        case .pausedByUser: return "Paused"
        case .pausedDeveloperMode: return "Developer mode"
        case .pausedNoPermission: return "Permission needed"
        case .stopped: return "Stopped"
        case .error(let message): return message
        }
    }

    private var todayBlock: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Today").font(.caption).foregroundStyle(.secondary)
            ForEach(viewModel.categories) { category in
                HStack {
                    Rectangle()
                        .fill(Color(hex: category.color))
                        .frame(width: 4, height: 16)
                    Text(category.displayName).frame(width: 80, alignment: .leading)
                    Spacer()
                    Text(formatDuration(viewModel.summary.byCategory[category.id ?? -1] ?? 0))
                        .monospacedDigit()
                }
                .font(.callout)
            }
        }
    }

    private var actions: some View {
        VStack(alignment: .leading, spacing: 4) {
            if tracker.permissions.accessibility != .granted {
                Button("Grant Accessibility Permission…") {
                    openWindow(id: "permissions")
                }
            }
            Button("Open Dashboard") {
                openWindow(id: "dashboard")
            }
            .keyboardShortcut("d", modifiers: .command)

            Button("Settings…") {
                NSApp.sendAction(Selector(("showSettingsWindow:")), to: nil, from: nil)
            }
            .keyboardShortcut(",", modifiers: .command)

            Button("Quit Watching You") {
                NSApplication.shared.terminate(nil)
            }
            .keyboardShortcut("q", modifiers: .command)
        }
    }
}
