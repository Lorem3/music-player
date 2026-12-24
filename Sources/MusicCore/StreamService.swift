import Foundation

public enum StreamService {
    public static func playbackAudio(song: Song, http: HTTPClient = .shared) async throws -> ResolvedAudio {
        if song.source == .qishui {
            return try await qishuiPlayback(song: song, http: http)
        }
        if song.source == .spotify {
            return try await SpotifyClient(http: http).resolveAudio(
                trackID: song.identifier,
                preview: song.payload.extra?["preview"],
                forPlayback: true
            )
        }
        return try await resolveAudio(song: song, http: http)
    }

    private static func qishuiPlayback(song: Song, http: HTTPClient) async throws -> ResolvedAudio {
        let client = QishuiClient(http: http)
        let trackID = song.payload.qishuiID
        let native: Result<ResolvedAudio, Error>
        do {
            guard let trackID else { throw MusicError.noDownloadURL("汽水音乐歌曲缺少 ID") }
            let audio = try await client.resolvePlayback(trackID: trackID, expectedSeconds: song.durationSeconds)
            if audio.isPreview {
                native = .success(audio)
            } else {
                let actual = try await QishuiAudioFallback.readDuration(QishuiAudioFallback.asset(for: audio))
                let expected = song.durationSeconds.flatMap { $0 > 0 ? $0 : nil } ?? audio.expectedDurationSeconds
                if let expected, expected > 0, !QishuiAudioFallback.matchesDuration(actual, expected: expected) {
                    guard actual < Double(expected) else {
                        throw MusicError.noDownloadURL("汽水音乐返回的音频与原曲时长不符")
                    }
                    var preview = ResolvedAudio(url: audio.url, format: audio.format, isPreview: true, headers: audio.headers, isHLS: audio.isHLS)
                    preview.expectedDurationSeconds = expected
                    native = .success(preview)
                } else {
                    try Task.checkCancellation()
                    return audio
                }
            }
        } catch {
            native = .failure(error)
        }

        try Task.checkCancellation()
        if AppPreferences.crossSourceFallback {
            var reference = song
            if (reference.durationSeconds ?? 0) <= 0 {
                reference.durationSeconds = (try? native.get())?.expectedDurationSeconds
                if reference.durationSeconds == nil, let trackID {
                    reference.durationSeconds = (try? await client.track(trackID: trackID))?.durationSeconds
                }
            }
            if let full = await QishuiAudioFallback.firstMatch(for: reference, attempt: { match, expected in
                var audio = try await resolveAudio(song: match, http: http)
                guard !audio.isPreview else { throw MusicError.noDownloadURL("候选音源仅提供试听") }
                try await QishuiAudioFallback.validateAudio(QishuiAudioFallback.asset(for: audio), expected: expected)
                audio.alternateSource = match.source
                return audio
            }) {
                try Task.checkCancellation()
                return full
            }
        }
        try Task.checkCancellation()
        return try native.get()
    }

    public static func resolveAudio(song: Song, http: HTTPClient = .shared) async throws -> ResolvedAudio {
        try await MusicProviderRegistry.resolveAudio(for: song)
    }
}
