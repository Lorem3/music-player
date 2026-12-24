import Foundation

public struct SoundCloudClient: Sendable {
    private let http: HTTPClient

    public init(http: HTTPClient = .shared) {
        self.http = http
    }

    public func search(keyword: String, limit: Int) async throws -> [Song] {
        let count = max(limit, 1)
        let clientID = try await SoundCloudSession.shared.clientID(http: http)
        let fetchLimit = min(60, max(count * 4, 20))
        var components = URLComponents(string: "https://api-v2.soundcloud.com/search/tracks")!
        components.queryItems = [
            URLQueryItem(name: "q", value: keyword),
            URLQueryItem(name: "client_id", value: clientID),
            URLQueryItem(name: "limit", value: String(fetchLimit)),
            URLQueryItem(name: "offset", value: "0"),
        ]
        guard let url = components.url else { throw MusicError.badURL("SoundCloud 搜索") }
        let data = try await http.data(url.absoluteString, headers: Self.headers)
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let collection = root["collection"] as? [[String: Any]] else {
            throw MusicError.parseFailed("SoundCloud 搜索返回无法解析")
        }
        return collection.compactMap(Self.makeSong).prefix(count).map { $0 }
    }

    public func resolveDownload(trackID: String) async throws -> ResolvedAudio {
        var clientID = try await SoundCloudSession.shared.clientID(http: http)
        var track = try await fetchTrack(trackID, clientID: clientID)
        if track == nil {
            clientID = try await SoundCloudSession.shared.refresh(http: http)
            track = try await fetchTrack(trackID, clientID: clientID)
        }
        guard let track, let transcoding = Self.bestTranscoding(in: track) else {
            throw MusicError.noDownloadURL("SoundCloud 该曲目不可下载（可能仅限会员或启用 DRM）")
        }
        let apiURL = (transcoding["url"] as? String) ?? ""
        guard !apiURL.isEmpty, let streamAPI = URL(string: apiURL) else {
            throw MusicError.noDownloadURL("SoundCloud 未返回转码地址")
        }
        let streamData = try await fetchStream(streamAPI, clientID: clientID)
        if streamData == nil {
            clientID = try await SoundCloudSession.shared.refresh(http: http)
            guard let retried = try await fetchStream(streamAPI, clientID: clientID) else {
                throw MusicError.noDownloadURL("SoundCloud 取流失败")
            }
            return try Self.resolvedAudio(transcoding: transcoding, data: retried)
        }
        return try Self.resolvedAudio(transcoding: transcoding, data: streamData!)
    }

    private func fetchTrack(_ id: String, clientID: String) async throws -> [String: Any]? {
        var components = URLComponents(string: "https://api-v2.soundcloud.com/tracks/\(id)")!
        components.queryItems = [URLQueryItem(name: "client_id", value: clientID)]
        guard let url = components.url else { return nil }
        do {
            let data = try await http.data(url.absoluteString, headers: Self.headers)
            return try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        } catch MusicError.httpStatus(let code, _) where code == 401 || code == 403 {
            return nil
        }
    }

    private func fetchStream(_ url: URL, clientID: String) async throws -> [String: Any]? {
        var components = URLComponents(url: url, resolvingAgainstBaseURL: false)!
        var items = components.queryItems ?? []
        items.append(URLQueryItem(name: "client_id", value: clientID))
        components.queryItems = items
        guard let requestURL = components.url else { return nil }
        do {
            let data = try await http.data(requestURL.absoluteString, headers: Self.headers)
            return try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        } catch MusicError.httpStatus(let code, _) where code == 401 || code == 403 {
            return nil
        }
    }

    private static func resolvedAudio(transcoding: [String: Any], data: [String: Any]) throws -> ResolvedAudio {
        guard let urlString = data["url"] as? String, let url = URL(string: urlString) else {
            throw MusicError.noDownloadURL("SoundCloud 未返回音频地址")
        }
        let format = (transcoding["format"] as? [String: Any]) ?? [:]
        let protocolName = (format["protocol"] as? String)?.lowercased() ?? ""
        let mime = (format["mime_type"] as? String)?.lowercased() ?? ""
        let isHLS = protocolName.contains("hls") || urlString.lowercased().contains(".m3u8")
        let quality = presetQuality(transcoding["preset"] as? String)
        let expires = URLComponents(url: url, resolvingAgainstBaseURL: false)?
            .queryItems?
            .first(where: { $0.name.lowercased() == "expires" })?
            .value
            .flatMap(Double.init)
            .map { Date(timeIntervalSince1970: $0) }
        return ResolvedAudio(
            url: url,
            format: isHLS ? "M4A" : (mime.contains("mpeg") ? "MP3" : "M4A"),
            headers: ["User-Agent": HTTPClient.userAgent],
            isHLS: isHLS,
            expiresAt: expires,
            quality: quality
        )
    }

    private static func makeSong(_ track: [String: Any]) -> Song? {
        guard let id = int(track["id"]),
              let title = track["title"] as? String, !title.isEmpty,
              track["streamable"] as? Bool != false,
              (track["policy"] as? String)?.uppercased() == "ALLOW",
              bestTranscoding(in: track) != nil else { return nil }
        let user = track["user"] as? [String: Any] ?? [:]
        let artist = TextUtils.decodeHTMLEntities(user["username"] as? String ?? "SoundCloud")
        let artwork = (track["artwork_url"] as? String) ?? (user["avatar_url"] as? String)
        let cover = artwork.flatMap { raw -> URL? in
            let upgraded = raw.replacingOccurrences(of: "-large", with: "-t500x500")
            return URL(string: upgraded)
        }
        let durationMs = (track["duration"] as? NSNumber)?.doubleValue
        let license = (track["license"] as? String).flatMap { $0 == "all-rights-reserved" ? nil : $0 }
        let transcoding = bestTranscoding(in: track)
        let quality = presetQuality(transcoding?["preset"] as? String)
        let genre = track["genre"] as? String ?? ""
        return Song(
            source: .soundcloud,
            songName: TextUtils.decodeHTMLEntities(title),
            singers: artist,
            album: TextUtils.decodeHTMLEntities(genre),
            identifier: String(id),
            format: "M4A",
            durationSeconds: durationMs.map { Int(($0 / 1000).rounded()) },
            coverURL: cover,
            payload: SongPayload(extra: [
                "permalink": track["permalink_url"] as? String ?? "",
            ]),
            quality: quality,
            license: license,
            attribution: artist
        )
    }

    private static func bestTranscoding(in track: [String: Any]) -> [String: Any]? {
        let media = track["media"] as? [String: Any] ?? [:]
        let transcodings = media["transcodings"] as? [[String: Any]] ?? []
        let allowed = transcodings.filter { transcoding in
            let format = transcoding["format"] as? [String: Any] ?? [:]
            let proto = (format["protocol"] as? String)?.lowercased() ?? ""
            let preset = (transcoding["preset"] as? String)?.lowercased() ?? ""
            if preset.hasPrefix("ctr-") { return false }
            if let drm = transcoding["is_drm"] as? Bool, drm { return false }
            return proto == "progressive" || proto == "hls"
        }
        return allowed.max { lhs, rhs in
            qualityRank(lhs["preset"] as? String) < qualityRank(rhs["preset"] as? String)
        }
    }

    private static func qualityRank(_ preset: String?) -> Int {
        let preset = preset?.lowercased() ?? ""
        if let match = preset.range(of: "\\d+", options: .regularExpression),
           let value = Int(preset[match]) {
            return value
        }
        if preset.contains("abr_sq") { return 160 }
        if preset.contains("sq") { return 128 }
        if preset.contains("lq") { return 96 }
        return 0
    }

    private static func presetQuality(_ preset: String?) -> AudioQuality? {
        switch qualityRank(preset) {
        case 160...: return .high
        case 96..<160: return .standard
        default: return .standard
        }
    }

    private static func int(_ value: Any?) -> Int? {
        if let number = value as? NSNumber { return number.intValue }
        if let text = value as? String { return Int(text) }
        return nil
    }

    private static let headers: [String: String] = [
        "Accept": "application/json",
        "User-Agent": HTTPClient.userAgent,
    ]
}

private actor SoundCloudSession {
    static let shared = SoundCloudSession()

    private var cachedID: String?
    private var refreshing = false

    func clientID(http: HTTPClient) async throws -> String {
        if let cachedID { return cachedID }
        return try await refresh(http: http)
    }

    func refresh(http: HTTPClient) async throws -> String {
        if refreshing, let cachedID { return cachedID }
        refreshing = true
        defer { refreshing = false }
        guard let id = try await Self.scrapeClientID(http: http) else {
            cachedID = nil
            throw MusicError.authFailed("无法获取 SoundCloud 访问标识，请检查系统代理或稍后重试")
        }
        cachedID = id
        return id
    }

    private static func scrapeClientID(http: HTTPClient) async throws -> String? {
        let home = try await http.text(
            "https://soundcloud.com/",
            headers: ["User-Agent": HTTPClient.userAgent, "Accept": "text/html"]
        )
        let pattern = "https://a-v2\\.sndcdn\\.com/assets/[^\"]+\\.js"
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let range = NSRange(home.startIndex..., in: home)
        var assets: [String] = []
        for match in regex.matches(in: home, range: range).prefix(20) {
            if let assetRange = Range(match.range, in: home) {
                assets.append(String(home[assetRange]))
            }
        }
        for asset in assets {
            guard let js = try? await http.text(asset, headers: ["User-Agent": HTTPClient.userAgent]) else { continue }
            if let id = extractClientID(from: js) { return id }
        }
        return nil
    }

    private static func extractClientID(from js: String) -> String? {
        let patterns = [
            "client_id:\"([A-Za-z0-9]{32})\"",
            "client_id=\"([A-Za-z0-9]{32})\"",
            "client_id=([A-Za-z0-9]{32})",
        ]
        for pattern in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern) else { continue }
            let range = NSRange(js.startIndex..., in: js)
            if let match = regex.firstMatch(in: js, range: range),
               let idRange = Range(match.range(at: 1), in: js) {
                return String(js[idRange])
            }
        }
        return nil
    }
}