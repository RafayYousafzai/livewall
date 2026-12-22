import AppKit
import AVFoundation
import Combine

/// The single source of truth: which video is the wallpaper, and whether it is playing.
@MainActor
public final class LiveWallModel: ObservableObject {
    @Published public private(set) var hasVideo = false
    @Published public private(set) var videoName: String?
    @Published public private(set) var videoInfo: String?
    @Published public private(set) var thumbnail: NSImage?
    @Published public private(set) var pauseReason: PauseReason?
    @Published public private(set) var errorMessage: String?

    @Published public var userPaused: Bool {
        didSet { prefs.userPaused = userPaused; evaluate() }
    }
    @Published public var pauseOnBattery: Bool {
        didSet { prefs.pauseOnBattery = pauseOnBattery; evaluate() }
    }
    @Published public var syncLockScreen: Bool {
        didSet {
            prefs.syncLockScreen = syncLockScreen
            guard hasVideo else { return }
            if syncLockScreen {
                Task { await refreshLockScreenFrame() }
            } else {
                lockScreen.restore()
                store.removeFrames(except: nil)
            }
        }
    }
    @Published public var launchAtLogin: Bool {
        didSet {
            guard launchAtLogin != prefs.launchAtLogin else { return }
            prefs.launchAtLogin = launchAtLogin
            launchAtLogin = prefs.launchAtLogin // reflect what macOS actually accepted
        }
    }

    private let store: WallpaperStore
    private let prefs: Preferences
    private let engine = WallpaperEngine()
    private let conditions = SystemConditions()
    private let lockScreen = LockScreenSync()
    /// Counts choices, so a slow check of an earlier video can't replace a later one.
    private var videoRequest = 0
    /// Copies run one after another, so the files on disk and the state here always agree.
    private var installation: Task<Void, Never>?

    public convenience init() { self.init(store: WallpaperStore(), prefs: Preferences()) }

    init(store: WallpaperStore, prefs: Preferences) {
        self.store = store
        self.prefs = prefs
        userPaused = prefs.userPaused
        pauseOnBattery = prefs.pauseOnBattery
        launchAtLogin = prefs.launchAtLogin
        syncLockScreen = prefs.syncLockScreen

        conditions.onChange = { [weak self] in self?.evaluate() }
        engine.onCoveredChange = { [weak self] in self?.evaluate() }

        if let url = store.currentURL {
            hasVideo = true
            videoName = prefs.videoName ?? url.deletingPathExtension().lastPathComponent
            engine.setVideo(url)
            prefs.ensureLoginItem()
            launchAtLogin = prefs.launchAtLogin
            Task { await loadMetadata(of: url) }
        }
        evaluate()
    }

    // MARK: - Actions

    /// Validates `source`, copies it in and starts playing it on every display.
    public func setVideo(from source: URL) async {
        videoRequest += 1
        let request = videoRequest
        errorMessage = nil
        let asset = AVURLAsset(url: source)
        let playable = (try? await asset.load(.isPlayable)) ?? false
        let videoTracks = (try? await asset.loadTracks(withMediaType: .video)) ?? []
        guard request == videoRequest else { return }
        guard playable, !videoTracks.isEmpty else {
            errorMessage = "That file isn't a video LiveWall can play."
            return
        }

        let previous = installation
        let task = Task {
            await previous?.value
            guard request == videoRequest else { return }
            await install(source)
        }
        installation = task
        await task.value
    }

    private func install(_ source: URL) async {
        do {
            let store = self.store
            let stored = try await Task.detached { try store.install(from: source) }.value
            if Task.isCancelled { // removed while it was being copied
                store.remove()
                return
            }

            prefs.videoName = source.deletingPathExtension().lastPathComponent
            videoName = prefs.videoName
            hasVideo = true
            userPaused = false
            engine.setVideo(stored)
            evaluate()
            prefs.ensureLoginItem()
            launchAtLogin = prefs.launchAtLogin
            await loadMetadata(of: stored)
            if syncLockScreen { await refreshLockScreenFrame() }
        } catch CocoaError.fileWriteOutOfSpace {
            errorMessage = "Not enough disk space for this video."
        } catch {
            errorMessage = "That video couldn't be copied."
        }
    }

    public func removeVideo() {
        videoRequest += 1
        installation?.cancel()
        engine.setVideo(nil)
        lockScreen.restore()
        store.remove()
        prefs.videoName = nil
        hasVideo = false
        videoName = nil
        videoInfo = nil
        thumbnail = nil
        errorMessage = nil
        evaluate()
    }

    public func togglePause() { userPaused.toggle() }

    // MARK: - State

    private func evaluate() {
        var inputs = PauseInputs()
        inputs.userPaused = userPaused
        inputs.covered = engine.covered
        inputs.displaysAsleep = conditions.displaysAsleep
        inputs.locked = conditions.locked
        inputs.lowPowerMode = conditions.lowPowerMode
        inputs.onBattery = conditions.onBattery
        inputs.pauseOnBattery = pauseOnBattery
        let reason = PausePolicy.reason(for: inputs)
        if reason != pauseReason { pauseReason = reason }
        engine.setPlaying(hasVideo && reason == nil)
    }

    /// Writes one frame of the current video and makes it the lock screen / login picture.
    private func refreshLockScreenFrame() async {
        guard let video = store.currentURL else { return }
        let asset = AVURLAsset(url: video)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 3840, height: 2400)
        let duration = (try? await asset.load(.duration))?.seconds ?? 0
        let time = CMTime(seconds: duration.isFinite ? min(1, duration / 2) : 0, preferredTimescale: 600)
        guard let (image, _) = try? await generator.image(at: time),
              let frameURL = try? store.newFrameURL(),
              let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]),
              (try? png.write(to: frameURL)) != nil else { return }
        // The setting or the video may have changed while the frame was being made.
        guard syncLockScreen, store.currentURL?.lastPathComponent == video.lastPathComponent else {
            try? FileManager.default.removeItem(at: frameURL)
            return
        }
        lockScreen.apply(frame: frameURL)
        store.removeFrames(except: frameURL)
    }

    private func loadMetadata(of url: URL) async {
        let asset = AVURLAsset(url: url)
        var parts: [String] = []
        if let track = try? await asset.loadTracks(withMediaType: .video).first,
           let (size, transform) = try? await track.load(.naturalSize, .preferredTransform) {
            let s = size.applying(transform)
            parts.append("\(Int(abs(s.width)))×\(Int(abs(s.height)))")
        }
        let duration = (try? await asset.load(.duration))?.seconds ?? 0
        if duration.isFinite, duration > 0 { parts.append(Self.format(duration: duration)) }
        videoInfo = parts.isEmpty ? nil : parts.joined(separator: " · ")

        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 720, height: 405)
        let time = CMTime(seconds: min(1, max(0, duration / 2)), preferredTimescale: 600)
        if let (image, _) = try? await generator.image(at: time), store.currentURL?.lastPathComponent == url.lastPathComponent {
            thumbnail = NSImage(cgImage: image, size: .zero)
        }
    }

    static func format(duration: Double) -> String {
        let total = Int(duration.rounded())
        if total < 60 { return "\(total) s" }
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}
