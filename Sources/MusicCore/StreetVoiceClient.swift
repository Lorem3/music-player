import Foundation

public struct StreetVoiceClient: Sendable {
    private let http: HTTPClient

    public init(http: HTTPClient = .shared) {
        self.http = http
    }

    private var headers: [String: String] {
        [
            "Referer": "https://streetvoice.com/",
            "Origin": "https://streetvoice.com",
            "Accept": "application/json, text/plain, */*",
        ]
    }

    public func search(keyword: String, limit: Int) async throws -> [Song] {
        let target = max(limit, 1)
        var songs: [Song] = []
        var offset = 0
        while songs.count < target, offset < 200 {
            var components = URLComponents(string: "https://streetvoice.com/api/v5/search/")!
            components.queryItems = [
                URLQueryItem(name: "q", value: keyword),
                URLQueryItem(name: "type", value: "song"),
                URLQueryItem(name: "limit", value: String(min(target - songs.count, 50))),
                URLQueryItem(name: "offset", value: String(offset)),
            ]
            guard let url = components.url else { throw MusicError.badURL("街声搜索") }
            let (data, _) = try await http.request(url, headers: headers)
            guard let json = Self.jsonObject(data),
                  let results = json["results"] as? [[String: Any]], !results.isEmpty else { break }
            for item in results {
                if let song = Self.parseSearchItem(item) { songs.append(song) }
                if songs.count >= target { break }
            }
            offset += results.count
            if let next = json["next"] as? String, next.isEmpty { break }
            if results.count < 10 { break }
        }
        return songs
    }

    private static func parseSearchItem(_ item: [String: Any]) -> Song? {
        guard let songID = string(item["id"]), !songID.isEmpty else { return nil }
        if let blocked = item["is_blocked"] as? Bool, blocked { return nil }
        if let enabled = item["enable"] as? Bool, !enabled { return nil }
        if let isPublic = item["public"] as? Bool, !isPublic { return nil }
        let name = decode(string(item["name"]) ?? "")
        guard !name.isEmpty else { return nil }
        let user = item["user"] as? [String: Any] ?? [:]
        let artist = decode(string(user["name"]) ?? string(user["nickname"]) ?? string(user["username"]) ?? "")
        let album = decode((item["album"] as? [String: Any]).flatMap { string($0["name"]) } ?? "")
        let exclusive = item["exclusive"] as? Bool ?? false
        return Song(
            source: .streetVoice,
            songName: name,
            singers: artist,
            album: album,
            identifier: songID,
            format: "MP3",
            fileSizeBytes: nil,
            durationSeconds: int(item["length"]),
            coverURL: (string(item["image"]) ?? "").hasPrefix("http") ? URL(string: string(item["image"])!) : nil,
            vipOnly: exclusive ? true : nil,
            payload: SongPayload(extra: ["streetVoiceID": songID]),
            quality: .high,
            bitrateKbps: 192
        )
    }

    public func resolveStream(songID: String) async throws -> ResolvedAudio {
        let pageURL = "https://streetvoice.com/songs/\(songID)/"
        _ = try? await http.request(URL(string: pageURL)!, headers: ["Referer": "https://streetvoice.com/"])
        var requestHeaders = headers
        requestHeaders["Referer"] = pageURL
        if let cookie = HTTPCookieStorage.shared.cookies(for: URL(string: "https://streetvoice.com")!)?
            .first(where: { $0.name == "csrftoken" }) {
            requestHeaders["X-CSRFToken"] = cookie.value
        }
        guard let url = URL(string: "https://streetvoice.com/api/v5/song/\(songID)/hls/file/") else {
            throw MusicError.badURL("街声取流")
        }
        let (data, _) = try await http.request(url, method: "POST", headers: requestHeaders)
        guard let json = Self.jsonObject(data),
              let file = json["file"] as? String, file.hasPrefix("http"),
              let streamURL = URL(string: file) else {
            throw MusicError.noDownloadURL("街声未返回播放地址")
        }
        return ResolvedAudio(
            url: streamURL,
            format: "MP3",
            fileSizeBytes: nil,
            headers: ["Referer": "https://streetvoice.com/", "User-Agent": HTTPClient.userAgent],
            isHLS: true,
            quality: .high
        )
    }

    public func lyric(songID: String) async throws -> String? {
        guard let url = URL(string: "https://streetvoice.com/api/v5/song/\(songID)/") else { return nil }
        let (data, _) = try await http.request(url, headers: headers)
        guard let json = Self.jsonObject(data),
              let isLRC = json["lyrics_is_lrc"] as? Bool, isLRC,
              let lyrics = json["lyrics"] as? String, !lyrics.isEmpty else {
            return nil
        }
        let cleaned = lyrics
            .replacingOccurrences(of: "\u{001F}", with: "")
            .replacingOccurrences(of: "\u{0008}", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? nil : cleaned
    }

    private static func jsonObject(_ data: Data) -> [String: Any]? {
        if let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            return object
        }
        guard let text = String(data: data, encoding: .utf8) else { return nil }
        let cleaned = String(text.unicodeScalars.filter { $0.value >= 0x20 || $0.value == 0x0A || $0.value == 0x09 || $0.value == 0x0D })
        return try? JSONSerialization.jsonObject(with: Data(cleaned.utf8)) as? [String: Any]
    }

    private static func decode(_ text: String) -> String {
        TextUtils.decodeHTMLEntities(text).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func string(_ value: Any?) -> String? {
        if let text = value as? String, !text.isEmpty { return text }
        if let number = value as? NSNumber { return number.stringValue }
        return nil
    }

    private static func int(_ value: Any?) -> Int? {
        if let number = value as? NSNumber { return number.intValue }
        if let text = value as? String { return Int(text) }
        return nil
    }
}