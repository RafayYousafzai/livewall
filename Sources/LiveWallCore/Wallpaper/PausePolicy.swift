import Foundation

/// Why the wallpaper is not playing right now. `nil` means it is playing.
public enum PauseReason: Equatable, Sendable {
    case user
    case covered
    case displaysAsleep
    case locked
    case lowPowerMode
    case onBattery

    public var message: String {
        switch self {
        case .user: return "Paused"
        case .covered: return "Paused while covered"
        case .displaysAsleep: return "Paused while displays sleep"
        case .locked: return "Paused while locked"
        case .lowPowerMode: return "Paused in Low Power Mode"
        case .onBattery: return "Paused on battery"
        }
    }
}

/// Everything that can stop the wallpaper from playing.
public struct PauseInputs: Equatable, Sendable {
    public var userPaused = false
    /// No wallpaper window is visible (a full-screen app or windows cover every screen).
    public var covered = false
    public var displaysAsleep = false
    /// Screen locked, or another user's session is in front.
    public var locked = false
    public var lowPowerMode = false
    public var onBattery = false
    public var pauseOnBattery = false

    public init() {}
}

public enum PausePolicy {
    /// The first reason to pause, in priority order, or `nil` when the wallpaper should play.
    public static func reason(for i: PauseInputs) -> PauseReason? {
        if i.userPaused { return .user }
        if i.displaysAsleep { return .displaysAsleep }
        if i.locked { return .locked }
        if i.covered { return .covered }
        if i.lowPowerMode { return .lowPowerMode }
        if i.pauseOnBattery && i.onBattery { return .onBattery }
        return nil
    }
}
