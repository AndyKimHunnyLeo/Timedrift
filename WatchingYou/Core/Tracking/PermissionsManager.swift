import Foundation
import ApplicationServices
import CoreServices

enum PermissionStatus: Equatable {
    case granted
    case denied
}

@MainActor
final class PermissionsManager: ObservableObject {
    @Published private(set) var accessibility: PermissionStatus = .denied
    @Published private(set) var automation: PermissionStatus = .denied

    init() {
        refresh()
        // AEDeterminePermissionToAutomateTarget can hang under XCTest's
        // sandboxed test runner. Skip the automation probe in tests; we
        // never assert on its result anyway.
        if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil {
            refreshAutomation(askIfNeeded: false)
        }
    }

    // MARK: - Accessibility

    func refresh() {
        accessibility = AXIsProcessTrusted() ? .granted : .denied
    }

    func requestAccessibility() {
        let options = [kAXTrustedCheckOptionPrompt.takeRetainedValue() as String: true]
        _ = AXIsProcessTrustedWithOptions(options as CFDictionary)
    }

    // MARK: - Automation (Apple Events)

    /// Automation is granted if at least one supported browser allows scripting.
    /// We don't require both: the user may only ever use Safari, etc.
    func refreshAutomation(askIfNeeded: Bool = false) {
        let statuses = KnownBrowser.allCases.map {
            checkAutomation(forBundleId: $0.bundleId, askIfNeeded: askIfNeeded)
        }
        automation = statuses.contains(.granted) ? .granted : .denied
    }

    /// Triggers the macOS prompt for each browser if needed. Safe to call
    /// repeatedly — system de-duplicates.
    func requestAutomation() {
        refreshAutomation(askIfNeeded: true)
    }

    @discardableResult
    func pollAndUpdate() -> PermissionStatus {
        let newStatus: PermissionStatus = AXIsProcessTrusted() ? .granted : .denied
        if newStatus != accessibility {
            accessibility = newStatus
        }
        if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil {
            refreshAutomation(askIfNeeded: false)
        }
        return newStatus
    }

    private func checkAutomation(forBundleId bundleId: String, askIfNeeded: Bool) -> PermissionStatus {
        let target = NSAppleEventDescriptor(bundleIdentifier: bundleId)
        guard let descPtr = target.aeDesc else { return .denied }
        let status = AEDeterminePermissionToAutomateTarget(
            descPtr,
            typeWildCard,
            typeWildCard,
            askIfNeeded
        )
        return status == noErr ? .granted : .denied
    }
}
