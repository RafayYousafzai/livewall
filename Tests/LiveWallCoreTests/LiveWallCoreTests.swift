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
