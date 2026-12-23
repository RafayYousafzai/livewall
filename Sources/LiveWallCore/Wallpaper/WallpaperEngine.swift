import AppKit
import AVFoundation
import Combine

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
    private(set) var player: AVQueuePlayer?
    private var looper: AVPlayerLooper?
    private var video: URL?
    private var loading: Task<Void, Never>?
    private var playerWatch: Set<AnyCancellable> = []
    /// Restarts since the video last played well; each one waits longer, and after a few it stops trying.
    private(set) var restarts = 0
    private var startedAt: Date?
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
        video = url
        restarts = 0
        if url == nil {
            loading?.cancel()
            loading = nil
            removePlayer()
            closeWindows()
        } else {
            startPlayer()
        }
    }

    /// Plays or pauses; the window and player stay in memory so resuming is instant.
    func setPlaying(_ play: Bool) {
        let resuming = play && !shouldPlay
        shouldPlay = play
        // Waking or unlocking is a good moment to try again if the video could not be started before.
        if resuming, video != nil, loading == nil, player?.currentItem == nil {
            restarts = 0
            startPlayer()
        }
        applyPlayState()
    }

    private func applyPlayState() {
        guard let player else { return }
        if shouldPlay { player.play() } else { player.pause() }
    }

    // MARK: - Player

    /// Loads the video and swaps it in. The old one keeps playing until the new one is ready.
    private func startPlayer(after delay: Duration = .zero) {
        guard let video else { return }
        loading?.cancel()
        loading = Task { [weak self] in
            if delay > .zero { try? await Task.sleep(for: delay) }
            guard !Task.isCancelled else { return }
            let picture = try? await Self.pictureOnly(video)
            guard !Task.isCancelled, let self else { return }
            self.loading = nil
            if let picture { self.show(picture) } else { self.restartPlayer() }
        }
    }

    /// The video without its sound track. Muting is not enough: a muted track still plays through the
    /// audio device, and when that device goes away or fails, macOS stops the whole video.
    private static func pictureOnly(_ url: URL) async throws -> AVAsset {
        let asset = AVURLAsset(url: url)
        guard let source = try await asset.loadTracks(withMediaType: .video).first else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let (range, transform) = try await source.load(.timeRange, .preferredTransform)
        let composition = AVMutableComposition()
        guard let track = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) else {
            throw CocoaError(.fileReadUnknown)
        }
        try track.insertTimeRange(range, of: source, at: .zero)
        track.preferredTransform = transform
        return composition
    }

    private func show(_ asset: AVAsset) {
        removePlayer()
        let player = AVQueuePlayer()
        player.isMuted = true
        player.preventsDisplaySleepDuringVideoPlayback = false
        player.automaticallyWaitsToMinimizeStalling = false
        let looper = AVPlayerLooper(player: player, templateItem: AVPlayerItem(asset: asset))
        self.player = player
        self.looper = looper
        startedAt = Date()

        // After any playback error the looper gives up for good and empties the queue, and `play()`
        // on an empty queue does nothing. Both signs mean the player has to be made again.
        looper.publisher(for: \.status)
            .filter { $0 == .failed }
            .map { _ in () }
            .merge(with: player.publisher(for: \.currentItem)
                .drop { $0 == nil } // the queue is filled a moment after the looper is made
                .filter { $0 == nil }
                .map { _ in () })
            .receive(on: DispatchQueue.main)
            .sink { [weak self, weak player] in
                MainActor.assumeIsolated {
                    guard let self, let player, self.player === player else { return }
                    self.restartPlayer()
                }
            }
            .store(in: &playerWatch)

        syncWindows()
        applyPlayState()
    }

    private func restartPlayer() {
        guard video != nil, loading == nil else { return }
        if let startedAt, Date().timeIntervalSince(startedAt) > 60 { restarts = 0 } // it had been playing well
        startedAt = nil
        guard restarts < 6 else {
            NSLog("LiveWall: the video keeps failing; trying again after the next wake or unlock")
            return
        }
        NSLog("LiveWall: playback stopped (\(looper?.error?.localizedDescription ?? "no error given")); starting it again")
        restarts += 1
        startPlayer(after: .milliseconds(250 << (restarts - 1))) // 0.25 s, then up to 8 s
    }

    private func removePlayer() {
        playerWatch.removeAll()
        player?.pause()
        looper?.disableLooping()
        looper = nil
        player = nil
        for window in windows.values { window.playerLayer.player = nil }
    }

    // MARK: - Windows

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
