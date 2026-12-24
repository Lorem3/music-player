import Foundation

/// QQ 音乐榜单只用于选曲：拉取榜单曲目后按歌名、歌手、时长在可用音源中逐首匹配，再交给电台播放。
public enum QQChartService {
    public static func songs(
        topID: Int,
        page: Int,
        limit: Int,
        sources: [MusicSource]
    ) async throws -> [Song] {
        guard limit > 0 else { return [] }
        let tracks = try await fetchTracks(topID: topID, page: page, limit: limit)
        guard !tracks.isEmpty else { return [] }
        let pool = SourceCatalog.fullAudioSources(sources.isEmpty ? [.kuwo, .kugou, .netease] : sources)

        var results = [Song?](repeating: nil, count: tracks.count)
        let batchSize = 5
        var start = 0
        while start < tracks.count {
            let end = min(start + batchSize, tracks.count)
            await withTaskGroup(of: (Int, Song?).self) { group in
                for index in start..<end {
                    let track = tracks[index]
                    group.addTask {
                        (index, await match(track, sources: pool))
                    }
                }
                for await (index, song) in group {
                    results[index] = song
                }
            }
            start = end
        }

        var seen = Set<String>()
        var songs: [Song] = []
        for song in results.compactMap({ $0 }) {
            let key = "\(song.source.rawValue)|\(song.identifier)"
            if seen.insert(key).inserted { songs.append(song) }
        }
        return songs
    }

    private static func match(_ track: QQPlaylistTrack, sources: [MusicSource]) async -> Song? {
        let query = TrackQuery(track: track)
        for source in sources {
            if let song = await TrackMatcher.matchOne(query, sources: [source], limit: 6) {
                return song
            }
        }
        return nil
    }

    private static func fetchTracks(topID: Int, page: Int, limit: Int) async throws -> [QQPlaylistTrack] {
        var components = URLComponents(string: "https://c.y.qq.com/v8/fcg-bin/fcg_v8_toplist_cp.fcg")!
        components.queryItems = [
            URLQueryItem(name: "topid", value: String(topID)),
            URLQueryItem(name: "format", value: "json"),
            URLQueryItem(name: "page", value: "detail"),
            URLQueryItem(name: "type", value: "top"),
            URLQueryItem(name: "inCharset", value: "utf8"),
            URLQueryItem(name: "outCharset", value: "utf-8"),
            URLQueryItem(name: "platform", value: "yqq.json"),
            URLQueryItem(name: "needNewCode", value: "0"),
            URLQueryItem(name: "song_begin", value: String(max(0, (page - 1) * limit))),
            URLQueryItem(name: "song_num", value: String(limit)),
        ]
        guard let url = components.url else { throw MusicError.badURL("QQ 榜单") }
        let json = try await HTTPClient.shared.json(
            url.absoluteString,
            headers: ["Referer": "https://y.qq.com/"]
        )
        guard intValue(json["code"]) == 0 else {
            throw MusicError.parseFailed("QQ 榜单 \(topID) 加载失败")
        }
        let list = json["songlist"] as? [[String: Any]] ?? []
        return list.compactMap { item in
            guard let data = item["data"] as? [String: Any] else { return nil }
            let name = stringValue(data["songname"] ?? data["name"])
            guard !name.isEmpty else { return nil }
            let singers = (data["singer"] as? [[String: Any]] ?? [])
                .compactMap { $0["name"] as? String }
                .joined(separator: " / ")
            let album = stringValue(data["albumname"] ?? (data["album"] as? [String: Any])?["name"])
            let duration = intValue(data["interval"])
            return QQPlaylistTrack(
                songName: TextUtils.decodeHTMLEntities(name),
                singers: TextUtils.decodeHTMLEntities(singers),
                album: TextUtils.decodeHTMLEntities(album),
                durationSeconds: duration > 0 ? duration : nil
            )
        }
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