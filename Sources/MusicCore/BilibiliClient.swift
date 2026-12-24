import Foundation

public struct BilibiliClient: Sendable {
    private let http: HTTPClient

    public init(http: HTTPClient = .shared) {
        self.http = http
    }

    private func headers(cookie: String) -> [String: String] {
        [
            "Referer": "https://www.bilibili.com/",
            "Origin": "https://www.bilibili.com",
            "Accept": "application/json, text/plain, */*",
            "Cookie": cookie,
        ]
    }

    public func search(keyword: String, limit: Int) async throws -> [Song] {
        let cookie = await BilibiliSession.shared.cookie(http: http)
        var components = URLComponents(string: "https://api.bilibili.com/x/web-interface/search/type")!
        components.queryItems = [
            URLQueryItem(name: "search_type", value: "video"),
            URLQueryItem(name: "keyword", value: keyword),
            URLQueryItem(name: "page", value: "1"),
            URLQueryItem(name: "page_size", value: String(min(max(limit, 1), 50))),
        ]
        guard let url = components.url else { throw MusicError.badURL("B站搜索") }
        let json = try await requestJSON(url, headers: headers(cookie: cookie))
        guard let data = json["data"] as? [String: Any],
              let items = data["result"] as? [[String: Any]] else {
            return []
        }
        return items.compactMap(Self.parseSearchItem).prefix(max(limit, 1)).map { $0 }
    }

    private static func parseSearchItem(_ item: [String: Any]) -> Song? {
        guard let bvid = item["bvid"] as? String, !bvid.isEmpty else { return nil }
        let name = decodeMarkup(item["title"] as? String ?? "")
        guard !name.isEmpty else { return nil }
        let author = decodeMarkup(item["author"] as? String ?? "")
        var cover: URL?
        if let pic = item["pic"] as? String, !pic.isEmpty {
            let absolute = pic.hasPrefix("//") ? "https:\(pic)" : pic
            cover = URL(string: absolute)
        }
        return Song(
            source: .bilibili,
            songName: name,
            singers: author,
            album: "",
            identifier: bvid,
            format: "M4A",
            fileSizeBytes: nil,
            durationSeconds: duration(from: item["duration"]),
            coverURL: cover,
            payload: SongPayload(extra: ["bvid": bvid]),
            quality: nil,
            bitrateKbps: nil
        )
    }

    public func resolveDownload(bvid: String) async throws -> ResolvedAudio {
        var cookie = await BilibiliSession.shared.cookie(http: http)
        do {
            return try await playURL(bvid: bvid, cookie: cookie)
        } catch {
            await BilibiliSession.shared.invalidate()
            cookie = await BilibiliSession.shared.cookie(http: http)
            return try await playURL(bvid: bvid, cookie: cookie)
        }
    }

    private func playURL(bvid: String, cookie: String) async throws -> ResolvedAudio {
        var viewComponents = URLComponents(string: "https://api.bilibili.com/x/web-interface/view")!
        viewComponents.queryItems = [URLQueryItem(name: "bvid", value: bvid)]
        guard let viewURL = viewComponents.url else { throw MusicError.badURL("B站视频详情") }
        let viewJSON = try await requestJSON(viewURL, headers: headers(cookie: cookie))
        guard let video = viewJSON["data"] as? [String: Any] else {
            throw MusicError.parseFailed("B站视频详情为空")
        }
        let cid: String
        if let value = Self.string(video["cid"]) {
            cid = value
        } else if let pages = video["pages"] as? [[String: Any]], let first = pages.first, let value = Self.string(first["cid"]) {
            cid = value
        } else {
            throw MusicError.noDownloadURL("B站视频缺少 cid")
        }

        var playComponents = URLComponents(string: "https://api.bilibili.com/x/player/playurl")!
        playComponents.queryItems = [
            URLQueryItem(name: "bvid", value: bvid),
            URLQueryItem(name: "cid", value: cid),
            URLQueryItem(name: "fnval", value: "16"),
            URLQueryItem(name: "fourk", value: "1"),
        ]
        guard let playURL = playComponents.url else { throw MusicError.badURL("B站取流") }
        let json = try await requestJSON(playURL, headers: headers(cookie: cookie))
        guard let payload = json["data"] as? [String: Any],
              let dash = payload["dash"] as? [String: Any],
              let audios = dash["audio"] as? [[String: Any]], !audios.isEmpty else {
            throw MusicError.noDownloadURL("B站未返回音频流（可能需登录或为付费视频）")
        }
        let best = audios.max { (Self.int64($0["bandwidth"]) ?? 0) < (Self.int64($1["bandwidth"]) ?? 0) } ?? audios[0]
        let base = Self.string(best["baseUrl"]) ?? Self.string(best["base_url"]) ?? ""
        let fallback = (best["backupUrl"] as? [String])?.first ?? (best["backup_url"] as? [String])?.first
        guard let urlString = [base, fallback ?? ""].first(where: { $0.hasPrefix("http") }),
              let audioURL = URL(string: urlString) else {
            throw MusicError.noDownloadURL("B站音频地址无效")
        }
        let mime = (Self.string(best["mimeType"]) ?? Self.string(best["mime_type"]) ?? "").lowercased()
        let isFLAC = mime.contains("flac")
        let format = isFLAC ? "FLAC" : "M4A"
        let bandwidth = Self.int64(best["bandwidth"])
        let bitrate = bandwidth.map { Int($0 / 1000) }
        var audio = ResolvedAudio(
            url: audioURL,
            format: format,
            fileSizeBytes: nil,
            headers: [
                "Referer": "https://www.bilibili.com/",
                "User-Agent": HTTPClient.userAgent,
                "Cookie": cookie,
            ],
            expiresAt: Date().addingTimeInterval(2 * 60 * 60),
            quality: isFLAC ? .lossless : (bitrate.map { $0 >= 256 ? .high : .standard } ?? .standard)
        )
        if let probe = try? await DownloadPreflight.probe(audio, http: http) {
            audio = ResolvedAudio(
                url: audio.url,
                format: audio.format,
                fileSizeBytes: probe.contentLength,
                headers: audio.headers,
                expiresAt: audio.expiresAt,
                quality: audio.quality
            )
        }
        return audio
    }

    private func requestJSON(_ url: URL, headers: [String: String]) async throws -> [String: Any] {
        let (data, _) = try await http.request(url, headers: headers)
        guard let json = Self.jsonObject(data) else {
            throw MusicError.parseFailed("B站接口返回无法解析")
        }
        if let code = Self.int(json["code"]), code != 0 {
            throw MusicError.parseFailed("B站接口错误 \(code)：\(Self.string(json["message"]) ?? "")")
        }
        return json
    }

    private static func jsonObject(_ data: Data) -> [String: Any]? {
        if let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            return object
        }
        guard let text = String(data: data, encoding: .utf8) else { return nil }
        let cleaned = String(text.unicodeScalars.filter { $0.value >= 0x20 || $0.value == 0x0A || $0.value == 0x09 || $0.value == 0x0D })
        return try? JSONSerialization.jsonObject(with: Data(cleaned.utf8)) as? [String: Any]
    }

    private static func decodeMarkup(_ text: String) -> String {
        let stripped = text.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        return TextUtils.decodeHTMLEntities(stripped).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func duration(from value: Any?) -> Int? {
        if let number = value as? NSNumber { return number.intValue }
        guard let text = value as? String, !text.isEmpty else { return nil }
        if text.contains(":") {
            let parts = text.split(separator: ":").compactMap { Int($0) }
            guard !parts.isEmpty else { return nil }
            return parts.reduce(0) { $0 * 60 + $1 }
        }
        return Int(text)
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

    private static func int64(_ value: Any?) -> Int64? {
        if let number = value as? NSNumber { return number.int64Value }
        if let text = value as? String { return Int64(text) }
        return nil
    }
}