import Foundation
import CoreGraphics

protocol IdleDetecting {
    func idleSeconds() -> TimeInterval
    func isIdle(threshold: TimeInterval) -> Bool
}

final class IdleDetector: IdleDetecting {
    private let provider: () -> TimeInterval

    init(provider: @escaping () -> TimeInterval = IdleDetector.systemIdleSeconds) {
        self.provider = provider
    }

    func idleSeconds() -> TimeInterval {
        provider()
    }

    func isIdle(threshold: TimeInterval) -> Bool {
        provider() > threshold
    }

    static func systemIdleSeconds() -> TimeInterval {
        CGEventSource.secondsSinceLastEventType(.combinedSessionState,
                                                eventType: CGEventType(rawValue: UInt32.max)!)
    }
}
