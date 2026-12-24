import AVFoundation
import Foundation
import Testing
@testable import MusicCore

struct QishuiAudioFallbackTests {
    @Test func rejectsCoversDifferentVersionsAndShortCandidates() async throws {
        let original = song("original", source: .qishui, artists: "甲 / 乙", album: "原专辑")
        let preview = song("preview", artists: "乙、甲", album: "原专辑", duration: nil)
        let full = song("full", artists: "甲，乙", album: "精选集", duration: 58)
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) }
        let previewURL = try waveFile(in: directory, name: "preview", seconds: 25)
        let fullURL = try waveFile(in: directory, name: "full", seconds: 58)

        var attempted: [String] = []
        let result = await QishuiAudioFallback.firstMatch(for: original, sources: [.kuwo, .kugou], search: { source, _, _ in
            if source == .kuwo { throw MusicError.noDownloadURL("音源暂不可用") }
            return [
                song("cover", artists: "丙"),
                song("solo", artists: "甲"),
                song("live", title: "歌曲（现场版）", artists: "甲/乙"),
                song("short", artists: "甲/乙", duration: 30),
                full,
                preview,
            ]
        }, attempt: { candidate, expected in
            attempted.append(candidate.identifier)
            let url = candidate.identifier == preview.identifier ? previewURL : fullURL
            try await QishuiAudioFallback.validateAudio(AVURLAsset(url: url), expected: expected)
            return candidate.identifier
        })

        #expect(result == "full")
        #expect(attempted == ["preview", "full"])
    }

    @Test func rejectsUnreadableMediaEvenWhenDurationIsUnknown() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).m4a")
        try Data("This is text, not audio.".utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        await #expect(throws: MusicError.self) {
            try await QishuiAudioFallback.validateAudio(AVURLAsset(url: url), expected: nil)
        }
    }

    @Test func readsSharePagePreviewDurationInSecondsAndMilliseconds() {
        func page(duration: Int, segment: Int) -> String {
            """
            <script>window._ROUTER_DATA={"loaderData":{"track_page":{
                "trackInfo":{"duration":60000},
                "audioWithLyricsOption":{"url":"https://example.test/audio.m4a","duration":\(duration),"offsetDuration":\(segment)}
            }}};</script>
            """
        }
        let preview = QishuiClient.shareAudio(from: page(duration: 60, segment: 25), expectedSeconds: 0)
        #expect(preview?.isPreview == true)
        #expect(preview?.expectedDurationSeconds == 60)
        #expect(QishuiClient.shareAudio(from: page(duration: 60_000, segment: 25_000), expectedSeconds: 60)?.isPreview == true)
        #expect(QishuiClient.shareAudio(from: page(duration: 60_000, segment: 60_000), expectedSeconds: 60)?.isPreview == false)
    }

    private func song(
        _ id: String, source: MusicSource = .kugou, title: String = "歌曲",
        artists: String, album: String = "", duration: Int? = 60
    ) -> Song {
        Song(source: source, songName: title, singers: artists, album: album, identifier: id, durationSeconds: duration)
    }

    private func waveFile(in directory: URL, name: String, seconds: Int) throws -> URL {
        let url = directory.appendingPathComponent(name).appendingPathExtension("wav")
        let format = try #require(AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 8_000, channels: 1, interleaved: true))
        let frames = AVAudioFrameCount(8_000 * seconds)
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames))
        buffer.frameLength = frames
        let samples = try #require(buffer.int16ChannelData?[0])
        samples.update(repeating: 0, count: Int(frames))
        let file = try AVAudioFile(forWriting: url, settings: format.settings, commonFormat: .pcmFormatInt16, interleaved: true)
        try file.write(from: buffer)
        return url
    }
}
