import Foundation
import Combine

@MainActor
final class AppSettings: ObservableObject {
    static let shared = AppSettings()

    @Published var pollingInterval: TimeInterval {
        didSet { UserDefaults.standard.set(pollingInterval, forKey: Keys.polling) }
    }

    @Published var idleThreshold: TimeInterval {
        didSet { UserDefaults.standard.set(idleThreshold, forKey: Keys.idle) }
    }

    @Published var developerMode: Bool {
        didSet { UserDefaults.standard.set(developerMode, forKey: Keys.devMode) }
    }

    @Published var hasShownWelcome: Bool {
        didSet { UserDefaults.standard.set(hasShownWelcome, forKey: Keys.welcome) }
    }

    @Published var weeklyReportNotificationEnabled: Bool {
        didSet { UserDefaults.standard.set(weeklyReportNotificationEnabled, forKey: Keys.weeklyReportNotif) }
    }

    private init() {
        let defaults = UserDefaults.standard
        let storedPolling = defaults.double(forKey: Keys.polling)
        let storedIdle = defaults.double(forKey: Keys.idle)
        self.pollingInterval = storedPolling == 0 ? 5.0 : storedPolling
        self.idleThreshold = storedIdle == 0 ? 180.0 : storedIdle
        self.developerMode = defaults.bool(forKey: Keys.devMode)
        self.hasShownWelcome = defaults.bool(forKey: Keys.welcome)
        self.weeklyReportNotificationEnabled = defaults.bool(forKey: Keys.weeklyReportNotif)
    }

    private enum Keys {
        static let polling = "settings.pollingInterval"
        static let idle = "settings.idleThreshold"
        static let devMode = "settings.developerMode"
        static let welcome = "settings.hasShownWelcome"
        static let weeklyReportNotif = "settings.weeklyReportNotificationEnabled"
    }
}
