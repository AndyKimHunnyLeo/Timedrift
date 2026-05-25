import SwiftUI
import AppKit

struct SettingsView: View {
    @ObservedObject var tracker: ActivityTracker
    @ObservedObject var settings: AppSettings
    @StateObject private var viewModel = SettingsViewModel()
    @State private var newExcludeText: String = ""

    var body: some View {
        TabView {
            generalTab.tabItem { Label("General", systemImage: "gear") }
            trackingTab.tabItem { Label("Tracking", systemImage: "clock") }
            categoriesTab.tabItem { Label("Categories", systemImage: "tag") }
            appsTab.tabItem { Label("Apps", systemImage: "app.badge") }
            sitesTab.tabItem { Label("Sites", systemImage: "globe") }
            excludedTab.tabItem { Label("Excluded", systemImage: "eye.slash") }
            dataTab.tabItem { Label("Data", systemImage: "folder") }
        }
        .frame(width: 640, height: 520)
    }

    // MARK: General

    private var generalTab: some View {
        VStack(alignment: .leading, spacing: 0) {
            SettingsHeader("General",
                           subtitle: "Tracker behavior and developer options.")
            Form {
                Toggle("Pause tracking", isOn: $tracker.isPaused)
                Toggle("Developer mode (no data recorded)", isOn: Binding(
                    get: { settings.developerMode },
                    set: { newValue in
                        settings.developerMode = newValue
                        tracker.developerMode = newValue
                    }
                ))
                Toggle("Launch at login", isOn: $settings.launchAtLogin)
                if settings.launchAtLoginRequiresApproval {
                    HStack(spacing: 6) {
                        Text("Approve in System Settings → General → Login Items.")
                            .font(.caption).foregroundStyle(.secondary)
                        Button("Open") {
                            if let url = URL(string: "x-apple.systempreferences:com.apple.LoginItems-Settings.extension") {
                                NSWorkspace.shared.open(url)
                            }
                        }
                        .buttonStyle(.link)
                        .font(.caption)
                    }
                }

                Section("Reports") {
                    Toggle("Weekly report notification", isOn: $settings.weeklyReportNotificationEnabled)
                    Text("Sends a notification when each week's report is ready.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
        }
        .padding(20)
        .onAppear { settings.refreshLaunchAtLoginStatus() }
    }

    // MARK: Tracking

    private var trackingTab: some View {
        VStack(alignment: .leading, spacing: 0) {
            SettingsHeader("Tracking",
                           subtitle: "Tune how often the tracker samples and when activity counts as idle.")
            Form {
                Section("Polling interval") {
                    HStack {
                        Slider(value: Binding(
                            get: { settings.pollingInterval },
                            set: { newValue in
                                settings.pollingInterval = newValue
                                tracker.pollingInterval = newValue
                            }
                        ), in: 3...30, step: 1)
                        Text("\(Int(settings.pollingInterval))s")
                            .frame(width: 36, alignment: .trailing).monospacedDigit()
                    }
                }
                Section("Idle threshold") {
                    HStack {
                        Slider(value: Binding(
                            get: { settings.idleThreshold / 60 },
                            set: { newValue in
                                settings.idleThreshold = newValue * 60
                                tracker.idleThreshold = newValue * 60
                            }
                        ), in: 1...10, step: 1)
                        Text("\(Int(settings.idleThreshold / 60))m")
                            .frame(width: 36, alignment: .trailing).monospacedDigit()
                    }
                }
                Text("Tracker restart is not required — changes apply at the next poll.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(20)
    }

    // MARK: Categories

    private var categoriesTab: some View {
        VStack(alignment: .leading, spacing: 0) {
            SettingsHeader("Categories",
                           subtitle: "Edit category names and colors. Adding new categories is coming soon.")
            VStack(spacing: DS.Spacing.sm) {
                ForEach($viewModel.categories) { $category in
                    categoryRow($category)
                }
            }
            Spacer()
        }
        .padding(20)
    }

    private func categoryRow(_ category: Binding<Category>) -> some View {
        HStack(spacing: DS.Spacing.md) {
            Circle()
                .fill(Color(hex: category.wrappedValue.color))
                .frame(width: 10, height: 10)

            TextField("Name", text: Binding(
                get: { category.wrappedValue.displayName },
                set: { newValue in
                    category.wrappedValue.displayName = newValue
                    viewModel.updateCategory(category.wrappedValue)
                }
            ))
            .textFieldStyle(.plain)
            .font(.callout.weight(.medium))

            Text(category.wrappedValue.key)
                .font(.system(.caption, design: .monospaced))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(
                    RoundedRectangle(cornerRadius: 4)
                        .fill(Color.secondary.opacity(0.1))
                )

            Spacer()

            ColorPickerHex(hex: Binding(
                get: { category.wrappedValue.color },
                set: { newValue in
                    category.wrappedValue.color = newValue
                    viewModel.updateCategory(category.wrappedValue)
                }
            ))
            .frame(width: 36, height: 24)
        }
        .padding(.horizontal, DS.Spacing.md)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: DS.Radius.md)
                .fill(DS.Surface.muted)
        )
    }

    // MARK: Apps

    private var appsTab: some View {
        VStack(alignment: .leading, spacing: 0) {
            SettingsHeader("Apps",
                           subtitle: "All apps that have been tracked. Pick a category to re-classify — past and future activities will update.")
            ClassificationListView(
                rows: viewModel.allApps.map { app in
                    ClassificationRow(
                        id: app.bundleId,
                        title: app.appName,
                        subtitle: app.bundleId,
                        seconds: app.seconds,
                        categoryId: app.categoryId
                    )
                },
                categories: viewModel.categories,
                onPick: { id, categoryId in
                    viewModel.assignApp(bundleId: id, to: categoryId)
                }
            )
        }
        .padding(20)
    }

    // MARK: Sites

    private var sitesTab: some View {
        VStack(alignment: .leading, spacing: 0) {
            SettingsHeader("Sites",
                           subtitle: "All websites tracked from Safari and Chrome. Pick a category to re-classify single-domain sessions.")
            ClassificationListView(
                rows: viewModel.allDomains.map { domain in
                    ClassificationRow(
                        id: domain.domain,
                        title: domain.domain,
                        subtitle: nil,
                        seconds: domain.seconds,
                        categoryId: domain.categoryId
                    )
                },
                categories: viewModel.categories,
                onPick: { id, categoryId in
                    viewModel.assignDomain(domain: id, to: categoryId)
                }
            )
        }
        .padding(20)
    }

    // MARK: Excluded

    private var excludedTab: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.md) {
            SettingsHeader("Excluded apps",
                           subtitle: "Apps you don't want tracked at all. System apps and the tracker itself are excluded automatically.")
            HStack(spacing: DS.Spacing.sm) {
                TextField("com.example.app", text: $newExcludeText)
                    .textFieldStyle(.roundedBorder)
                Button("Add") {
                    viewModel.addExcluded(bundleId: newExcludeText)
                    newExcludeText = ""
                }
                .buttonStyle(.bordered)
                .disabled(newExcludeText.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            List {
                ForEach(viewModel.excluded) { app in
                    HStack(spacing: DS.Spacing.sm) {
                        Image(systemName: "eye.slash")
                            .foregroundStyle(.secondary)
                            .frame(width: 18)
                        Text(app.bundleId)
                            .font(.system(.callout, design: .monospaced))
                        Spacer()
                        Text(app.reason.rawValue)
                            .foregroundStyle(.secondary)
                            .font(.caption)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(
                                Capsule().fill(Color.secondary.opacity(0.12))
                            )
                        if app.reason == .user {
                            Button(role: .destructive) {
                                viewModel.removeExcluded(app)
                            } label: {
                                Image(systemName: "trash")
                            }
                            .buttonStyle(.borderless)
                        }
                    }
                }
            }
            .listStyle(.inset)
        }
        .padding(20)
    }

    // MARK: Data

    private var dataTab: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.md) {
            SettingsHeader("Data",
                           subtitle: "Where Timedrift stores your activity database.")
            if let url = try? DatabaseManager.databaseFileURL() {
                VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                    HStack {
                        Text("Database file")
                            .font(.callout.weight(.semibold))
                        Spacer()
                        Button {
                            NSWorkspace.shared.activateFileViewerSelecting([url])
                        } label: {
                            Label("Reveal in Finder", systemImage: "folder")
                        }
                        .buttonStyle(.bordered)
                    }
                    Text(url.path)
                        .font(.system(.callout, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(DS.Spacing.md)
                        .background(
                            RoundedRectangle(cornerRadius: DS.Radius.md)
                                .fill(DS.Surface.muted)
                        )
                }
            } else {
                Text("Unable to locate database file.")
                    .foregroundStyle(.secondary)
            }

            VStack(alignment: .leading, spacing: DS.Spacing.xs) {
                Text("Retention")
                    .font(.callout.weight(.semibold))
                Text("Activity older than \(RetentionPruner.retentionDays) days is removed automatically on app launch.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(DS.Spacing.md)
            .background(
                RoundedRectangle(cornerRadius: DS.Radius.md)
                    .fill(DS.Surface.muted)
            )

            Spacer()
        }
        .padding(20)
    }
}

private struct ColorPickerHex: View {
    @Binding var hex: String

    var body: some View {
        ColorPicker("", selection: Binding(
            get: { Color(hex: hex) },
            set: { newColor in
                if let updated = newColor.toHex() { hex = updated }
            }
        ), supportsOpacity: false)
        .labelsHidden()
    }
}

private extension Color {
    func toHex() -> String? {
        guard let nsColor = NSColor(self).usingColorSpace(.deviceRGB) else { return nil }
        let r = Int(round(nsColor.redComponent * 255))
        let g = Int(round(nsColor.greenComponent * 255))
        let b = Int(round(nsColor.blueComponent * 255))
        return String(format: "#%02X%02X%02X", r, g, b)
    }
}
