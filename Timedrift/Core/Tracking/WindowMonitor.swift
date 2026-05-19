import Foundation
import ApplicationServices

protocol WindowMonitoring {
    func windowTitle(forPID pid: pid_t) -> String?
}

final class WindowMonitor: WindowMonitoring {
    func windowTitle(forPID pid: pid_t) -> String? {
        let appElement = AXUIElementCreateApplication(pid)

        var focusedWindow: CFTypeRef?
        let windowResult = AXUIElementCopyAttributeValue(
            appElement,
            kAXFocusedWindowAttribute as CFString,
            &focusedWindow
        )
        guard windowResult == .success, let windowRef = focusedWindow else {
            return nil
        }
        let window = windowRef as! AXUIElement

        var title: CFTypeRef?
        let titleResult = AXUIElementCopyAttributeValue(
            window,
            kAXTitleAttribute as CFString,
            &title
        )
        guard titleResult == .success,
              let titleStr = title as? String,
              !titleStr.isEmpty else {
            return nil
        }
        return titleStr
    }
}
