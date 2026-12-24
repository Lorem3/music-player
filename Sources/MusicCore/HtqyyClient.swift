import Foundation

/// 好听轻音乐网（HTQYY）：站点只提供纯音乐，播放页脚本拼接 m4a 直链。
public struct HtqyyClient: Sendable {
    private static let base = "http://www.htqyy.com/"
    private static let referer = "http://www.htqyy.com/"

    private let http: HTTPClient

    public init(http: HTTPClient = .shared) {
        self.http = http
    }

    public func search(keyword: String, limit: Int) async throws -> [Song] {
        let query = keyword.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? keyword
        let html = try await http.text("\(Self.base)home/search?wd=\(query)", headers: ["Referer": Self.referer])
        guard let regex = try? NSRegularExpression(
            pattern: "<li class=\"musicItem\">\\s*<input[^>]*value=\"(\\d+)\"[\\s\\S]*?class=\"title\"><a href=\"/play/\\d+\"[^>]*title=\"([^\"]*)\"[\\s\\S]*?class=\"artistName\"><a[^>]*>([^<]*)</a>[\\s\\S]*?class=\"albumName\"><a[^>]*>([^<]*)</a>"
        ) else { return [] }
        let ns = html as NSString
        var songs: [Song] = []
        for match in regex.matches(in: html, range: NSRange(location: 0, length: ns.length)) {
            guard match.numberOfRanges > 4 else { continue }
            let identifier = ns.substring(with: match.range(at: 1))
            let title = TextUtils.stripHTML(ns.substring(with: match.range(at: 2)))
            let artist = TextUtils.stripHTML(ns.substring(with: match.range(at: 3)))
            let album = TextUtils.stripHTML(ns.substring(with: match.range(at: 4)))
            guard !title.isEmpty else { continue }
            songs.append(Song(
                id: "htqyy-\(identifier)",
                source: .htqyy,
                songName: title,
                singers: artist.isEmpty ? "未知艺人" : artist,
                album: album,
                identifier: identifier,
                format: "M4A",
                payload: SongPayload(extra: ["page": "\(Self.base)play/\(identifier)"])
            ))
            if songs.count >= limit { break }
        }
        return songs
    }

    public func resolveAudio(songID: String) async throws -> ResolvedAudio {
        let page = "\(Self.base)play/\(songID)"
        let html = try await http.text(page, headers: ["Referer": Self.referer])
        guard let host = Self.value(in: html, "var fileHost=\"") else {
            throw MusicError.noDownloadURL("好听轻音乐网未返回播放地址")
        }
        guard let relative = Self.value(in: html, "var mp3=\"") else {
            throw MusicError.noDownloadURL("好听轻音乐网未返回播放路径")
        }
        guard let url = URL(string: host + relative) else {
            throw MusicError.noDownloadURL("好听轻音乐网地址无效")
        }
        let format = Self.value(in: html, "var format = \"") ?? "m4a"
        return ResolvedAudio(
            url: url,
            format: format.uppercased(),
            headers: ["Referer": Self.referer],
            quality: AggregatorSupport.quality(forFormat: format, bitrate: nil)
        )
    }

    private static func value(in html: String, _ marker: String) -> String? {
        guard let start = html.range(of: marker) else { return nil }
        guard let end = html.range(of: "\";", range: start.upperBound..<html.endIndex) else { return nil }
        let value = String(html[start.upperBound..<end.lowerBound])
        return value.isEmpty ? nil : value.replacingOccurrences(of: "\\/", with: "/")
    }
}
