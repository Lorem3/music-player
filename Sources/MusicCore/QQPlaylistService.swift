import Foundation

public struct QQPlaylistTrack: Sendable, Hashable {
    public let songName: String
    public let singers: String
    public let album: String
    public let durationSeconds: Int?

    public init(songName: String, singers: String, album: String = "", durationSeconds: Int? = nil) {
        self.songName = songName
        self.singers = singers
        self.album = album
        self.durationSeconds = durationSeconds
    }
}

public struct QQPlaylistInfo: Sendable {
    public let id: String
    public let title: String
    public let coverURL: URL?
    public let tracks: [QQPlaylistTrack]

    public init(id: String, title: String, coverURL: URL?, tracks: [QQPlaylistTrack]) {
        self.id = id
        self.title = title
        self.coverURL = coverURL
        self.tracks = tracks
    }
}

public struct QQPlaylistMatch: Sendable {
    public let songs: [Song]
    public let unmatched: [QQPlaylistTrack]

    public init(songs: [Song], unmatched: [QQPlaylistTrack]) {
        self.songs = songs
        self.unmatched = unmatched
    }
}

public enum QQPlaylistService {
    public static func isQQPlaylistLink(_ urlString: String) -> Bool {
        let lower = urlString.lowercased()
        guard lower.contains("qq.com") else { return false }
        return lower.contains("playlist") || lower.contains("taoge") || lower.contains("disstid=")
    }

    public static func extractID(from urlString: String) -> String? {
        let patterns = ["playlist/(\\d+)", "disstid=(\\d+)", "[?&]id=(\\d+)"]
        for pattern in patterns {
            if let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
               let match = regex.firstMatch(in: urlString, range: NSRange(urlString.startIndex..., in: urlString)),
               match.numberOfRanges > 1,
               let range = Range(match.range(at: 1), in: urlString) {
                return String(urlString[range])
            }
        }
        return nil
    }

    public static func fetch(urlString: String, maxSongs: Int = 1000) async throws -> QQPlaylistInfo {
        guard let id = extractID(from: urlString) else {
            throw MusicError.parseFailed("无法从链接中提取 QQ 歌单 ID，请使用形如 https://y.qq.com/n/ryqq/playlist/123456 的链接")
        }
        let http = HTTPClient.shared
        let headers = ["Referer": "https://y.qq.com/"]
        let pageSize = 100
        var tracks: [QQPlaylistTrack] = []
        var title = ""
        var cover: URL?
        var total = 0
        var begin = 0

        while tracks.count < maxSongs {
            var components = URLComponents(string: "https://c.y.qq.com/qzone/fcg-bin/fcg_ucc_getcdinfo_byids_cp.fcg")!
            components.queryItems = [
                URLQueryItem(name: "type", value: "1"),
                URLQueryItem(name: "json", value: "1"),
                URLQueryItem(name: "utf8", value: "1"),
                URLQueryItem(name: "onlysong", value: "0"),
                URLQueryItem(name: "new_format", value: "1"),
                URLQueryItem(name: "disstid", value: id),
                URLQueryItem(name: "song_begin", value: String(begin)),
                URLQueryItem(name: "song_num", value: String(pageSize)),
                URLQueryItem(name: "format", value: "json"),
                URLQueryItem(name: "inCharset", value: "utf8"),
                URLQueryItem(name: "outCharset", value: "utf-8"),
                URLQueryItem(name: "notice", value: "0"),
                URLQueryItem(name: "platform", value: "yqq.json"),
                URLQueryItem(name: "needNewCode", value: "0"),
                URLQueryItem(name: "g_tk", value: "5381"),
            ]
            guard let url = components.url else { throw MusicError.badURL("QQ 歌单") }
            let json = try await http.json(url.absoluteString, headers: headers)
            guard let list = json["cdlist"] as? [[String: Any]], let cd = list.first else {
                throw MusicError.parseFailed("QQ 歌单 \(id) 不存在或无法访问，可能是私密歌单或链接已失效")
            }
            if title.isEmpty {
                title = TextUtils.decodeHTMLEntities(Self.stringValue(cd["dissname"]))
                if let logo = cd["logo"] as? String, logo.hasPrefix("http") {
                    cover = URL(string: logo)
                }
            }
            total = Self.intValue(cd["songnum"])
            guard let songList = cd["songlist"] as? [[String: Any]], !songList.isEmpty else { break }
            for item in songList {
                if let track = Self.parseTrack(item) {
                    tracks.append(track)
                    if tracks.count >= maxSongs { break }
                }
            }
            if songList.count < pageSize { break }
            begin += pageSize
            if begin >= total { break }
        }

        if tracks.isEmpty {
            throw MusicError.parseFailed("歌单 \(id) 没有解析到歌曲，可能是私密歌单或链接已失效")
        }
        return QQPlaylistInfo(
            id: id,
            title: title.isEmpty ? "QQ 歌单 \(id)" : title,
            coverURL: cover,
            tracks: tracks
        )
    }

    public static func match(
        tracks: [QQPlaylistTrack],
        sources: [MusicSource],
        perSourceLimit: Int = 8,
        progress: (@Sendable (Int, Int) async -> Void)? = nil
    ) async -> QQPlaylistMatch {
        guard !tracks.isEmpty, !sources.isEmpty else {
            return QQPlaylistMatch(songs: [], unmatched: tracks)
        }
        var results = [Song?](repeating: nil, count: tracks.count)
        var completed = 0
        let batchSize = 4
        var start = 0
        while start < tracks.count {
            let end = min(start + batchSize, tracks.count)
            await withTaskGroup(of: (Int, Song?).self) { group in
                for index in start..<end {
                    let track = tracks[index]
                    group.addTask {
                        (index, await matchOne(track, sources: sources, limit: perSourceLimit))
                    }
                }
                for await (index, song) in group {
                    results[index] = song
                    completed += 1
                    if let progress {
                        await progress(completed, tracks.count)
                    }
                }
            }
            start = end
        }

        var seen = Set<String>()
        var songs: [Song] = []
        var unmatched: [QQPlaylistTrack] = []
        for (index, track) in tracks.enumerated() {
            if let song = results[index] {
                let key = "\(song.source.rawValue)|\(song.identifier)"
                if seen.insert(key).inserted {
                    songs.append(song)
                }
            } else {
                unmatched.append(track)
            }
        }
        return QQPlaylistMatch(songs: songs, unmatched: unmatched)
    }

    private static func matchOne(_ track: QQPlaylistTrack, sources: [MusicSource], limit: Int) async -> Song? {
        await TrackMatcher.matchOne(TrackQuery(track: track), sources: sources, limit: limit)
    }

    private static func parseTrack(_ item: [String: Any]) -> QQPlaylistTrack? {
        var name = stringValue(item["name"])
        if name.isEmpty {
            name = stringValue(item["title"])
        }
        guard !name.isEmpty else { return nil }
        let singers = (item["singer"] as? [[String: Any]] ?? [])
            .compactMap { $0["name"] as? String }
            .joined(separator: " / ")
        let album = (item["album"] as? [String: Any])?["name"] as? String ?? ""
        let duration = intValue(item["interval"])
        return QQPlaylistTrack(
            songName: TextUtils.decodeHTMLEntities(name),
            singers: TextUtils.decodeHTMLEntities(singers),
            album: TextUtils.decodeHTMLEntities(album),
            durationSeconds: duration > 0 ? duration : nil
        )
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