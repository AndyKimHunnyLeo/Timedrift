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
            excludedTab.tabItem { Label("Excluded", systemImage: "eye.slash") }
            dataTab.tabItem { Label("Data", systemImage: "folder") }
        }
        .frame(width: 560, height: 460)
    }

    // MARK: General

    private var generalTab: some View {
        Form {
            Toggle("Pause tracking", isOn: $tracker.isPaused)
            Toggle("Developer mode (no data recorded)", isOn: Binding(
                get: { settings.developerMode },
                set: { newValue in
                    settings.developerMode = newValue
                    tracker.developerMode = newValue
                }
            ))
            Text("Auto-start on login is coming in a future version.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding()
    }

    // MARK: Tracking

    private var trackingTab: some View {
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
        .padding()
    }

    // MARK: Categories

    private var categoriesTab: some View {
        VStack(alignment: .leading) {
            Text("Category names and colours are editable. Adding or removing categories will be available in a future version.")
                .font(.caption).foregroundStyle(.secondary)
                .padding(.bottom, 8)
            ForEach($viewModel.categories) { $category in
                HStack(spacing: 12) {
                    ColorPickerHex(hex: Binding(
                        get: { category.color },
                        set: { newValue in
                            category.color = newValue
                            viewModel.updateCategory(category)
                        }
                    ))
                    .frame(width: 30, height: 24)
                    TextField("Name", text: Binding(
                        get: { category.displayName },
                        set: { newValue in
                            category.displayName = newValue
                            viewModel.updateCategory(category)
                        }
                    ))
                    Spacer()
                    Text(category.key).foregroundStyle(.secondary)
                        .font(.system(.caption, design: .monospaced))
                }
            }
            Spacer()
        }
        .padding()
    }

    // MARK: Excluded

    private var excludedTab: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                TextField("com.example.app", text: $newExcludeText)
                Button("Add") {
                    viewModel.addExcluded(bundleId: newExcludeText)
                    newExcludeText = ""
                }
                .disabled(newExcludeText.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            List {
                ForEach(viewModel.excluded) { app in
                    HStack {
                        Text(app.bundleId)
                        Spacer()
                        Text(app.reason.rawValue)
                            .foregroundStyle(.secondary).font(.caption)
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
        }
        .padding()
    }

    // MARK: Data

    private var dataTab: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Database file").font(.headline)
            if let url = try? DatabaseManager.databaseFileURL() {
                Text(url.path)
                    .font(.system(.callout, design: .monospaced))
                    .textSelection(.enabled)
                Button("Reveal in Finder") {
                    NSWorkspace.shared.activateFileViewerSelecting([url])
                }
            } else {
                Text("Unable to locate database file.")
            }
            Spacer()
        }
        .padding()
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
