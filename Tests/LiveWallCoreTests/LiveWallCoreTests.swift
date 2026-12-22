import AVFoundation
import Foundation
import Testing
@testable import LiveWallCore

@Suite("PausePolicy")
struct PausePolicyTests {
    @Test("Plays when nothing stops it")
    func plays() {
        #expect(PausePolicy.reason(for: PauseInputs()) == nil)
    }

    @Test("Each condition pauses on its own")
    func eachCondition() {
        var i = PauseInputs(); i.userPaused = true
        #expect(PausePolicy.reason(for: i) == .user)
        i = PauseInputs(); i.covered = true
        #expect(PausePolicy.reason(for: i) == .covered)
        i = PauseInputs(); i.displaysAsleep = true
        #expect(PausePolicy.reason(for: i) == .displaysAsleep)
        i = PauseInputs(); i.locked = true
        #expect(PausePolicy.reason(for: i) == .locked)
        i = PauseInputs(); i.lowPowerMode = true
        #expect(PausePolicy.reason(for: i) == .lowPowerMode)
    }

    @Test("Battery only matters when the user asked for it")
    func battery() {
        var i = PauseInputs(); i.onBattery = true
        #expect(PausePolicy.reason(for: i) == nil)
        i.pauseOnBattery = true
        #expect(PausePolicy.reason(for: i) == .onBattery)
        i.onBattery = false
        #expect(PausePolicy.reason(for: i) == nil)
    }

    @Test("The user's own pause is reported first")
    func priority() {
        var i = PauseInputs()
        i.userPaused = true; i.covered = true; i.lowPowerMode = true
        #expect(PausePolicy.reason(for: i) == .user)
    }
}

@Suite("WallpaperStore")
struct WallpaperStoreTests {
    private func makeStore() throws -> (WallpaperStore, URL) {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("livewall-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return (WallpaperStore(directory: root.appendingPathComponent("store")), root)
    }

    private func makeVideo(in root: URL, named name: String, bytes: String = "video") throws -> URL {
        let url = root.appendingPathComponent(name)
        try Data(bytes.utf8).write(to: url)
        return url
    }

    @Test("Starts empty")
    func empty() throws {
        let (store, root) = try makeStore()
        defer { try? FileManager.default.removeItem(at: root) }
        #expect(store.currentURL == nil)
    }

    @Test("Installing copies the file, so the original can be deleted")
    func installCopies() throws {
        let (store, root) = try makeStore()
        defer { try? FileManager.default.removeItem(at: root) }
        let source = try makeVideo(in: root, named: "Clip.MP4", bytes: "abc")
        let stored = try store.install(from: source)
        try FileManager.default.removeItem(at: source)
        #expect(store.currentURL?.lastPathComponent == stored.lastPathComponent)
        #expect(stored.pathExtension == "mp4")
        #expect(try String(contentsOf: stored, encoding: .utf8) == "abc")
    }

    @Test("A new wallpaper replaces the old one")
    func replaces() throws {
        let (store, root) = try makeStore()
        defer { try? FileManager.default.removeItem(at: root) }
        let first = try store.install(from: try makeVideo(in: root, named: "a.mov", bytes: "1"))
        let second = try store.install(from: try makeVideo(in: root, named: "b.mov", bytes: "2"))
        #expect(first != second)
        #expect(!FileManager.default.fileExists(atPath: first.path))
        #expect(store.currentURL?.lastPathComponent == second.lastPathComponent)
    }

    @Test("Installing clears leftover copies, and a failed copy keeps the current wallpaper")
    func leftoversAndFailures() throws {
        let (store, root) = try makeStore()
        defer { try? FileManager.default.removeItem(at: root) }
        try store.install(from: try makeVideo(in: root, named: "a.mov", bytes: "1"))
        try Data("old".utf8).write(to: store.directory.appendingPathComponent("wallpaper-leftover.mov"))
        let current = try store.install(from: try makeVideo(in: root, named: "b.mov", bytes: "2"))
        #expect(try FileManager.default.contentsOfDirectory(atPath: store.directory.path) == [current.lastPathComponent])

        #expect(throws: (any Error).self) { try store.install(from: root.appendingPathComponent("missing.mov")) }
        #expect(store.currentURL?.lastPathComponent == current.lastPathComponent)
    }

    @Test("Remove clears the wallpaper")
    func remove() throws {
        let (store, root) = try makeStore()
        defer { try? FileManager.default.removeItem(at: root) }
        try store.install(from: try makeVideo(in: root, named: "a.mov"))
        store.remove()
        #expect(store.currentURL == nil)
    }

    @Test("Formats durations")
    @MainActor
    func durations() {
        #expect(LiveWallModel.format(duration: 12.4) == "12 s")
        #expect(LiveWallModel.format(duration: 75) == "1:15")
    }
}

@Suite("LiveWallModel", .serialized)
@MainActor
struct LiveWallModelTests {
    /// A model with its own folder and settings that leaves the real desktop picture and login items alone.
    private func makeModel() throws -> (LiveWallModel, WallpaperStore, URL, () -> Void) {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("livewall-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let suite = "livewall-tests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.set(false, forKey: "syncLockScreen")
        defaults.set(false, forKey: "wantsLogin")
        let store = WallpaperStore(directory: root.appendingPathComponent("store"))
        return (LiveWallModel(store: store, prefs: Preferences(defaults: defaults)), store, root, {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: root)
        })
    }

    private func makeVideo(in root: URL, named name: String, frames: Int) async throws -> URL {
        let url = root.appendingPathComponent(name)
        let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: 320, AVVideoHeightKey: 180
        ])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: nil)
        writer.add(input)
        #expect(writer.startWriting())
        writer.startSession(atSourceTime: .zero)
        for i in 0..<frames {
            var buffer: CVPixelBuffer?
            CVPixelBufferCreate(nil, 320, 180, kCVPixelFormatType_32BGRA, nil, &buffer)
            while !input.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(1)) }
            #expect(adaptor.append(buffer!, withPresentationTime: CMTime(value: CMTimeValue(i), timescale: 30)))
        }
        input.markAsFinished()
        await writer.finishWriting()
        return url
    }

    @Test("Of several videos chosen quickly, the last one wins")
    func lastChoiceWins() async throws {
        let (model, store, root, cleanUp) = try makeModel()
        defer { cleanUp() }
        var videos: [URL] = []
        for i in 0..<4 { videos.append(try await makeVideo(in: root, named: "v\(i).mp4", frames: 5 + i * 5)) }

        let tasks = videos.map { url in Task { await model.setVideo(from: url) } }
        for task in tasks { await task.value }

        #expect(model.videoName == "v3")
        #expect(try Data(contentsOf: #require(store.currentURL)) == Data(contentsOf: videos[3]))
        #expect(try FileManager.default.contentsOfDirectory(atPath: store.directory.path).count == 1)
        model.removeVideo()
        #expect(store.currentURL == nil && !model.hasVideo)
    }

    @Test("A file that isn't a video changes nothing")
    func rejectsOtherFiles() async throws {
        let (model, _, root, cleanUp) = try makeModel()
        defer { cleanUp() }
        await model.setVideo(from: try await makeVideo(in: root, named: "good.mp4", frames: 5))
        let text = root.appendingPathComponent("notes.mp4")
        try Data("hello".utf8).write(to: text)
        await model.setVideo(from: text)
        #expect(model.videoName == "good")
        #expect(model.errorMessage != nil)
        model.removeVideo()
    }
}
