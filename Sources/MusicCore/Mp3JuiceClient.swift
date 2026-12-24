import Foundation

/// MP3Juice（第三方站点）：站点搜索返回 YouTube 曲目，取流复用 YouTube 通道。
public struct Mp3JuiceClient: Sendable {
    private static let base = "https://mw.mp3juice.blog/"

    private let http: HTTPClient

    public init(http: HTTPClient = .shared) {
        self.http = http
    }

    public func search(keyword: String, limit: Int) async throws -> [Song] {
        let query = keyword.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? keyword
        let data = try await http.data("\(Self.base)search.php?q=\(query)", headers: ["Referer": Self.base])
        guard let json = AggregatorSupport.decodeJSON(data) as? [String: Any],
              let items = json["items"] as? [[String: Any]] else {
            throw MusicError.parseFailed("MP3Juice 搜索响应异常")
        }
        return items.prefix(limit).compactMap { item in
            guard let videoID = AggregatorSupport.stringValue(item["id"]),
                  let rawTitle = AggregatorSupport.stringValue(item["title"]),
                  !rawTitle.isEmpty else { return nil }
            let parsed = YouTubeClient.splitTitle(rawTitle)
            let channel = AggregatorSupport.clean(AggregatorSupport.stringValue(item["channelTitle"]) ?? "")
            return Song(
                id: "mp3juice-\(videoID)",
                source: .mp3juice,
                songName: parsed.title,
                singers: parsed.artist == "YouTube" && !channel.isEmpty ? channel : parsed.artist,
                identifier: videoID,
                format: "M4A",
                durationSeconds: Self.seconds(AggregatorSupport.stringValue(item["duration"])),
                coverURL: URL(string: "https://i.ytimg.com/vi/\(videoID)/mqdefault.jpg"),
                payload: SongPayload(extra: ["channel": channel])
            )
        }
    }

    public func resolveAudio(videoID: String) async throws -> ResolvedAudio {
        try await YouTubeClient(http: http).resolveAudio(videoID: videoID, visitor: nil)
    }

    private static func seconds(_ text: String?) -> Int? {
        guard let text else { return nil }
        let parts = text.split(separator: ":").compactMap { Int($0) }
        guard !parts.isEmpty else { return nil }
        return parts.reduce(0) { $0 * 60 + $1 }
    }
}
