import Foundation

/// 小白音乐（第三方站点）：表单搜索，地址接口 302 跳转到直链。
public struct XiaoBaiClient: Sendable {
    private static let base = "https://music.90svip.cn/"
    private static let headers = [
        "Referer": "https://music.90svip.cn/",
        "Origin": "https://music.90svip.cn",
        "X-Requested-With": "XMLHttpRequest",
    ]

    private let http: HTTPClient

    public init(http: HTTPClient = .shared) {
        self.http = http
    }

    public func search(keyword: String, limit: Int) async throws -> [Song] {
        var songs: [Song] = []
        for origin in ["netease", "kuwo", "kugou"] {
            let body = "input=\(Self.encoded(keyword))&filter=name&type=\(origin)&page=1"
            let data = try await http.data(Self.base, method: "POST", headers: Self.headers, body: Data(body.utf8))
            guard let json = AggregatorSupport.decodeJSON(data) as? [String: Any],
                  let items = json["data"] as? [[String: Any]] else { continue }
            for item in items {
                guard let songID = AggregatorSupport.stringValue(item["songid"]),
                      let title = AggregatorSupport.stringValue(item["name"]),
                      !title.isEmpty else { continue }
                let artist = AggregatorSupport.clean(AggregatorSupport.stringValue(item["artist"]) ?? "")
                let coverPath = AggregatorSupport.stringValue(item["cover"])
                songs.append(Song(
                    id: "xiaobai-\(origin)-\(songID)",
                    source: .xiaobai,
                    songName: AggregatorSupport.clean(title),
                    singers: artist.isEmpty ? "未知歌手" : artist,
                    identifier: songID,
                    format: "MP3",
                    coverURL: AggregatorSupport.resolveRelative(Self.base, coverPath),
                    payload: SongPayload(extra: [
                        "origin": origin,
                        "url": AggregatorSupport.stringValue(item["url"]) ?? "",
                        "lrc": AggregatorSupport.stringValue(item["lrc"]) ?? "",
                    ])
                ))
                if songs.count >= limit { return songs }
            }
        }
        return songs
    }

    public func resolveAudio(songID: String, rawPath: String) async throws -> ResolvedAudio {
        guard let url = AggregatorSupport.resolveRelative(Self.base, rawPath) else {
            throw MusicError.noDownloadURL("小白音乐缺少解析地址")
        }
        // 地址接口直接 302 到 CDN 直链，跟随跳转后取最终 URL
        let (_, response) = try await http.request(url, headers: Self.headers.merging(["Range": "bytes=0-1"]) { $1 })
        guard let final = response.url, final.pathExtension.lowercased() != "php" else {
            throw MusicError.noDownloadURL("小白音乐未返回直链")
        }
        let ext = AggregatorSupport.normalizedExtension(format: final.pathExtension)
        return ResolvedAudio(url: final, format: ext.uppercased(), headers: Self.headers)
    }

    public func lyric(rawPath: String) async throws -> String? {
        guard let url = AggregatorSupport.resolveRelative(Self.base, rawPath) else { return nil }
        let data = try await http.data(url.absoluteString, headers: Self.headers)
        let text = String(decoding: data, as: UTF8.self)
        return text.contains("[00:") ? text : nil
    }

    private static func encoded(_ value: String) -> String {
        value.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? value
    }
}
