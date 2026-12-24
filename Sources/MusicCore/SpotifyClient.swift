import Foundation

public struct SpotifyClient: Sendable {
    private let http: HTTPClient

    public init(http: HTTPClient = .shared) {
        self.http = http
    }

    public func search(keyword: String, limit: Int) async throws -> [Song] {
        let query = keyword.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? keyword
        let json = try await request("https://api.spotify.com/v1/search?q=\(query)&type=track&limit=\(max(limit, 10))&market=US")
        guard let tracks = (json["tracks"] as? [String: Any])?["items"] as? [[String: Any]] else {
            throw MusicError.parseFailed("Spotify 搜索响应异常")
        }
        return tracks.prefix(limit).compactMap(makeSong)
    }

    public func resolveAudio(trackID: String, preview: String?, forPlayback: Bool = false) async throws -> ResolvedAudio {
        if let full = try? await resolveFullAudio(trackID: trackID, forPlayback: forPlayback) {
            return full
        }
        if let url = try? await officialPreview(trackID: trackID) {
            return ResolvedAudio(
                url: url,
                format: "MP3",
                isPreview: true,
                headers: ["User-Agent": AggregatorSupport.browserUA],
                quality: .low
            )
        }
        var raw = preview ?? ""
        if raw.isEmpty {
            let json = try await request("https://api.spotify.com/v1/tracks/\(trackID)?market=US")
            raw = AggregatorSupport.stringValue(json["preview_url"]) ?? ""
        }
        guard let url = URL(string: raw) else {
            throw MusicError.noDownloadURL("Spotify 该曲目没有试听片段")
        }
        return ResolvedAudio(
            url: url,
            format: "MP3",
            isPreview: true,
            headers: ["User-Agent": AggregatorSupport.browserUA],
            quality: .low
        )
    }

    /// 播放要求直链支持 Range，spotsaver 的隧道地址不支持，因此播放时把 musicfab 提到最前。
    private func resolveFullAudio(trackID: String, forPlayback: Bool) async throws -> ResolvedAudio {
        var parsers: [(String, (String) async throws -> ResolvedAudio)] = [
            ("spotsaver", resolveViaSpotsaver),
            ("musicfab", resolveViaMusicfab),
        ]
        if forPlayback {
            parsers = parsers.filter { $0.0 == "musicfab" } + parsers.filter { $0.0 != "musicfab" }
        }
        // MDL_SPOTIFY_PARSER 可指定首选解析站，便于逐个验证备用链；none 表示全部跳过
        let preferred = ProcessInfo.processInfo.environment["MDL_SPOTIFY_PARSER"]
        let ordered = preferred == "none" ? [] : preferred.map { name in
            parsers.filter { $0.0 == name } + parsers.filter { $0.0 != name }
        } ?? parsers
        var lastError: Error = MusicError.noDownloadURL("Spotify 解析站均不可用")
        for (_, parser) in ordered {
            do {
                return try await parser(trackID)
            } catch {
                lastError = error
            }
        }
        throw lastError
    }

    /// 官方 30 秒试听：从 embed 页取直链，不占 api.spotify.com 的匿名配额。
    private func officialPreview(trackID: String) async throws -> URL? {
        let data = try await http.data(
            "https://open.spotify.com/embed/track/\(trackID)",
            headers: ["User-Agent": AggregatorSupport.browserUA]
        )
        let html = String(data: data, encoding: .utf8) ?? ""
        guard let match = html.range(of: "\"audioPreview\":{\"url\":\""),
              let end = html[match.upperBound...].firstIndex(of: "\"") else { return nil }
        return URL(string: String(html[match.upperBound..<end]))
    }

    private func resolveViaSpotsaver(_ trackID: String) async throws -> ResolvedAudio {
        let headers = [
            "Referer": "https://spotsaver.net/results/",
            "Accept": "*/*",
        ]
        let meta = try await http.json(
            "https://spotsaver.net/api/spotify/?url=https://open.spotify.com/track/\(trackID)",
            headers: headers
        )
        guard let item = (meta["items"] as? [[String: Any]])?.first else {
            throw MusicError.noDownloadURL("spotsaver 未返回曲目")
        }
        let title = AggregatorSupport.stringValue(item["title"]) ?? ""
        let artist = AggregatorSupport.stringValue(item["artist"]) ?? ""
        let matched = try await http.json(
            "https://spotsaver.net/api/get-id/",
            method: "POST",
            headers: headers,
            json: ["title": title, "artist": artist]
        )
        guard let videoID = AggregatorSupport.stringValue(matched["videoId"]), !videoID.isEmpty else {
            throw MusicError.noDownloadURL("spotsaver 未匹配到音频")
        }
        let candidates = matched["candidateIds"] as? [String] ?? []
        let job = try await http.json(
            "https://spotsaver.net/api/download/",
            method: "POST",
            headers: headers,
            json: [
                "videoId": videoID,
                "candidateIds": candidates,
                "format": "mp3",
                "title": artist.isEmpty ? title : "\(title) - \(artist)",
            ]
        )
        guard let raw = AggregatorSupport.stringValue(job["downloadUrl"]) ?? AggregatorSupport.stringValue(job["mediaUrl"]),
              let url = URL(string: raw) else {
            throw MusicError.noDownloadURL("spotsaver 未返回下载地址")
        }
        let size = AggregatorSupport.intValue(job["filesize"]).map(Int64.init)
        return ResolvedAudio(
            url: url,
            format: "MP3",
            fileSizeBytes: size,
            headers: ["User-Agent": AggregatorSupport.browserUA, "Referer": "https://spotsaver.net/"],
            quality: .high
        )
    }

    private func resolveViaMusicfab(_ trackID: String) async throws -> ResolvedAudio {
        let headers = [
            "Origin": "https://musicfab.io",
            "Referer": "https://musicfab.io/",
            "Accept": "application/json",
        ]
        let json = try await http.json(
            "https://musicfab.io/api/spotify/",
            method: "POST",
            headers: headers,
            json: ["url": "https://open.spotify.com/track/\(trackID)"]
        )
        guard let path = (json["data"] as? [String: Any])
            .flatMap({ $0["metadata"] as? [String: Any] })
            .flatMap({ AggregatorSupport.stringValue($0["download"]) }),
            let url = AggregatorSupport.resolveRelative("https://musicfab.io", path) else {
            throw MusicError.noDownloadURL("musicfab 未返回下载地址")
        }
        return ResolvedAudio(
            url: url,
            format: "MP3",
            headers: ["User-Agent": AggregatorSupport.browserUA, "Referer": "https://musicfab.io/"],
            quality: .standard
        )
    }

    public func track(id: String) async throws -> Song? {
        let json = try await request("https://api.spotify.com/v1/tracks/\(id)?market=US")
        return makeSong(json)
    }

    private func request(_ urlString: String) async throws -> [String: Any] {
        guard let token = ProcessInfo.processInfo.environment["MDL_SPOTIFY_ACCESS_TOKEN"], !token.isEmpty else {
            throw MusicError.parseFailed("Spotify 搜索需要自行配置 MDL_SPOTIFY_ACCESS_TOKEN，或切换其他音源")
        }
        let data = try await http.data(urlString, headers: ["Authorization": "Bearer \(token)"])
        guard let json = AggregatorSupport.decodeJSON(data) as? [String: Any] else {
            throw MusicError.parseFailed("Spotify 响应解析失败")
        }
        return json
    }

    private func makeSong(_ item: [String: Any]) -> Song? {
        guard let trackID = AggregatorSupport.stringValue(item["id"]),
              let title = AggregatorSupport.stringValue(item["name"]),
              !title.isEmpty else { return nil }
        let artists = AggregatorSupport.joinArtists(item["artists"])
        let album = item["album"] as? [String: Any]
        let cover = (album?["images"] as? [[String: Any]])?.last.flatMap { AggregatorSupport.stringValue($0["url"]) }
        let durationMS = AggregatorSupport.intValue(item["duration_ms"]) ?? 0
        let preview = AggregatorSupport.stringValue(item["preview_url"]) ?? ""
        return Song(
            id: "spotify-\(trackID)",
            source: .spotify,
            songName: AggregatorSupport.clean(title),
            singers: artists.isEmpty ? "未知歌手" : artists,
            album: AggregatorSupport.clean(AggregatorSupport.stringValue(album?["name"]) ?? ""),
            identifier: trackID,
            format: "MP3",
            durationSeconds: durationMS > 0 ? Int(Double(durationMS) / 1000) : nil,
            coverURL: cover.flatMap { URL(string: $0) },
            payload: SongPayload(extra: ["preview": preview]),
            quality: nil
        )
    }
}
