import Foundation

/// Browsers whose active tab URL we know how to read via AppleScript.
/// Adding a browser means: add a case, its bundle ID, display name, and a
/// corresponding AppleScript template in `BrowserMonitor`.
enum KnownBrowser: String, CaseIterable {
    case safari
    case chrome

    var bundleId: String {
        switch self {
        case .safari: return "com.apple.Safari"
        case .chrome: return "com.google.Chrome"
        }
    }

    var displayName: String {
        switch self {
        case .safari: return "Safari"
        case .chrome: return "Google Chrome"
        }
    }

    init?(bundleId: String) {
        guard let match = KnownBrowser.allCases.first(where: { $0.bundleId == bundleId }) else {
            return nil
        }
        self = match
    }
}
