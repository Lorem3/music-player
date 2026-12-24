import Foundation

public struct OpenGameArtClient: Sendable {
    private let http: HTTPClient

    public init(http: HTTPClient = .shared) {
        self.http = http
    }

    private static let headers: [String: String] = [
        "Accept": "text/html,application/xhtml+xml",
        "User-Agent": HTTPClient.userAgent,
    ]

    private static let audioExtensions: Set<String> = ["mp3", "ogg", "oga", "flac", "wav"]

    public func search(keyword: String, limit: Int) async throws -> [Song] {
        let count = max(limit, 1)
        var components = URLComponents(string: "https://opengameart.org/art-search")!
        components.queryItems = [URLQueryItem(name: "keys", value: keyword)]
        guard let url = components.url else { throw MusicError.badURL("OpenGameArt 搜索") }
        let html = try await http.text(url.absoluteString, headers: Self.headers)
        let items = Self.searchItems(in: html)
        guard !items.isEmpty else { return [] }

        var details: [String: OgaDetail] = [:]
        await withTaskGroup(of: (String, OgaDetail?).self) { group in
            for item in items.prefix(count) {
                group.addTask {
                    (item.path, await Self.loadDetail(item.path, http: http))
                }
            }
            for await (path, detail) in group {
                if let detail { details[path] = detail }
            }
        }
        return items.prefix(count).compactMap { Self.makeSong($0, detail: details[$0.path]) }
    }

    public func resolveDownload(fileURL: String) async throws -> ResolvedAudio {
        guard let url = URL(string: fileURL), ["http", "https"].contains(url.scheme?.lowercased() ?? "") else {
            throw MusicError.noDownloadURL("OpenGameArt 未提供有效的音频地址")
        }
        let ext = url.pathExtension.lowercased()
        guard Self.audioExtensions.contains(ext) else {
            throw MusicError.noDownloadURL("OpenGameArt 文件不是受支持的音频格式")
        }
        return ResolvedAudio(
            url: url,
            format: ext.uppercased(),
            headers: ["User-Agent": HTTPClient.userAgent],
            quality: ext == "flac" || ext == "wav" ? .lossless : .standard
        )
    }

    private struct Summary {
        let path: String
        let title: String
        let fileURL: String
    }

    private struct OgaDetail {
        var author = ""
        var license = ""
    }

    private static func searchItems(in html: String) -> [Summary] {
        let chunks = html.components(separatedBy: "views-row")
        let titlePattern = "<span class=\"art-preview-title\"><a href=\"(/content/[^\"]+)\">([^<]+)</a>"
        let filePattern = "data-mp3-url='([^']+)'"
        let titleRegex = try? NSRegularExpression(pattern: titlePattern)
        let fileRegex = try? NSRegularExpression(pattern: filePattern)
        var items: [Summary] = []
        var seen = Set<String>()
        for chunk in chunks {
            guard let titleRegex, let fileRegex else { break }
            let range = NSRange(chunk.startIndex..., in: chunk)
            guard let titleMatch = titleRegex.firstMatch(in: chunk, range: range),
                  let pathRange = Range(titleMatch.range(at: 1), in: chunk),
                  let nameRange = Range(titleMatch.range(at: 2), in: chunk),
                  let fileMatch = fileRegex.firstMatch(in: chunk, range: range),
                  let fileRange = Range(fileMatch.range(at: 1), in: chunk) else { continue }
            let path = String(chunk[pathRange])
            guard seen.insert(path).inserted else { continue }
            let title = TextUtils.decodeHTMLEntities(String(chunk[nameRange]))
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let fileURL = TextUtils.decodeHTMLEntities(String(chunk[fileRange]))
            guard !title.isEmpty, !fileURL.isEmpty else { continue }
            items.append(Summary(path: path, title: title, fileURL: fileURL))
        }
        return items
    }

    private static func loadDetail(_ path: String, http: HTTPClient) async -> OgaDetail? {
        guard let url = URL(string: path, relativeTo: URL(string: "https://opengameart.org"))?.absoluteString,
              let html = try? await http.text(url, headers: headers) else { return nil }
        var detail = OgaDetail()
        if let authorRange = html.range(
            of: "Author:&nbsp;</div><div class=\"field-items\"><div class=\"field-item even\"><span class='username'><a[^>]*>([^<]+)",
            options: .regularExpression
        ) {
            let fragment = String(html[authorRange])
            if let start = fragment.range(of: ">", options: .backwards) {
                detail.author = String(fragment[start.upperBound...])
                    .replacingOccurrences(of: "</a>", with: "")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
        if let licenseRange = html.range(
            of: "<div class='license-name'>([^<]+)</div>",
            options: .regularExpression
        ) {
            let fragment = String(html[licenseRange])
            detail.license = fragment
                .replacingOccurrences(of: "<div class='license-name'>", with: "")
                .replacingOccurrences(of: "</div>", with: "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return detail
    }

    private static func makeSong(_ item: Summary, detail: OgaDetail?) -> Song? {
        guard let url = URL(string: item.fileURL) else { return nil }
        let ext = url.pathExtension.lowercased()
        guard audioExtensions.contains(ext) else { return nil }
        let author = (detail?.author).flatMap { $0.isEmpty ? nil : $0 } ?? "OpenGameArt"
        let license = (detail?.license).flatMap { $0.isEmpty ? nil : $0 }
        var attribution = author
        if let pageURL = URL(string: item.path, relativeTo: URL(string: "https://opengameart.org"))?.absoluteString {
            attribution = "\(author) · \(pageURL)"
        }
        return Song(
            source: .openGameArt,
            songName: item.title,
            singers: author,
            album: "",
            identifier: item.path,
            format: ext.uppercased(),
            payload: SongPayload(extra: [
                "fileURL": item.fileURL,
                "pageURL": URL(string: item.path, relativeTo: URL(string: "https://opengameart.org"))?.absoluteString ?? item.path,
            ]),
            quality: ext == "flac" || ext == "wav" ? .lossless : .standard,
            license: license,
            attribution: attribution
        )
    }
}