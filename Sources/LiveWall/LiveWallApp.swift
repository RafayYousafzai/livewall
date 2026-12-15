import AppKit
import LiveWallCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var app: LiveWallApplication?

    func applicationWillFinishLaunching(_ notification: Notification) {
        // Created early so a video handed over by Finder ("Open With") is never dropped.
        app = LiveWallApplication()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        if MoveToApplications.offerIfNeeded() { return }
        app?.start()
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        app?.open(urls: urls)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        app?.showWindow()
        return true
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}

@main
enum LiveWallMain {
    @MainActor
    private static var retainedDelegate: AppDelegate?

    @MainActor
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        retainedDelegate = delegate
        app.delegate = delegate
        app.run()
    }
}
