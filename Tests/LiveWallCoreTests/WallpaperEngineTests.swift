import AVFoundation
import Foundation
import Testing
@testable import LiveWallCore

@Suite("WallpaperEngine", .serialized)
@MainActor
struct WallpaperEngineTests {
    /// A two second video with a sound track, like most downloaded wallpapers.
    private func makeVideoWithSound() async throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("livewall-tests-\(UUID().uuidString).mov")
        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        let video = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: 320, AVVideoHeightKey: 180
        ])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: video, sourcePixelBufferAttributes: nil)
        let audio = AVAssetWriterInput(mediaType: .audio, outputSettings: nil)
        writer.add(video)
        writer.add(audio)
        #expect(writer.startWriting())
        writer.startSession(atSourceTime: .zero)

        let format = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 44100, channels: 1, interleaved: true)!
        let frames = 88200
        var block: CMBlockBuffer?
        CMBlockBufferCreateWithMemoryBlock(allocator: nil, memoryBlock: nil, blockLength: frames * 2, blockAllocator: nil,
                                           customBlockSource: nil, offsetToData: 0, dataLength: frames * 2,
                                           flags: kCMBlockBufferAssureMemoryNowFlag, blockBufferOut: &block)
        CMBlockBufferFillDataBytes(with: 0, blockBuffer: block!, offsetIntoDestination: 0, dataLength: frames * 2)
        var sound: CMSampleBuffer?
        CMAudioSampleBufferCreateReadyWithPacketDescriptions(allocator: nil, dataBuffer: block!, formatDescription: format.formatDescription,
                                                             sampleCount: frames, presentationTimeStamp: .zero,
                                                             packetDescriptions: nil, sampleBufferOut: &sound)
        #expect(audio.append(sound!))
        audio.markAsFinished()

        for i in 0..<60 {
            var buffer: CVPixelBuffer?
            CVPixelBufferCreate(nil, 320, 180, kCVPixelFormatType_32BGRA, nil, &buffer)
            while !video.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(1)) }
            #expect(adaptor.append(buffer!, withPresentationTime: CMTime(value: CMTimeValue(i), timescale: 30)))
        }
        video.markAsFinished()
        await writer.finishWriting()
        #expect(writer.status == .completed)
        return url
    }

    private func wait(upTo seconds: Double = 8, until condition: () -> Bool) async throws -> Bool {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            if condition() { return true }
            try await Task.sleep(for: .milliseconds(50))
        }
        return condition()
    }

    private func isMoving(_ engine: WallpaperEngine) -> Bool {
        guard let player = engine.player, let item = player.currentItem else { return false }
        return player.timeControlStatus == .playing && item.status == .readyToPlay && item.currentTime().seconds > 0
    }

    @Test("The sound track is never played, so an audio device can't stop the wallpaper")
    func noSound() async throws {
        let url = try await makeVideoWithSound()
        defer { try? FileManager.default.removeItem(at: url) }
        #expect(try await AVURLAsset(url: url).loadTracks(withMediaType: .audio).count == 1)

        let engine = WallpaperEngine()
        defer { engine.setVideo(nil) }
        engine.setPlaying(true)
        engine.setVideo(url)
        #expect(try await wait { isMoving(engine) })
        let kinds = try #require(engine.player?.currentItem).tracks.compactMap { $0.assetTrack?.mediaType }
        #expect(kinds == [.video])
    }

    @Test("Keeps looping")
    func loops() async throws {
        let url = try await makeVideoWithSound()
        defer { try? FileManager.default.removeItem(at: url) }
        let engine = WallpaperEngine()
        defer { engine.setVideo(nil) }
        engine.setPlaying(true)
        engine.setVideo(url)
        #expect(try await wait { isMoving(engine) })
        let player = engine.player
        try await Task.sleep(for: .seconds(9)) // more passes than the looper's three copies
        #expect(isMoving(engine) || engine.player?.currentItem != nil)
        #expect(engine.player === player) // the same player all along: no restart was needed
    }

    @Test("Starts again by itself when macOS gives up on the video")
    func recovers() async throws {
        let url = try await makeVideoWithSound()
        defer { try? FileManager.default.removeItem(at: url) }
        let engine = WallpaperEngine()
        defer { engine.setVideo(nil) }
        engine.setPlaying(true)
        engine.setVideo(url)
        #expect(try await wait { isMoving(engine) })

        // What AVPlayerLooper leaves behind after a playback error: a player with an empty queue.
        engine.player?.removeAllItems()
        #expect(try await wait { isMoving(engine) })
    }

    @Test("A paused wallpaper stays paused after it recovers")
    func recoversPaused() async throws {
        let url = try await makeVideoWithSound()
        defer { try? FileManager.default.removeItem(at: url) }
        let engine = WallpaperEngine()
        defer { engine.setVideo(nil) }
        engine.setPlaying(true)
        engine.setVideo(url)
        #expect(try await wait { isMoving(engine) })
        engine.setPlaying(false)
        engine.player?.removeAllItems()
        #expect(try await wait { engine.player?.currentItem != nil })
        #expect(engine.player?.rate == 0)
        engine.setPlaying(true)
        #expect(try await wait { isMoving(engine) })
    }

    @Test("Removing the wallpaper leaves nothing playing")
    func removes() async throws {
        let url = try await makeVideoWithSound()
        defer { try? FileManager.default.removeItem(at: url) }
        let engine = WallpaperEngine()
        engine.setPlaying(true)
        engine.setVideo(url)
        engine.setVideo(nil) // while it may still be loading
        try await Task.sleep(for: .seconds(1.5))
        #expect(engine.player == nil)
    }

    @Test("A video that can't be read is tried a few times, more and more slowly")
    func givesUpSlowly() async throws {
        let engine = WallpaperEngine()
        defer { engine.setVideo(nil) }
        engine.setPlaying(true)
        engine.setVideo(URL(fileURLWithPath: "/nonexistent/livewall.mov"))
        try await Task.sleep(for: .seconds(2.5)) // tries at 0, 0.25, 0.75 and 1.75 s
        #expect((3...4).contains(engine.restarts))
    }
}
