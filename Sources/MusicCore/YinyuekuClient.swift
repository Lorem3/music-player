import Foundation

/// 音乐库（yinyueku）：表单搜索，返回带 sign 的曲目与地址。
public struct YinyuekuClient: Sendable {
    private static let base = "http://yinyueku.cn/"
    private static let headers = [
        "Referer": "http://yinyueku.cn/",
        "Origin": "http://yinyueku.cn",
        "X-Requested-With": "XMLHttpRequest",
        "Content-Type": "application/x-www-form-urlencoded; charset=UTF-8",
    ]

    private let http: HTTPClient

    public init(http: HTTPClient = .shared) {
        self.http = http
    }

    public func search(keyword: String, limit: Int) async throws -> [Song] {
        let body = "types=search&count=\(max(limit, 10))&pages=1&name=\(Self.encoded(keyword))"
        let data = try await http.data("\(Self.base)api.php?", method: "POST", headers: Self.headers, body: Data(body.utf8))
        guard let items = AggregatorSupport.decodeJSON(data) as? [[String: Any]] else {
            throw MusicError.parseFailed("音乐库搜索响应异常")
        }
        return items.prefix(limit).compactMap { item in
            guard let songID = AggregatorSupport.stringValue(item["id"]),
                  let origin = AggregatorSupport.stringValue(item["source"]),
                  let sign = AggregatorSupport.stringValue(item["sign"]),
                  let title = AggregatorSupport.clean(AggregatorSupport.stringValue(item["name"]) ?? "") as String?,
                  !title.isEmpty else { return nil }
            let artist = AggregatorSupport.joinArtists(item["artist"])
            return Song(
                id: "yinyueku-\(origin)-\(songID)",
                source: .yinyueku,
                songName: title,
                singers: artist.isEmpty ? "未知歌手" : artist,
                album: AggregatorSupport.clean(AggregatorSupport.stringValue(item["album"]) ?? ""),
                identifier: songID,
                format: "MP3",
                payload: SongPayload(extra: [
                    "origin": origin,
                    "sign": sign,
                    "picID": AggregatorSupport.stringValue(item["pic_id"]) ?? "",
                    "lyricID": AggregatorSupport.stringValue(item["lyric_id"]) ?? "",
                ])
            )
        }
    }

    public func resolveAudio(songID: String, origin: String, sign: String) async throws -> ResolvedAudio {
        let body = "types=url&id=\(songID)&source=\(origin)&sign=\(sign)"
        let data = try await http.data("\(Self.base)api.php?", method: "POST", headers: Self.headers, body: Data(body.utf8))
        guard let json = AggregatorSupport.decodeJSON(data) as? [String: Any],
              let raw = AggregatorSupport.stringValue(json["url"]),
              let url = URL(string: raw) else {
            throw MusicError.noDownloadURL("音乐库未返回可用地址")
        }
        let ext = AggregatorSupport.normalizedExtension(format: url.pathExtension)
        return ResolvedAudio(url: url, format: ext.uppercased(), headers: Self.headers)
    }

    public func lyric(songID: String, origin: String, lyricID: String, sign: String) async throws -> String? {
        guard !lyricID.isEmpty else { return nil }
        let body = "types=lyric&id=\(lyricID)&source=\(origin)&song=\(songID)&sign=\(sign)"
        let data = try await http.data("\(Self.base)api.php?", method: "POST", headers: Self.headers, body: Data(body.utf8))
        guard let json = AggregatorSupport.decodeJSON(data) as? [String: Any],
              let lyric = json["lyric"] as? String,
              !lyric.isEmpty else { return nil }
        return lyric
    }

    public func coverURL(origin: String, picID: String, sign: String, songID: String) async -> URL? {
        guard !picID.isEmpty else { return nil }
        let body = "types=pic&id=\(picID)&source=\(origin)&song=\(songID)&sign=\(sign)"
        guard let data = try? await http.data("\(Self.base)api.php?", method: "POST", headers: Self.headers, body: Data(body.utf8)),
              let json = AggregatorSupport.decodeJSON(data) as? [String: Any],
              let raw = AggregatorSupport.stringValue(json["url"]) else { return nil }
        return URL(string: raw)
    }

    private static func encoded(_ value: String) -> String {
        value.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? value
    }
}
