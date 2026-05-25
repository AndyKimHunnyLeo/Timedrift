import Foundation
import Combine
import ServiceManagement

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

    @Published var launchAtLogin: Bool = false {
        didSet {
            guard oldValue != launchAtLogin else { return }
            applyLaunchAtLogin(enabled: launchAtLogin, previous: oldValue)
        }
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
        let status = SMAppService.mainApp.status
        self.launchAtLogin = (status == .enabled || status == .requiresApproval)
    }

    var launchAtLoginRequiresApproval: Bool {
        SMAppService.mainApp.status == .requiresApproval
    }

    func refreshLaunchAtLoginStatus() {
        let status = SMAppService.mainApp.status
        let isOn = (status == .enabled || status == .requiresApproval)
        if launchAtLogin != isOn {
            suppressDidSet = true
            launchAtLogin = isOn
            suppressDidSet = false
        }
    }

    private var suppressDidSet = false

    private func applyLaunchAtLogin(enabled: Bool, previous: Bool) {
        guard !suppressDidSet else { return }
        let service = SMAppService.mainApp
        do {
            if enabled {
                try service.register()
            } else {
                try service.unregister()
            }
            let postStatus = service.status
            let succeeded: Bool = enabled
                ? (postStatus == .enabled || postStatus == .requiresApproval)
                : (postStatus == .notRegistered || postStatus == .notFound)
            if !succeeded {
                revert(to: previous)
            }
        } catch {
            revert(to: previous)
        }
    }

    private func revert(to previous: Bool) {
        suppressDidSet = true
        launchAtLogin = previous
        suppressDidSet = false
    }

    private enum Keys {
        static let polling = "settings.pollingInterval"
        static let idle = "settings.idleThreshold"
        static let devMode = "settings.developerMode"
        static let welcome = "settings.hasShownWelcome"
        static let weeklyReportNotif = "settings.weeklyReportNotificationEnabled"
    }
}
