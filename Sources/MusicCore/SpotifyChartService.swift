import Foundation

/// Spotify 榜单只用于选曲：读取公开歌单的曲目元数据，再按歌名、歌手、时长在可用音源中匹配播放版本。
/// Spotify 音频受 DRM 保护，不解析也不下载。
public enum SpotifyChartService {
    public static func songs(
        playlistID: String,
        page: Int,
        limit: Int,
        sources: [MusicSource]
    ) async throws -> [Song] {
        guard limit > 0 else { return [] }
        let tracks = try await fetchTracks(playlistID: playlistID)
        guard !tracks.isEmpty else { return [] }

        let start = max(0, (page - 1) * limit)
        guard start < tracks.count else { return [] }
        let pageTracks = Array(tracks.dropFirst(start).prefix(limit))
        let pool = SourceCatalog.fullAudioSources(sources.isEmpty ? [.kuwo, .kugou, .netease] : sources)

        var results = [Song?](repeating: nil, count: pageTracks.count)
        let batchSize = 5
        var batchStart = 0
        while batchStart < pageTracks.count {
            let end = min(batchStart + batchSize, pageTracks.count)
            await withTaskGroup(of: (Int, Song?).self) { group in
                for index in batchStart..<end {
                    let track = pageTracks[index]
                    group.addTask {
                        (index, await match(track, sources: pool))
                    }
                }
                for await (index, song) in group {
                    results[index] = song
                }
            }
            batchStart = end
        }

        var seen = Set<String>()
        var songs: [Song] = []
        for song in results.compactMap({ $0 }) {
            let key = "\(song.source.rawValue)|\(song.identifier)"
            if seen.insert(key).inserted { songs.append(song) }
        }
        return songs
    }

    private struct ChartTrack {
        let songName: String
        let singers: String
        let durationSeconds: Int?
    }

    private static func match(_ track: ChartTrack, sources: [MusicSource]) async -> Song? {
        let query = TrackQuery(
            songName: track.songName,
            singers: track.singers,
            durationSeconds: track.durationSeconds
        )
        for source in sources {
            if let song = await TrackMatcher.matchOne(query, sources: [source], limit: 6) {
                return song
            }
        }
        return nil
    }

    private static let nextDataRegex = try! NSRegularExpression(
        pattern: "<script[^>]*id=\"__NEXT_DATA__\"[^>]*>(.*?)</script>",
        options: [.dotMatchesLineSeparators]
    )

    private static func fetchTracks(playlistID: String) async throws -> [ChartTrack] {
        let url = "https://open.spotify.com/embed/playlist/\(playlistID)"
        let html = try await HTTPClient.shared.text(
            url,
            headers: [
                "Accept": "text/html,application/xhtml+xml",
                "Referer": "https://open.spotify.com/",
            ]
        )
        let range = NSRange(html.startIndex..<html.endIndex, in: html)
        guard let match = nextDataRegex.firstMatch(in: html, range: range),
              let jsonRange = Range(match.range(at: 1), in: html),
              let data = String(html[jsonRange]).data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data),
              let root = object as? [String: Any],
              let props = root["props"] as? [String: Any],
              let pageProps = props["pageProps"] as? [String: Any],
              let state = pageProps["state"] as? [String: Any],
              let payload = state["data"] as? [String: Any],
              let entity = payload["entity"] as? [String: Any],
              let items = entity["trackList"] as? [[String: Any]] else {
            throw MusicError.parseFailed("Spotify 榜单 \(playlistID) 解析失败")
        }

        var seen = Set<String>()
        var tracks: [ChartTrack] = []
        for item in items {
            let songName = stringValue(item["title"]).trimmingCharacters(in: .whitespacesAndNewlines)
            let singers = stringValue(item["subtitle"]).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !songName.isEmpty, !singers.isEmpty else { continue }

            let uri = stringValue(item["uri"])
            let key = uri.isEmpty ? "\(songName.lowercased())|\(singers.lowercased())" : uri
            guard seen.insert(key).inserted else { continue }

            let milliseconds = intValue(item["duration"])
            tracks.append(
                ChartTrack(
                    songName: TextUtils.decodeHTMLEntities(songName),
                    singers: TextUtils.decodeHTMLEntities(singers),
                    durationSeconds: milliseconds > 0 ? max(1, milliseconds / 1000) : nil
                )
            )
        }
        return tracks
    }

    private static func stringValue(_ value: Any?) -> String {
        if let string = value as? String { return string }
        if let number = value as? NSNumber { return number.stringValue }
        return ""
    }

    private static func intValue(_ value: Any?) -> Int {
        if let number = value as? NSNumber { return number.intValue }
        if let string = value as? String { return Int(string) ?? 0 }
        return 0
    }
}