import Foundation
import ServiceManagement

/// Small settings store. The video itself lives in `WallpaperStore`.
@MainActor
final class Preferences {
    private enum Keys {
        static let userPaused = "userPaused"
        static let pauseOnBattery = "pauseOnBattery"
        static let videoName = "videoName"
        static let wantsLogin = "wantsLogin"
        static let syncLockScreen = "syncLockScreen"
    }

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    var userPaused: Bool {
        get { defaults.bool(forKey: Keys.userPaused) }
        set { defaults.set(newValue, forKey: Keys.userPaused) }
    }

    var pauseOnBattery: Bool {
        get { defaults.bool(forKey: Keys.pauseOnBattery) }
        set { defaults.set(newValue, forKey: Keys.pauseOnBattery) }
    }

    var videoName: String? {
        get { defaults.string(forKey: Keys.videoName) }
        set { defaults.set(newValue, forKey: Keys.videoName) }
    }

    /// Whether the lock screen picture follows the wallpaper. On unless the user turns it off.
    var syncLockScreen: Bool {
        get { defaults.object(forKey: Keys.syncLockScreen) as? Bool ?? true }
        set { defaults.set(newValue, forKey: Keys.syncLockScreen) }
    }

    /// What the user wants for "Open at login". On unless they turn it off.
    private var wantsLogin: Bool {
        get { defaults.object(forKey: Keys.wantsLogin) as? Bool ?? true }
        set { defaults.set(newValue, forKey: Keys.wantsLogin) }
    }

    var launchAtLogin: Bool {
        get { SMAppService.mainApp.status == .enabled }
        set {
            wantsLogin = newValue
            do {
                if newValue { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            } catch {
                NSLog("LiveWall: could not change launch at login: \(error.localizedDescription)")
            }
        }
    }

    /// Makes sure the login item is registered whenever the user wants it. Running this at every
    /// launch also repairs it if the app was moved (say from Downloads to Applications).
    func ensureLoginItem() {
        guard wantsLogin else { return }
        switch SMAppService.mainApp.status {
        case .notRegistered, .notFound:
            do { try SMAppService.mainApp.register() } catch {
                NSLog("LiveWall: could not register the login item: \(error.localizedDescription)")
            }
        default:
            break
        }
    }
}
