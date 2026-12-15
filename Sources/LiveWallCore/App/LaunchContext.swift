import AppKit

enum LaunchContext {
    /// True when the app was most likely started by the "Open at login" item: the user's session
    /// (its `loginwindow` process) began only moments ago. macOS doesn't say how an app was launched,
    /// and "did it come to the front" is unreliable, so the session's age is the signal.
    static var isLoginLaunch: Bool {
        let window: TimeInterval = 180
        return NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.loginwindow")
            .contains { app in
                guard let age = age(ofProcess: app.processIdentifier) else { return false }
                return age < window
            }
    }

    private static func age(ofProcess pid: pid_t) -> TimeInterval? {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        guard sysctl(&mib, UInt32(mib.count), &info, &size, nil, 0) == 0, size > 0 else { return nil }
        let started = info.kp_proc.p_un.__p_starttime
        let startDate = Date(timeIntervalSince1970: TimeInterval(started.tv_sec) + TimeInterval(started.tv_usec) / 1e6)
        return Date().timeIntervalSince(startDate)
    }
}
