import Foundation

/// sgogo（第三方站点）：HTML 搜索 + 详情页 APlayer 直链。
public struct SgogoClient: Sendable {
    private static let base = "https://www.sgogo.com/"
    private let http: HTTPClient

    public init(http: HTTPClient = .shared) {
        self.http = http
    }

    public func search(keyword: String, limit: Int) async throws -> [Song] {
        let encoded = keyword.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? keyword
        let html = try await http.text("\(Self.base)src/\(encoded)", headers: ["Referer": Self.base])
        guard let regex = try? NSRegularExpression(
            pattern: "<a href=\"(/song/(\\d+))\" class=\"srcsong-item\">([\\s\\S]*?)</a>"
        ) else { return [] }
        let ns = html as NSString
        var songs: [Song] = []
        for match in regex.matches(in: html, range: NSRange(location: 0, length: ns.length)) {
            guard match.numberOfRanges > 3 else { continue }
            let songID = ns.substring(with: match.range(at: 2))
            let block = ns.substring(with: match.range(at: 3))
            let title = Self.value(in: block, class: "srcsong-name")
            let singer = Self.value(in: block, class: "srcsinger-name")
            guard !title.isEmpty else { continue }
            songs.append(Song(
                id: "sgogo-\(songID)",
                source: .sgogo,
                songName: title,
                singers: singer.isEmpty ? "未知歌手" : singer,
                identifier: songID,
                format: "OGG",
                payload: SongPayload(extra: ["page": "\(Self.base)song/\(songID)"])
            ))
            if songs.count >= limit { break }
        }
        return songs
    }

    public func resolveAudio(songID: String) async throws -> ResolvedAudio {
        let page = "\(Self.base)song/\(songID)"
        let html = try await http.text(page, headers: ["Referer": Self.base])
        let head = String(html.prefix(400))
        guard !head.contains("404") else { throw MusicError.noDownloadURL("sgogo 该曲目页面不存在") }
        guard let script = Self.playerScript(in: html),
              let raw = Self.playerValue(script, "url"),
              let url = URL(string: raw) else {
            throw MusicError.noDownloadURL("sgogo 未返回播放地址")
        }
        let ext = AggregatorSupport.normalizedExtension(format: url.pathExtension)
        let format = Self.qualityLabel(in: html, fallback: ext)
        let parsed = AggregatorSupport.parseQualityLabel(format)
        return ResolvedAudio(
            url: url,
            format: AggregatorSupport.normalizedExtension(format: parsed.format, fallback: ext).uppercased(),
            headers: ["Referer": Self.base],
            quality: AggregatorSupport.quality(forFormat: parsed.format ?? ext, bitrate: parsed.bitrate)
        )
    }

    public func lyric(songID: String) async throws -> String? {
        let html = try await http.text("\(Self.base)song/\(songID)", headers: ["Referer": Self.base])
        guard let regex = try? NSRegularExpression(pattern: "<div id=\"songlrc\"[^>]*>([\\s\\S]*?)</div>"),
              let match = regex.firstMatch(in: html, range: NSRange(html.startIndex..., in: html)),
              let range = Range(match.range(at: 1), in: html) else { return nil }
        let text = TextUtils.stripHTML(String(html[range]))
        return text.isEmpty ? nil : text
    }

    private static func value(in html: String, class name: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: "class=\"\(name)\"[^>]*>([\\s\\S]*?)<"),
              let match = regex.firstMatch(in: html, range: NSRange(html.startIndex..., in: html)),
              let range = Range(match.range(at: 1), in: html) else { return "" }
        return AggregatorSupport.clean(String(html[range]))
    }

    private static func playerScript(in html: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: "new APlayer\\(([\\s\\S]*?)\\}\\);"),
              let match = regex.firstMatch(in: html, range: NSRange(html.startIndex..., in: html)),
              let range = Range(match.range(at: 1), in: html) else { return nil }
        return String(html[range])
    }

    private static func playerValue(_ script: String, _ key: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: "\\b\(key)\\s*:\\s*['\"]([^'\"]+)['\"]"),
              let match = regex.firstMatch(in: script, range: NSRange(script.startIndex..., in: script)),
              let range = Range(match.range(at: 1), in: script) else { return nil }
        return String(script[range]).replacingOccurrences(of: "\\/", with: "/")
    }

    private static func qualityLabel(in html: String, fallback: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: "【格式:\\s*([^|】]+)"),
              let match = regex.firstMatch(in: html, range: NSRange(html.startIndex..., in: html)),
              let range = Range(match.range(at: 1), in: html) else { return fallback }
        return String(html[range])
    }
}
