import Foundation

/// JBSou（第三方站点）：需要先拿 mk_visit cookie，再表单搜索。
public struct JbsouClient: Sendable {
    private static let base = "https://www.jbsou.cn/"
    private static let headers = [
        "Referer": "https://www.jbsou.cn/",
        "Origin": "https://www.jbsou.cn",
        "X-Requested-With": "XMLHttpRequest",
        "Content-Type": "application/x-www-form-urlencoded; charset=UTF-8",
    ]

    private let http: HTTPClient
    private let cookieStore = JbsouCookieStore()

    public init(http: HTTPClient = .shared) {
        self.http = http
    }

    public func search(keyword: String, limit: Int) async throws -> [Song] {
        var songs: [Song] = []
        for origin in ["netease", "kuwo", "kugou"] {
            let cookie = try await cookieStore.cookie(using: http)
            let body = "input=\(Self.encoded(keyword))&filter=name&type=\(origin)&page=1"
            let data = try await http.data(Self.base, method: "POST", headers: Self.headers.merging(["Cookie": cookie]) { $1 }, body: Data(body.utf8))
            guard let json = AggregatorSupport.decodeJSON(data) as? [String: Any],
                  let items = json["data"] as? [[String: Any]] else { continue }
            for item in items {
                guard let songID = AggregatorSupport.stringValue(item["songid"]),
                      let title = AggregatorSupport.stringValue(item["name"]),
                      !title.isEmpty else { continue }
                let artist = AggregatorSupport.clean(AggregatorSupport.stringValue(item["artist"]) ?? "")
                songs.append(Song(
                    id: "jbsou-\(origin)-\(songID)",
                    source: .jbsou,
                    songName: AggregatorSupport.clean(title),
                    singers: artist.isEmpty ? "未知歌手" : artist,
                    album: AggregatorSupport.clean(AggregatorSupport.stringValue(item["album"]) ?? ""),
                    identifier: songID,
                    format: "MP3",
                    payload: SongPayload(extra: [
                        "origin": origin,
                        "url": AggregatorSupport.stringValue(item["url"]) ?? "",
                        "lrc": AggregatorSupport.stringValue(item["lrc"]) ?? "",
                        "cover": AggregatorSupport.stringValue(item["cover"]) ?? "",
                    ])
                ))
                if songs.count >= limit { return songs }
            }
        }
        return songs
    }

    public func resolveAudio(songID: String, rawPath: String) async throws -> ResolvedAudio {
        let cookie = try await cookieStore.cookie(using: http)
        guard let url = AggregatorSupport.resolveRelative(Self.base, rawPath) else {
            throw MusicError.noDownloadURL("JBSou 缺少解析地址")
        }
        let data = try await http.data(url.absoluteString, headers: ["Referer": Self.base, "Cookie": cookie])
        let text = String(decoding: data, as: UTF8.self)
        if let direct = Self.directURL(in: text) {
            let ext = AggregatorSupport.normalizedExtension(format: direct.pathExtension)
            return ResolvedAudio(url: direct, format: ext.uppercased(), headers: ["Referer": Self.base])
        }
        return ResolvedAudio(url: url, format: "MP3", headers: ["Referer": Self.base, "Cookie": cookie])
    }

    public func lyric(rawPath: String) async throws -> String? {
        guard !rawPath.isEmpty else { return nil }
        let cookie = try await cookieStore.cookie(using: http)
        guard let url = AggregatorSupport.resolveRelative(Self.base, rawPath) else { return nil }
        let data = try await http.data(url.absoluteString, headers: ["Referer": Self.base, "Cookie": cookie])
        let text = String(decoding: data, as: UTF8.self)
        return text.contains("[00:") ? text : nil
    }

    private static func directURL(in text: String) -> URL? {
        guard let regex = try? NSRegularExpression(pattern: "https?://[^\"'\\\\s<>]+?\\.(?:mp3|m4a|flac|ogg)"),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let range = Range(match.range, in: text) else { return nil }
        return URL(string: String(text[range]))
    }

    private static func encoded(_ value: String) -> String {
        value.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? value
    }
}

actor JbsouCookieStore {
    private var cookie: String?
    private var expiresAt: Date = .distantPast

    func cookie(using http: HTTPClient) async throws -> String {
        if let cookie, expiresAt > Date() { return cookie }
        let html = try await http.text("https://www.jbsou.cn/", headers: ["User-Agent": AggregatorSupport.browserUA])
        guard let regex = try? NSRegularExpression(pattern: "mk_visit=([^;\"]+)"),
              let match = regex.firstMatch(in: html, range: NSRange(html.startIndex..., in: html)),
              let range = Range(match.range(at: 1), in: html) else {
            throw MusicError.parseFailed("JBSou 未下发访问 Cookie")
        }
        let value = "mk_visit=\(html[range])"
        cookie = value
        expiresAt = Date().addingTimeInterval(600)
        return value
    }
}
