import Foundation
import AppKit

struct ActiveApp: Equatable {
    let bundleId: String
    let name: String
    let pid: pid_t
}

protocol AppMonitoring {
    func currentApp() -> ActiveApp?
}

final class AppMonitor: AppMonitoring {
    func currentApp() -> ActiveApp? {
        guard let app = NSWorkspace.shared.frontmostApplication,
              let bundleId = app.bundleIdentifier else {
            return nil
        }

        return ActiveApp(bundleId: bundleId,
                         name: app.localizedName ?? "Unknown",
                         pid: app.processIdentifier)
    }
}
