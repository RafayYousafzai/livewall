import Foundation

/// Keeps the chosen video inside the app's own support folder, so deleting or moving the
/// original file never breaks the wallpaper. On APFS the copy is a clone: instant, no extra space.
public struct WallpaperStore: Sendable {
    public let directory: URL
    private static let prefix = "wallpaper-"
    /// Still frames used for the lock screen picture.
    public static let framePrefix = "lockscreen-"

    public init(directory: URL = WallpaperStore.defaultDirectory) {
        self.directory = directory
    }

    public static var defaultDirectory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("LiveWall", isDirectory: true)
    }

    /// The stored wallpaper, if there is one.
    public var currentURL: URL? {
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        return files.first { $0.lastPathComponent.hasPrefix(Self.prefix) }
    }

    /// Copies `source` in as the new wallpaper and removes the previous one (and any leftovers).
    @discardableResult
    public func install(from source: URL) throws -> URL {
        let fm = FileManager.default
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        let ext = source.pathExtension.isEmpty ? "mov" : source.pathExtension.lowercased()
        let destination = directory.appendingPathComponent("\(Self.prefix)\(UUID().uuidString).\(ext)")
        do {
            try fm.copyItem(at: source, to: destination)
        } catch {
            try? fm.removeItem(at: destination) // half a copy must never become the wallpaper
            throw error
        }
        let files = (try? fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        for file in files where file.lastPathComponent.hasPrefix(Self.prefix) && file.lastPathComponent != destination.lastPathComponent {
            try? fm.removeItem(at: file)
        }
        return destination
    }

    public func remove() {
        let fm = FileManager.default
        let files = (try? fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        for file in files where file.lastPathComponent.hasPrefix(Self.prefix) || file.lastPathComponent.hasPrefix(Self.framePrefix) {
            try? fm.removeItem(at: file)
        }
    }

    /// A fresh path for a lock screen frame. It is new every time because macOS caches a picture by
    /// its path, so reusing one would keep showing the old frame.
    public func newFrameURL() throws -> URL {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory.appendingPathComponent("\(Self.framePrefix)\(UUID().uuidString).png")
    }

    /// Deletes every lock screen frame except `keep`.
    public func removeFrames(except keep: URL?) {
        let fm = FileManager.default
        let files = (try? fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        for file in files where file.lastPathComponent.hasPrefix(Self.framePrefix) && file.lastPathComponent != keep?.lastPathComponent {
            try? fm.removeItem(at: file)
        }
    }
}
