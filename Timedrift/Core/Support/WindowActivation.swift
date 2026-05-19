import AppKit

@MainActor
enum WindowActivation {
    /// Bring the Timedrift app to the foreground and surface the window
    /// whose identifier matches `idPrefix` on the screen under the cursor.
    /// LSUIElement apps don't auto-activate when SwiftUI's openWindow runs,
    /// so windows can stay buried or land on a stale display/Space.
    static func raise(windowID idPrefix: String) {
        NSApp.activate(ignoringOtherApps: true)
        DispatchQueue.main.async {
            raiseNow(matching: { window in
                window.identifier?.rawValue.hasPrefix(idPrefix) == true
            })
        }
    }

    /// Variant for the Settings scene, which uses a system-assigned identifier
    /// rather than the SwiftUI scene id.
    static func raiseSettings() {
        NSApp.activate(ignoringOtherApps: true)
        DispatchQueue.main.async {
            raiseNow(matching: { window in
                let id = window.identifier?.rawValue.lowercased() ?? ""
                if id.contains("settings") || id.contains("preferences") { return true }
                let title = window.title.lowercased()
                return title.contains("settings") || title.contains("preferences")
            })
        }
    }

    private static func raiseNow(matching predicate: (NSWindow) -> Bool) {
        guard let window = NSApp.windows.first(where: predicate) else { return }
        moveOntoActiveScreenIfNeeded(window)
        window.collectionBehavior.insert(.moveToActiveSpace)
        window.makeKeyAndOrderFront(nil)
        window.orderFrontRegardless()
    }

    private static func moveOntoActiveScreenIfNeeded(_ window: NSWindow) {
        guard let target = screenUnderMouse() ?? NSScreen.main else { return }
        if let current = window.screen, current == target { return }
        let visible = target.visibleFrame
        let size = window.frame.size
        let origin = NSPoint(
            x: visible.midX - size.width / 2,
            y: visible.midY - size.height / 2
        )
        window.setFrameOrigin(origin)
    }

    private static func screenUnderMouse() -> NSScreen? {
        let mouseLocation = NSEvent.mouseLocation
        return NSScreen.screens.first { $0.frame.contains(mouseLocation) }
    }
}
