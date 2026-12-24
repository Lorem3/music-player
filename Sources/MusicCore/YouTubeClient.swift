import Foundation

/// YouTube（匿名直连）：用网页 visitorData 规避“确认不是机器人”，再走 visionOS innertube。
public actor YouTubeSession {
    public static let shared = YouTubeSession()

    private var visitorData: String?
    private var expiresAt: Date = .distantPast

    func visitor(using http: HTTPClient) async throws -> String {
        if let visitorData, expiresAt > Date() { return visitorData }
        let html = try await http.text("https://www.youtube.com/", headers: [
            "User-Agent": AggregatorSupport.browserUA,
            "Accept-Language": "en-US,en;q=0.9",
        ])
        guard let regex = try? NSRegularExpression(pattern: "\"visitorData\":\"([^\"]+)\""),
              let match = regex.firstMatch(in: html, range: NSRange(html.startIndex..., in: html)),
              let range = Range(match.range(at: 1), in: html) else {
            throw MusicError.parseFailed("YouTube 未返回访客标识")
        }
        let value = String(html[range]).replacingOccurrences(of: "\\u003d", with: "=")
        visitorData = value
        expiresAt = Date().addingTimeInterval(1_800)
        return value
    }
}

public struct YouTubeClient: Sendable {
    private struct PlayerContext: Sendable {
        let visitor: String
    }

    private static let userAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/151.0.0.0 Safari/537.36"
    private static let clientName = "VISIONOS"
    private static let clientVersion = "1.02"

    private let http: HTTPClient

    public init(http: HTTPClient = .shared) {
        self.http = http
    }

    public func search(keyword: String, limit: Int) async throws -> [Song] {
        let visitor = try await YouTubeSession.shared.visitor(using: http)
        let query = keyword.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? keyword
        let html = try await http.text(
            "https://www.youtube.com/results?search_query=\(query)",
            headers: ["User-Agent": Self.userAgent, "Accept-Language": "en-US,en;q=0.9"]
        )
        guard let regex = try? NSRegularExpression(
            pattern: "\"videoRenderer\":\\{\"videoId\":\"([\\w-]{11})\".*?\"title\":\\{\"runs\":\\[\\{\"text\":\"([^\"]*)\""
        ) else { return [] }
        let lower = html as NSString
        var songs: [Song] = []
        var seen = Set<String>()
        for match in regex.matches(in: html, range: NSRange(location: 0, length: lower.length)) {
            guard match.numberOfRanges > 2 else { continue }
            let videoID = lower.substring(with: match.range(at: 1))
            if !seen.insert(videoID).inserted { continue }
            let rawTitle = Self.decodeJSONString(lower.substring(with: match.range(at: 2)))
            guard !rawTitle.isEmpty else { continue }
            let parsed = Self.splitTitle(rawTitle)
            songs.append(Song(
                id: "youtube-\(videoID)",
                source: .youtube,
                songName: parsed.title,
                singers: parsed.artist,
                identifier: videoID,
                format: "M4A",
                coverURL: URL(string: "https://i.ytimg.com/vi/\(videoID)/mqdefault.jpg"),
                payload: SongPayload(extra: ["visitor": visitor])
            ))
            if songs.count >= limit { break }
        }
        return songs
    }

    public func resolveAudio(videoID: String, visitor cached: String?) async throws -> ResolvedAudio {
        let visitor: String
        if let cached, !cached.isEmpty {
            visitor = cached
        } else {
            visitor = try await YouTubeSession.shared.visitor(using: http)
        }
        let body: [String: Any] = [
            "context": ["client": [
                "clientName": Self.clientName,
                "clientVersion": Self.clientVersion,
                "deviceMake": "Apple",
                "deviceModel": "RealityDevice17,1",
                "visitorData": visitor,
            ]],
            "videoId": videoID,
            "contentCheckOk": true,
            "racyCheckOk": true,
        ]
        let payload = try JSONSerialization.data(withJSONObject: body)
        let data = try await http.data(
            "https://www.youtube.com/youtubei/v1/player",
            method: "POST",
            headers: [
                "Content-Type": "application/json",
                "X-YouTube-Client-Name": "101",
                "X-YouTube-Client-Version": Self.clientVersion,
                "Origin": "https://www.youtube.com",
                "Referer": "https://www.youtube.com/",
            ],
            body: payload
        )
        guard let json = AggregatorSupport.decodeJSON(data) as? [String: Any] else {
            throw MusicError.parseFailed("YouTube 播放响应异常")
        }
        let status = (json["playabilityStatus"] as? [String: Any])?["status"] as? String ?? ""
        if status == "LOGIN_REQUIRED" {
            // 访客标识失效时刷新一次
            let refreshed = try await YouTubeSession.shared.visitor(using: http)
            if refreshed != visitor {
                return try await resolveAudio(videoID: videoID, visitor: refreshed)
            }
            throw MusicError.noDownloadURL("YouTube 要求登录验证，请稍后重试")
        }
        guard let streaming = json["streamingData"] as? [String: Any] else {
            throw MusicError.noDownloadURL("YouTube 未返回音频流")
        }
        _ = json["videoDetails"]
        let formats = (streaming["adaptiveFormats"] as? [[String: Any]] ?? [])
            .filter { ($0["mimeType"] as? String ?? "").hasPrefix("audio") && $0["url"] is String }
            .sorted { lhs, rhs in
                let lhsMP4 = (lhs["mimeType"] as? String ?? "").contains("mp4")
                let rhsMP4 = (rhs["mimeType"] as? String ?? "").contains("mp4")
                if lhsMP4 != rhsMP4 { return lhsMP4 }
                return (AggregatorSupport.intValue(lhs["bitrate"]) ?? 0) > (AggregatorSupport.intValue(rhs["bitrate"]) ?? 0)
            }
        guard let format = formats.first, let raw = format["url"] as? String, let url = URL(string: raw) else {
            throw MusicError.noDownloadURL("YouTube 该视频无可用音频轨")
        }
        let mime = format["mimeType"] as? String ?? ""
        let ext = mime.contains("mp4") ? "m4a" : "webm"
        let bitrate = AggregatorSupport.intValue(format["bitrate"]).map { $0 / 1000 }
        return ResolvedAudio(
            url: url,
            format: ext.uppercased(),
            fileSizeBytes: AggregatorSupport.intValue(format["contentLength"]).map(Int64.init),
            headers: ["Referer": "https://www.youtube.com/", "User-Agent": Self.userAgent],
            expiresAt: Date().addingTimeInterval(6 * 3600),
            quality: AggregatorSupport.quality(forFormat: ext, bitrate: bitrate)
        )
    }

    private static func decodeJSONString(_ raw: String) -> String {
        let data = Data(("\"\(raw)\"").utf8)
        if let decoded = try? JSONDecoder().decode(String.self, from: data) { return decoded }
        return raw.replacingOccurrences(of: "\\\"", with: "\"")
    }

    static func splitTitle(_ raw: String) -> (title: String, artist: String) {
        let cleaned = raw.replacingOccurrences(of: "【.*?】", with: " ", options: .regularExpression)
            .replacingOccurrences(of: "\\(.*?\\)", with: " ", options: .regularExpression)
            .replacingOccurrences(of: "（.*?）", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        for separator in [" - ", " – ", " — ", "－"] {
            let parts = cleaned.components(separatedBy: separator)
            if parts.count >= 2 {
                let artist = parts[0].trimmingCharacters(in: .whitespaces)
                let title = parts.dropFirst().joined(separator: " ").trimmingCharacters(in: .whitespaces)
                if !artist.isEmpty && !title.isEmpty {
                    return (title, artist)
                }
            }
        }
        return (cleaned.isEmpty ? raw : cleaned, "YouTube")
    }
}
