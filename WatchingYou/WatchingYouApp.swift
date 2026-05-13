import SwiftUI

@main
struct WatchingYouApp: App {
    var body: some Scene {
        MenuBarExtra("Watching You", systemImage: "clock.fill") {
            VStack(alignment: .leading, spacing: 8) {
                Text("Watching You")
                    .font(.headline)
                Divider()
                Button("Quit") { NSApplication.shared.terminate(nil) }
                    .keyboardShortcut("q")
            }
            .padding(12)
            .frame(width: 220)
        }
        .menuBarExtraStyle(.window)
    }
}
