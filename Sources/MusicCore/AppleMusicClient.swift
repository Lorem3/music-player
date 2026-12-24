import Foundation

/// Apple Music（无账号）：iTunes 搜索，官方试听片段作为可下载音频。
public struct AppleMusicClient: Sendable {
    private let http: HTTPClient

    public init(http: HTTPClient = .shared) {
        self.http = http
    }

    public func search(keyword: String, limit: Int) async throws -> [Song] {
        let query = keyword.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? keyword
        let data = try await http.data(
            "https://itunes.apple.com/search?term=\(query)&media=music&entity=song&limit=\(max(limit, 10))&country=us"
        )
        guard let json = AggregatorSupport.decodeJSON(data) as? [String: Any],
              let items = json["results"] as? [[String: Any]] else {
            throw MusicError.parseFailed("Apple Music 搜索响应异常")
        }
        return items.prefix(limit).compactMap { item in
            guard let trackID = AggregatorSupport.stringValue(item["trackId"]),
                  let title = AggregatorSupport.stringValue(item["trackName"]),
                  !title.isEmpty,
                  item["previewUrl"] as? String != nil else { return nil }
            let durationMS = AggregatorSupport.intValue(item["trackTimeMillis"]) ?? 0
            return Song(
                id: "apple-\(trackID)",
                source: .apple,
                songName: AggregatorSupport.clean(title),
                singers: AggregatorSupport.clean(AggregatorSupport.stringValue(item["artistName"]) ?? "未知歌手"),
                album: AggregatorSupport.clean(AggregatorSupport.stringValue(item["collectionName"]) ?? ""),
                identifier: trackID,
                format: "M4A",
                durationSeconds: durationMS > 0 ? Int(Double(durationMS) / 1000) : nil,
                coverURL: AggregatorSupport.stringValue(item["artworkUrl100"]).flatMap { URL(string: $0.replacingOccurrences(of: "100x100", with: "600x600")) },
                vipOnly: false,
                payload: SongPayload(extra: ["preview": AggregatorSupport.stringValue(item["previewUrl"]) ?? ""])
            )
        }
    }

    public func resolveAudio(trackID: String, preview: String?) async throws -> ResolvedAudio {
        var raw = preview ?? ""
        if raw.isEmpty {
            let data = try await http.data("https://itunes.apple.com/lookup?id=\(trackID)&country=us")
            if let json = AggregatorSupport.decodeJSON(data) as? [String: Any],
               let item = (json["results"] as? [[String: Any]])?.first {
                raw = AggregatorSupport.stringValue(item["previewUrl"]) ?? ""
            }
        }
        guard let url = URL(string: raw) else {
            throw MusicError.noDownloadURL("Apple Music 未提供试听片段")
        }
        return ResolvedAudio(
            url: url,
            format: "M4A",
            isPreview: true,
            headers: ["User-Agent": AggregatorSupport.browserUA],
            quality: .standard
        )
    }
}
