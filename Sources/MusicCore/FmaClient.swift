import Foundation

public struct FmaClient: Sendable {
    private let http: HTTPClient

    public init(http: HTTPClient = .shared) {
        self.http = http
    }

    private static let headers: [String: String] = [
        "Accept": "text/html,application/xhtml+xml",
        "User-Agent": HTTPClient.userAgent,
    ]

    private static let audioExtensions: Set<String> = ["mp3", "ogg", "oga", "flac", "m4a", "wav"]

    public func search(keyword: String, limit: Int) async throws -> [Song] {
        let count = max(limit, 1)
        var components = URLComponents(string: "https://freemusicarchive.org/search")!
        components.queryItems = [
            URLQueryItem(name: "quicksearch", value: keyword),
            URLQueryItem(name: "pageSize", value: String(count)),
            URLQueryItem(name: "page", value: "1"),
        ]
        guard let url = components.url else { throw MusicError.badURL("FMA 搜索") }
        let html = try await http.text(url.absoluteString, headers: Self.headers)
        let summaries = Self.searchItems(in: html)
        guard !summaries.isEmpty else { return [] }

        var details: [String: FmaDetail] = [:]
        await withTaskGroup(of: (String, FmaDetail?).self) { group in
            for item in summaries.prefix(count) {
                group.addTask {
                    (item.id, await Self.loadDetail(item.url, http: http))
                }
            }
            for await (id, detail) in group {
                if let detail { details[id] = detail }
            }
        }
        return summaries.prefix(count).compactMap { Self.makeSong($0, detail: details[$0.id]) }
    }

    public func resolveDownload(fileURL: String) async throws -> ResolvedAudio {
        guard let url = URL(string: fileURL), ["http", "https"].contains(url.scheme?.lowercased() ?? "") else {
            throw MusicError.noDownloadURL("FMA 未提供有效的音频地址")
        }
        let ext = url.pathExtension.lowercased()
        guard Self.audioExtensions.contains(ext) else {
            throw MusicError.noDownloadURL("FMA 文件不是受支持的音频格式")
        }
        return ResolvedAudio(
            url: url,
            format: ext.uppercased(),
            headers: ["User-Agent": HTTPClient.userAgent],
            quality: ext == "flac" || ext == "wav" ? .lossless : .standard
        )
    }

    private struct Summary {
        let id: String
        let title: String
        let artist: String
        let url: String
        let downloadURL: String?
    }

    private struct FmaDetail {
        var album = ""
        var fileURL: String?
        var downloadURL: String?
        var licenseURL: String?
    }

    private static func searchItems(in html: String) -> [Summary] {
        let pattern = "data-track-info='([^']+)'"
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        let range = NSRange(html.startIndex..., in: html)
        var results: [Summary] = []
        var seen = Set<String>()
        for match in regex.matches(in: html, range: range) {
            guard let capture = Range(match.range(at: 1), in: html) else { continue }
            let jsonText = TextUtils.decodeHTMLEntities(String(html[capture]))
            guard let data = jsonText.data(using: .utf8),
                  let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let id = string(object["id"]),
                  let title = string(object["title"]),
                  let url = string(object["url"]),
                  !title.isEmpty else { continue }
            guard seen.insert(id).inserted else { continue }
            results.append(Summary(
                id: id,
                title: TextUtils.decodeHTMLEntities(title),
                artist: TextUtils.decodeHTMLEntities(string(object["artistName"]) ?? "FMA"),
                url: url,
                downloadURL: string(object["downloadUrl"])
            ))
        }
        return results
    }

    private static func loadDetail(_ urlString: String, http: HTTPClient) async -> FmaDetail? {
        guard let html = try? await http.text(urlString, headers: headers) else { return nil }
        var detail = FmaDetail()
        let pattern = "data-track-info='([^']+)'"
        if let regex = try? NSRegularExpression(pattern: pattern),
           let match = regex.firstMatch(in: html, range: NSRange(html.startIndex..., in: html)),
           let capture = Range(match.range(at: 1), in: html) {
            let jsonText = TextUtils.decodeHTMLEntities(String(html[capture]))
            if let data = jsonText.data(using: .utf8),
               let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                detail.album = string(object["albumTitle"]) ?? ""
                detail.fileURL = string(object["fileUrl"])
                detail.downloadURL = string(object["downloadUrl"])
            }
        }
        if let licenseRange = html.range(of: "creativecommons.org/(licenses|publicdomain)/[^\"'<> ]+", options: .regularExpression) {
            detail.licenseURL = String(html[licenseRange])
        }
        return detail
    }

    private static func makeSong(_ summary: Summary, detail: FmaDetail?) -> Song? {
        guard let fileURL = detail?.fileURL ?? detail?.downloadURL ?? summary.downloadURL,
              let url = URL(string: fileURL) else { return nil }
        let ext = url.pathExtension.lowercased()
        guard audioExtensions.contains(ext) else { return nil }
        let license = detail?.licenseURL.flatMap(licenseName)
        var attribution = summary.artist
        if let licenseURL = detail?.licenseURL, !licenseURL.isEmpty {
            attribution = "\(summary.artist) · \(licenseURL)"
        }
        return Song(
            source: .fma,
            songName: summary.title,
            singers: summary.artist,
            album: detail?.album ?? "",
            identifier: summary.id,
            format: ext.uppercased(),
            payload: SongPayload(extra: [
                "fileURL": fileURL,
                "pageURL": summary.url,
            ]),
            quality: ext == "flac" || ext == "wav" ? .lossless : .standard,
            license: license,
            attribution: attribution.isEmpty ? nil : attribution
        )
    }

    private static func licenseName(_ urlString: String) -> String? {
        let lower = urlString.lowercased()
        if lower.contains("/publicdomain/zero/") { return "CC0 1.0" }
        guard let range = lower.range(of: "/licenses/") else { return urlString }
        let parts = lower[range.upperBound...].split(separator: "/").map(String.init)
        guard parts.count >= 2 else { return urlString }
        let kinds = parts[0].split(separator: "-").map { $0.uppercased() }
        return (["CC"] + kinds + [parts[1]]).joined(separator: " ")
    }

    private static func string(_ value: Any?) -> String? {
        if let text = value as? String, !text.isEmpty { return text }
        if let number = value as? NSNumber { return number.stringValue }
        return nil
    }
}