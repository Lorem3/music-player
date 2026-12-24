import Foundation

/// qqmp3（第三方站点）：JSON 搜索 + 解析接口直链。
public struct Qqmp3Client: Sendable {
    private static let base = "https://api.qqmp3.vip/"
    private static let referer = "https://www.qqmp3.vip/"

    private let http: HTTPClient

    public init(http: HTTPClient = .shared) {
        self.http = http
    }

    public func search(keyword: String, limit: Int) async throws -> [Song] {
        let url = "\(Self.base)api/songs.php?keyword=\(Self.encoded(keyword))&type=search"
        let data = try await http.data(url, headers: ["Referer": Self.referer])
        guard let json = AggregatorSupport.decodeJSON(data) as? [String: Any],
              let items = json["data"] as? [[String: Any]] else {
            throw MusicError.parseFailed("qqmp3 搜索响应异常")
        }
        return items.prefix(limit).compactMap { item in
            guard let rid = AggregatorSupport.stringValue(item["rid"]),
                  let title = AggregatorSupport.clean(AggregatorSupport.stringValue(item["name"]) ?? "") as String?,
                  !title.isEmpty else { return nil }
            let formats = (item["downurl"] as? [String] ?? []).map { entry -> String in
                entry.components(separatedBy: "$$").first ?? entry
            }
            let hasLossless = formats.contains { $0.uppercased().contains("FLAC") || $0.uppercased().contains("WAV") }
            let artist = AggregatorSupport.clean(AggregatorSupport.stringValue(item["artist"]) ?? "")
            return Song(
                id: "qqmp3-\(rid)",
                source: .qqmp3,
                songName: title,
                singers: artist.isEmpty ? "未知歌手" : artist,
                identifier: rid,
                format: hasLossless ? "FLAC" : "MP3",
                coverURL: AggregatorSupport.resolveRelative(Self.referer, AggregatorSupport.stringValue(item["pic"])),
                payload: SongPayload(extra: ["formats": formats.joined(separator: "|")])
            )
        }
    }

    public func resolveAudio(rid: String) async throws -> ResolvedAudio {
        let url = "\(Self.base)api/kw.php?rid=\(rid)&type=json&level=exhigh&lrc=true"
        let data = try await http.data(url, headers: ["Referer": Self.referer])
        guard let json = AggregatorSupport.decodeJSON(data) as? [String: Any],
              let payload = json["data"] as? [String: Any],
              let raw = AggregatorSupport.stringValue(payload["url"]),
              let resolved = URL(string: raw) else {
            throw MusicError.noDownloadURL("qqmp3 未返回可用地址")
        }
        let ext = AggregatorSupport.normalizedExtension(format: resolved.pathExtension)
        return ResolvedAudio(
            url: resolved,
            format: ext.uppercased(),
            headers: ["Referer": Self.referer],
            quality: AggregatorSupport.quality(forFormat: ext, bitrate: nil)
        )
    }

    public func lyric(rid: String) async throws -> String? {
        let url = "\(Self.base)api/kw.php?rid=\(rid)&type=json&level=exhigh&lrc=true"
        let data = try await http.data(url, headers: ["Referer": Self.referer])
        guard let json = AggregatorSupport.decodeJSON(data) as? [String: Any],
              let payload = json["data"] as? [String: Any],
              let lyric = payload["lrc"] as? String,
              !lyric.isEmpty, lyric != "歌词获取失败" else { return nil }
        return lyric
    }

    private static func encoded(_ value: String) -> String {
        value.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? value
    }
}
