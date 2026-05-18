import SwiftUI
import AppKit

struct WelcomeDashboardView: View {
    let onClose: () -> Void

    @State private var bannerVisible: Bool = true

    var body: some View {
        VStack(spacing: 0) {
            if bannerVisible {
                banner
            }
            DashboardView()
        }
        .frame(minWidth: 900, minHeight: 600)
    }

    private var banner: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "menubar.rectangle")
                .font(.title2)
                .foregroundStyle(.tint)
                .padding(.top, 2)

            VStack(alignment: .leading, spacing: 4) {
                Text("Watching You runs from the menu bar")
                    .font(.headline)
                Text("Look for the clock icon at the top of your screen. If it's hidden behind the notch, hold ⌘ and drag other menu-bar icons to the left to reveal it. Click the icon to open the dashboard, settings, or quit.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 8)

            VStack(spacing: 8) {
                Button("Got it") {
                    withAnimation { bannerVisible = false }
                }
                .keyboardShortcut(.defaultAction)

                Button("Close window") {
                    onClose()
                }
                .buttonStyle(.borderless)
                .foregroundStyle(.secondary)
                .font(.caption)
            }
        }
        .padding(16)
        .background(Color.accentColor.opacity(0.10))
        .overlay(
            Rectangle()
                .frame(height: 1)
                .foregroundStyle(Color.secondary.opacity(0.2)),
            alignment: .bottom
        )
    }
}
