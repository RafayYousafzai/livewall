import AppKit

/// macOS draws the lock screen and the login window from the system desktop picture, and it only
/// accepts a still image there. So LiveWall sets one frame of the video as that picture. The
/// lock screen then matches the wallpaper, and the right image is already there when you log in,
/// before LiveWall has started. Removing the wallpaper puts the old picture back.
@MainActor
struct LockScreenSync {
    private let defaults: UserDefaults
    private static let originalsKey = "originalDesktopImages"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    /// Sets `frame` as the desktop picture on every display, remembering what was there before.
    func apply(frame: URL) {
        let workspace = NSWorkspace.shared
        var originals = defaults.dictionary(forKey: Self.originalsKey) as? [String: String] ?? [:]
        let options: [NSWorkspace.DesktopImageOptionKey: Any] = [
            .imageScaling: NSImageScaling.scaleProportionallyUpOrDown.rawValue,
            .allowClipping: true
        ]
        for screen in NSScreen.screens {
            let key = Self.key(for: screen)
            if originals[key] == nil,
               let current = workspace.desktopImageURL(for: screen),
               !Self.isOurFrame(current) {
                originals[key] = current.absoluteString
            }
            do {
                try workspace.setDesktopImageURL(frame, for: screen, options: options)
            } catch {
                NSLog("LiveWall: could not set the lock screen picture: \(error.localizedDescription)")
            }
        }
        defaults.set(originals, forKey: Self.originalsKey)
    }

    /// Puts the previous desktop picture back, unless the user has already chosen another one.
    func restore() {
        let workspace = NSWorkspace.shared
        let originals = defaults.dictionary(forKey: Self.originalsKey) as? [String: String] ?? [:]
        for screen in NSScreen.screens {
            guard let saved = originals[Self.key(for: screen)], let url = URL(string: saved),
                  let current = workspace.desktopImageURL(for: screen), Self.isOurFrame(current) else { continue }
            try? workspace.setDesktopImageURL(url, for: screen, options: [:])
        }
        defaults.removeObject(forKey: Self.originalsKey)
    }

    private static func key(for screen: NSScreen) -> String {
        let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID ?? 0
        return String(id)
    }

    private static func isOurFrame(_ url: URL) -> Bool {
        url.lastPathComponent.hasPrefix(WallpaperStore.framePrefix)
    }
}
