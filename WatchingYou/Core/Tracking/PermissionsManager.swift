import Foundation
import ApplicationServices

enum PermissionStatus: Equatable {
    case granted
    case denied
}

@MainActor
final class PermissionsManager: ObservableObject {
    @Published private(set) var accessibility: PermissionStatus = .denied

    init() {
        refresh()
    }

    func refresh() {
        accessibility = AXIsProcessTrusted() ? .granted : .denied
    }

    func requestAccessibility() {
        let options = [kAXTrustedCheckOptionPrompt.takeRetainedValue() as String: true]
        _ = AXIsProcessTrustedWithOptions(options as CFDictionary)
    }

    @discardableResult
    func pollAndUpdate() -> PermissionStatus {
        let newStatus: PermissionStatus = AXIsProcessTrusted() ? .granted : .denied
        if newStatus != accessibility {
            accessibility = newStatus
        }
        return newStatus
    }
}
