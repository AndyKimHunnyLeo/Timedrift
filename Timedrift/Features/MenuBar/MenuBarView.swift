import SwiftUI
import AppKit
import Combine

struct MenuBarView: View {
    @ObservedObject var tracker: ActivityTracker
    @StateObject private var viewModel = MenuBarViewModel()
    @StateObject private var reportsObserver = MenuBarReportsObserver()
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.md) {
            statusRow
            Divider()
            todayBlock
            Divider()
            actions
        }
        .padding(DS.Spacing.md)
        .frame(width: 280)
        .onAppear { tracker.start() }
    }

    // MARK: Status

    private var statusRow: some View {
        HStack(spacing: DS.Spacing.sm) {
            Circle().fill(statusColor).frame(width: 8, height: 8)
            Text(statusText)
                .font(.subheadline.weight(.medium))
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer()
            if tracker.permissions.accessibility == .granted {
                Button {
                    tracker.isPaused.toggle()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: tracker.isPaused ? "play.fill" : "pause.fill")
                            .font(.system(size: 10, weight: .semibold))
                        Text(tracker.isPaused ? "Resume" : "Pause")
                            .font(.caption.weight(.medium))
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(Color.secondary.opacity(0.15))
                    .clipShape(Capsule())
                }
                .buttonStyle(.plain)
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

    // MARK: Today

    private var todayBlock: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.sm) {
            Text("TODAY")
                .font(.caption2.weight(.semibold))
                .tracking(0.8)
                .foregroundStyle(.secondary)
                .padding(.bottom, 2)
            ForEach(viewModel.categories) { category in
                HStack(spacing: DS.Spacing.sm) {
                    Circle()
                        .fill(Color(hex: category.color))
                        .frame(width: 6, height: 6)
                    Text(category.displayName)
                        .font(.callout)
                    Spacer()
                    Text(formatDuration(viewModel.summary.byCategory[category.id ?? -1] ?? 0))
                        .font(.callout.monospacedDigit())
                        .foregroundStyle(.primary)
                }
            }
        }
    }

    // MARK: Actions

    private var actions: some View {
        VStack(alignment: .leading, spacing: 2) {
            if tracker.permissions.accessibility != .granted {
                actionButton(
                    icon: "lock.shield",
                    title: "Grant Accessibility Permission…",
                    tint: .orange
                ) {
                    openWindow(id: "permissions")
                    WindowActivation.raise(windowID: "permissions")
                }
            }

            actionButton(icon: "rectangle.on.rectangle", title: "Open Dashboard") {
                openWindow(id: "dashboard")
                WindowActivation.raise(windowID: "dashboard")
            }
            .keyboardShortcut("d", modifiers: .command)

            actionButton(icon: "clock.arrow.circlepath", title: "Open History") {
                openWindow(id: "history")
                WindowActivation.raise(windowID: "history")
            }
            .keyboardShortcut("h", modifiers: .command)

            HStack(spacing: 0) {
                actionButton(icon: "doc.text", title: "Open Reports") {
                    openWindow(id: "reports")
                    WindowActivation.raise(windowID: "reports")
                }
                .keyboardShortcut("r", modifiers: .command)
                if reportsObserver.unreadCount > 0 {
                    Circle()
                        .fill(Color.accentColor)
                        .frame(width: 6, height: 6)
                        .padding(.trailing, 12)
                }
            }

            if #available(macOS 14.0, *) {
                SettingsLink {
                    actionLabel(icon: "gearshape", title: "Settings…")
                }
                .buttonStyle(.plain)
                .simultaneousGesture(TapGesture().onEnded {
                    WindowActivation.raiseSettings()
                })
                .keyboardShortcut(",", modifiers: .command)
            } else {
                actionButton(icon: "gearshape", title: "Settings…") {
                    NSApp.sendAction(Selector(("showSettingsWindow:")), to: nil, from: nil)
                    WindowActivation.raiseSettings()
                }
                .keyboardShortcut(",", modifiers: .command)
            }

            actionButton(icon: "power", title: "Quit Timedrift", tint: .red) {
                NSApplication.shared.terminate(nil)
            }
            .keyboardShortcut("q", modifiers: .command)
        }
    }

    private func actionButton(icon: String,
                              title: String,
                              tint: Color? = nil,
                              action: @escaping () -> Void) -> some View {
        Button(action: action) {
            actionLabel(icon: icon, title: title, tint: tint)
        }
        .buttonStyle(.plain)
    }

    private func actionLabel(icon: String, title: String, tint: Color? = nil) -> some View {
        HStack(spacing: DS.Spacing.sm) {
            Image(systemName: icon)
                .frame(width: 18)
                .foregroundStyle(tint ?? .secondary)
            Text(title)
                .font(.callout)
                .foregroundStyle(tint ?? .primary)
            Spacer()
        }
        .contentShape(Rectangle())
        .padding(.horizontal, 6)
        .padding(.vertical, 5)
    }
}

@MainActor
final class MenuBarReportsObserver: ObservableObject {
    @Published var unreadCount = 0
    private var cancellable: AnyCancellable?

    init() {
        let store = ReportStore(dbPool: DatabaseManager.shared.dbPool)
        cancellable = store.observeUnreadCount()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.unreadCount = $0 }
    }
}
