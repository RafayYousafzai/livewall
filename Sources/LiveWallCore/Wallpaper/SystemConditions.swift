import AppKit
import IOKit.ps

/// Watches the things that should pause the wallpaper: display sleep, screen lock,
/// fast user switching, Low Power Mode and battery power.
@MainActor
final class SystemConditions {
    private(set) var displaysAsleep = false
    private(set) var screenLocked = false
    private(set) var sessionInactive = false
    private(set) var lowPowerMode = ProcessInfo.processInfo.isLowPowerModeEnabled
    private(set) var onBattery = SystemConditions.readOnBattery()

    var locked: Bool { screenLocked || sessionInactive }
    var onChange: (() -> Void)?

    private var tokens: [(center: NotificationCenter, token: NSObjectProtocol)] = []
    private var powerSource: CFRunLoopSource?

    init() {
        let ws = NSWorkspace.shared.notificationCenter
        observe(ws, NSWorkspace.screensDidSleepNotification) { $0.displaysAsleep = true }
        observe(ws, NSWorkspace.screensDidWakeNotification) { $0.displaysAsleep = false }
        observe(ws, NSWorkspace.sessionDidResignActiveNotification) { $0.sessionInactive = true }
        observe(ws, NSWorkspace.sessionDidBecomeActiveNotification) { $0.sessionInactive = false }
        let dc = DistributedNotificationCenter.default()
        observe(dc, Notification.Name("com.apple.screenIsLocked")) { $0.screenLocked = true }
        observe(dc, Notification.Name("com.apple.screenIsUnlocked")) { $0.screenLocked = false }
        observe(.default, .NSProcessInfoPowerStateDidChange) {
            $0.lowPowerMode = ProcessInfo.processInfo.isLowPowerModeEnabled
        }

        let context = Unmanaged.passUnretained(self).toOpaque()
        if let source = IOPSNotificationCreateRunLoopSource({ context in
            guard let context else { return }
            let me = Unmanaged<SystemConditions>.fromOpaque(context).takeUnretainedValue()
            MainActor.assumeIsolated {
                me.onBattery = SystemConditions.readOnBattery()
                me.onChange?()
            }
        }, context)?.takeRetainedValue() {
            CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
            powerSource = source
        }
    }

    private func observe(_ center: NotificationCenter, _ name: Notification.Name, _ update: @escaping @MainActor (SystemConditions) -> Void) {
        let token = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                update(self)
                self.onChange?()
            }
        }
        tokens.append((center, token))
    }

    private static func readOnBattery() -> Bool {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let type = IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue() as String? else { return false }
        return type == kIOPSBatteryPowerValue
    }
}
