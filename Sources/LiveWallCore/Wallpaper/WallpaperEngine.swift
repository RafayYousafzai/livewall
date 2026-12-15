import AppKit
import AVFoundation

/// A borderless window that sits at desktop level on one display: above the system wallpaper,
/// below the desktop icons. It never takes clicks or focus.
final class WallpaperWindow: NSWindow {
    let playerLayer = AVPlayerLayer()

    init(screen: NSScreen) {
        super.init(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
        // One step above the system wallpaper, well below the desktop icons (desktop + 20).
        level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) + 1)
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        ignoresMouseEvents = true
        isReleasedWhenClosed = false
        animationBehavior = .none

        playerLayer.videoGravity = .resizeAspectFill
        playerLayer.backgroundColor = nil
        let view = NSView(frame: NSRect(origin: .zero, size: screen.frame.size))
        view.layer = playerLayer
        view.wantsLayer = true
        contentView = view
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// Plays one muted, looping video on every display. A single hardware-decoded player feeds a
/// layer per screen, so extra displays cost almost nothing.
@MainActor
final class WallpaperEngine {
    /// Called when every wallpaper window becomes hidden or visible again.
    var onCoveredChange: (() -> Void)?

    private(set) var covered = false
    private var player: AVQueuePlayer?
    private var looper: AVPlayerLooper?
    private var windows: [CGDirectDisplayID: WallpaperWindow] = [:]
    private var shouldPlay = false
    private var tokens: [NSObjectProtocol] = []

    init() {
        tokens.append(NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.syncWindows() }
        })
        tokens.append(NotificationCenter.default.addObserver(
            forName: NSWindow.didChangeOcclusionStateNotification, object: nil, queue: .main
        ) { [weak self] note in
            // Extract the sender before hopping to the main actor (Notification isn't Sendable).
            let window = note.object as? WallpaperWindow
            MainActor.assumeIsolated {
                guard let self, let window, self.windows.values.contains(window) else { return }
                self.updateCovered()
            }
        })
    }

    /// Shows `url` as the wallpaper, or removes the wallpaper when `nil`.
    func setVideo(_ url: URL?) {
        player?.pause()
        looper?.disableLooping()
        looper = nil
        player = nil
        for window in windows.values { window.playerLayer.player = nil }

        guard let url else {
            closeWindows()
            return
        }

        let player = AVQueuePlayer()
        player.isMuted = true
        player.preventsDisplaySleepDuringVideoPlayback = false
        player.automaticallyWaitsToMinimizeStalling = false
        looper = AVPlayerLooper(player: player, templateItem: AVPlayerItem(url: url))
        self.player = player
        syncWindows()
        applyPlayState()
    }

    /// Plays or pauses; the window and player stay in memory so resuming is instant.
    func setPlaying(_ play: Bool) {
        shouldPlay = play
        applyPlayState()
    }

    private func applyPlayState() {
        guard let player else { return }
        if shouldPlay { player.play() } else { player.pause() }
    }

    private func syncWindows() {
        guard let player else { return }
        var seen = Set<CGDirectDisplayID>()
        for screen in NSScreen.screens {
            guard let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID else { continue }
            seen.insert(id)
            let window = windows[id] ?? WallpaperWindow(screen: screen)
            windows[id] = window
            window.setFrame(screen.frame, display: false)
            window.playerLayer.player = player
            window.orderFrontRegardless()
        }
        for (id, window) in windows where !seen.contains(id) {
            window.playerLayer.player = nil
            window.orderOut(nil)
            windows[id] = nil
        }
        updateCovered()
    }

    private func closeWindows() {
        for window in windows.values { window.orderOut(nil) }
        windows.removeAll()
        updateCovered()
    }

    private func updateCovered() {
        // With no windows there is nothing to hide; treat that as "not covered".
        let nowCovered = !windows.isEmpty && !windows.values.contains { $0.occlusionState.contains(.visible) }
        guard nowCovered != covered else { return }
        covered = nowCovered
        onCoveredChange?()
    }
}
