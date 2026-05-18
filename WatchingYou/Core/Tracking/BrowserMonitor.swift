import Foundation
import AppKit

struct BrowserTab: Equatable {
    let url: String
    let title: String?
}

protocol BrowserMonitoring {
    func currentTab(for browser: KnownBrowser) -> BrowserTab?
}

/// Reads the active tab's URL + title from Safari / Chrome via AppleScript.
/// Requires the Apple Events ("Automation") permission. Returns nil on any
/// failure (permission denied, browser not running, no front window, etc.) —
/// callers treat nil as "no tab info, fall back to app-level tracking".
final class BrowserMonitor: BrowserMonitoring {
    private var compiled: [KnownBrowser: NSAppleScript] = [:]
    private let lock = NSLock()

    func currentTab(for browser: KnownBrowser) -> BrowserTab? {
        guard let script = compiledScript(for: browser) else { return nil }
        var error: NSDictionary?
        let descriptor = script.executeAndReturnError(&error)
        if error != nil { return nil }
        return parse(descriptor: descriptor)
    }

    private func compiledScript(for browser: KnownBrowser) -> NSAppleScript? {
        lock.lock()
        defer { lock.unlock() }
        if let cached = compiled[browser] { return cached }
        guard let script = NSAppleScript(source: source(for: browser)) else { return nil }
        var compileError: NSDictionary?
        guard script.compileAndReturnError(&compileError) else { return nil }
        compiled[browser] = script
        return script
    }

    private func source(for browser: KnownBrowser) -> String {
        switch browser {
        case .safari:
            return """
            if application "Safari" is running then
                tell application "Safari"
                    if (count of windows) > 0 then
                        try
                            set theTab to current tab of front window
                            return (URL of theTab) & (ASCII character 31) & (name of theTab)
                        end try
                    end if
                end tell
            end if
            return ""
            """
        case .chrome:
            return """
            if application "Google Chrome" is running then
                tell application "Google Chrome"
                    if (count of windows) > 0 then
                        try
                            set theTab to active tab of front window
                            return (URL of theTab) & (ASCII character 31) & (title of theTab)
                        end try
                    end if
                end tell
            end if
            return ""
            """
        }
    }

    private func parse(descriptor: NSAppleEventDescriptor) -> BrowserTab? {
        guard let raw = descriptor.stringValue, !raw.isEmpty else { return nil }
        let parts = raw.split(separator: "\u{1F}", maxSplits: 1, omittingEmptySubsequences: false)
        let url = String(parts[0])
        guard !url.isEmpty else { return nil }
        let title: String? = {
            guard parts.count > 1 else { return nil }
            let candidate = String(parts[1])
            return candidate.isEmpty ? nil : candidate
        }()
        return BrowserTab(url: url, title: title)
    }
}
