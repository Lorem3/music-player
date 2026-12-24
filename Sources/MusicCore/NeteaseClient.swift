import Foundation

public struct NeteaseClient: Sendable {
    private let http: HTTPClient

    public init(http: HTTPClient = .shared) {
        self.http = http
    }

    private var headers: [String: String] {
        [
            "Referer": "https://music.163.com/",
            "Cookie": "appver=8.10.42; os=osx",
        ]
    }

    public func search(keyword: String, limit: Int) async throws -> [Song] {
        var components = URLComponents(string: "https://music.163.com/api/search/get/web")!
        components.queryItems = [
            URLQueryItem(name: "s", value: keyword),
            URLQueryItem(name: "type", value: "1"),
            URLQueryItem(name: "limit", value: String(max(limit, 1))),
            URLQueryItem(name: "offset", value: "0"),
        ]
        guard let url = components.url else { throw MusicError.badURL("网易云搜索") }
        let json = try await http.json(url.absoluteString, headers: headers)
        guard let result = json["result"] as? [String: Any],
              let songs = result["songs"] as? [[String: Any]] else {
            return []
        }
        var parsed: [Song] = songs.compactMap(Self.parseSearchItem)
        let ids = parsed.compactMap(\.payload.neteaseID)
        if !ids.isEmpty {
            let details = (try? await details(ids: ids)) ?? [:]
            for index in parsed.indices {
                guard let songID = parsed[index].payload.neteaseID, let detail = details[songID] else { continue }
                if let cover = detail.cover { parsed[index].coverURL = cover }
                if let duration = detail.duration { parsed[index].durationSeconds = duration }
                if !detail.album.isEmpty { parsed[index].album = detail.album }
                if !detail.singers.isEmpty { parsed[index].singers = detail.singers }
            }
        }
        return parsed
    }

    private static func parseSearchItem(_ item: [String: Any]) -> Song? {
        let songID = (item["id"] as? NSNumber)?.stringValue ?? (item["id"] as? String)
        guard let songID, !songID.isEmpty else { return nil }
        let name = item["name"] as? String ?? ""
        guard !name.isEmpty else { return nil }
        let artists = item["artists"] as? [[String: Any]] ?? []
        let singers = artists.compactMap { $0["name"] as? String }.joined(separator: "/")
        let album = (item["album"] as? [String: Any])?["name"] as? String ?? ""
        let durationMS = (item["duration"] as? NSNumber)?.doubleValue
        let duration = durationMS.map { Int($0 / 1000) }
        let fee = (item["fee"] as? NSNumber)?.intValue ?? 0
        return Song(
            source: .netease,
            songName: TextUtils.decodeHTMLEntities(name),
            singers: TextUtils.decodeHTMLEntities(singers),
            album: TextUtils.decodeHTMLEntities(album),
            identifier: songID,
            format: "MP3",
            fileSizeBytes: nil,
            durationSeconds: duration,
            coverURL: nil,
            vipOnly: fee == 1 ? true : nil,
            payload: SongPayload(neteaseID: songID)
        )
    }

    private struct TrackDetail {
        var cover: URL?
        var duration: Int?
        var album: String
        var singers: String
    }

    private func details(ids: [String]) async throws -> [String: TrackDetail] {
        var result: [String: TrackDetail] = [:]
        for chunk in ids.chunked(size: 50) {
            let payload = "[" + chunk.map { "{\"id\":\($0)}" }.joined(separator: ",") + "]"
            let json = try await http.json(
                "https://music.163.com/api/v3/song/detail",
                method: "POST",
                headers: headers,
                form: ["c": payload]
            )
            guard let songs = json["songs"] as? [[String: Any]] else { continue }
            for song in songs {
                guard let songID = (song["id"] as? NSNumber)?.stringValue else { continue }
                let albumObject = song["al"] as? [String: Any] ?? [:]
                let artists = song["ar"] as? [[String: Any]] ?? []
                let durationMS = (song["dt"] as? NSNumber)?.doubleValue
                result[songID] = TrackDetail(
                    cover: CoverArt.highRes((albumObject["picUrl"] as? String).flatMap { $0.hasPrefix("http") ? URL(string: $0) : nil }),
                    duration: durationMS.map { Int($0 / 1000) },
                    album: albumObject["name"] as? String ?? "",
                    singers: artists.compactMap { $0["name"] as? String }.joined(separator: "/")
                )
            }
        }
        return result
    }

    public func playlist(id: String, maxSongs: Int = 1000) async throws -> [Song] {
        var components = URLComponents(string: "https://music.163.com/api/v6/playlist/detail")!
        components.queryItems = [
            URLQueryItem(name: "id", value: id),
            URLQueryItem(name: "n", value: "1000"),
        ]
        guard let url = components.url else { return [] }
        let json = try await http.json(url.absoluteString, headers: headers)
        guard let playlist = json["playlist"] as? [String: Any] else {
            throw MusicError.parseFailed("未获取到歌单详情")
        }
        let tracks = playlist["tracks"] as? [[String: Any]] ?? []
        var songs: [Song] = []
        for track in tracks {
            if let song = Self.parsePlaylistTrack(track) { songs.append(song) }
            if songs.count >= maxSongs { break }
        }
        if songs.isEmpty {
            let trackIds = playlist["trackIds"] as? [[String: Any]] ?? []
            let ids = trackIds.compactMap { ($0["id"] as? NSNumber)?.stringValue }
            if !ids.isEmpty {
                let chunk = Array(ids.prefix(maxSongs))
                let payload = "[" + chunk.map { "{\"id\":\($0)}" }.joined(separator: ",") + "]"
                let detailJSON = try await http.json(
                    "https://music.163.com/api/v3/song/detail",
                    method: "POST",
                    headers: headers,
                    form: ["c": payload]
                )
                let detailSongs = detailJSON["songs"] as? [[String: Any]] ?? []
                songs = detailSongs.compactMap(Self.parsePlaylistTrack)
            }
        }
        return songs
    }

    private static func parsePlaylistTrack(_ track: [String: Any]) -> Song? {
        let songID = (track["id"] as? NSNumber)?.stringValue ?? (track["id"] as? String)
        guard let songID, !songID.isEmpty else { return nil }
        let name = track["name"] as? String ?? ""
        guard !name.isEmpty else { return nil }
        let artists = track["ar"] as? [[String: Any]] ?? track["artists"] as? [[String: Any]] ?? []
        let singers = artists.compactMap { $0["name"] as? String }.joined(separator: "/")
        let albumObject = track["al"] as? [String: Any] ?? track["album"] as? [String: Any] ?? [:]
        let album = albumObject["name"] as? String ?? ""
        let coverString = albumObject["picUrl"] as? String ?? ""
        let durationMS = (track["dt"] as? NSNumber)?.doubleValue ?? (track["duration"] as? NSNumber)?.doubleValue
        return Song(
            source: .netease,
            songName: TextUtils.decodeHTMLEntities(name),
            singers: TextUtils.decodeHTMLEntities(singers),
            album: TextUtils.decodeHTMLEntities(album),
            identifier: songID,
            format: "MP3",
            fileSizeBytes: nil,
            durationSeconds: durationMS.map { Int($0 / 1000) },
            coverURL: CoverArt.highRes(coverString.hasPrefix("http") ? URL(string: coverString) : nil),
            payload: SongPayload(neteaseID: songID)
        )
    }

    public func resolveDownloadURL(neteaseID: String) throws -> URL {
        guard let url = URL(string: "https://music.163.com/song/media/outer/url?id=\(neteaseID).mp3") else {
            throw MusicError.badURL("网易云 \(neteaseID)")
        }
        return url
    }

    public func lyric(neteaseID: String) async throws -> String? {
        let url = "https://music.163.com/api/song/lyric?id=\(neteaseID)&lv=1&kv=1&tv=-1"
        let json = try await http.json(url, headers: headers)
        guard let lrc = json["lrc"] as? [String: Any],
              let text = lrc["lyric"] as? String else { return nil }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty || trimmed.contains("纯音乐") || trimmed.contains("此歌曲为没有填词的纯音乐") {
            return nil
        }
        return text
    }
}

extension Array {
    func chunked(size: Int) -> [[Element]] {
        guard size > 0 else { return [self] }
        return stride(from: 0, to: count, by: size).map {
            Array(self[$0..<Swift.min($0 + size, count)])
        }
    }
}
