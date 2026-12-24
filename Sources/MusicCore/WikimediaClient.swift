import Foundation

public struct WikimediaClient: Sendable {
    private let http: HTTPClient

    public init(http: HTTPClient = .shared) {
        self.http = http
    }

    private static let host = "https://commons.wikimedia.org/w/api.php"
    private static let headers: [String: String] = [
        "Accept": "application/json",
        "User-Agent": "LingdouMusic/1.0 (https://github.com/; music downloader)",
    ]

    public func search(keyword: String, limit: Int) async throws -> [Song] {
        var components = URLComponents(string: Self.host)!
        components.queryItems = [
            URLQueryItem(name: "action", value: "query"),
            URLQueryItem(name: "format", value: "json"),
            URLQueryItem(name: "generator", value: "search"),
            URLQueryItem(name: "gsrsearch", value: "\(keyword) filetype:audio"),
            URLQueryItem(name: "gsrnamespace", value: "6"),
            URLQueryItem(name: "gsrlimit", value: String(max(limit, 1))),
            URLQueryItem(name: "prop", value: "imageinfo"),
            URLQueryItem(name: "iiprop", value: "url|size|mime|extmetadata"),
            URLQueryItem(name: "iiextmetadatafilter", value: "LicenseShortName|Artist|LicenseUrl|Credit"),
            URLQueryItem(name: "iiurlwidth", value: "300"),
        ]
        guard let url = components.url else { throw MusicError.badURL("Wikimedia 搜索") }
        let data = try await http.data(url.absoluteString, headers: Self.headers)
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let query = root["query"] as? [String: Any],
              let pages = query["pages"] as? [String: Any] else {
            throw MusicError.parseFailed("Wikimedia 搜索返回无法解析")
        }
        let ordered = pages.values
            .compactMap { $0 as? [String: Any] }
            .sorted { (Self.int($0["index"]) ?? 0) < (Self.int($1["index"]) ?? 0) }
        return ordered.compactMap(Self.parsePage).prefix(max(limit, 1)).map { $0 }
    }

    private static func parsePage(_ page: [String: Any]) -> Song? {
        guard let title = page["title"] as? String,
              let info = (page["imageinfo"] as? [[String: Any]])?.first,
              let urlString = info["url"] as? String,
              let fileURL = URL(string: urlString) else { return nil }
        let mime = (info["mime"] as? String)?.lowercased() ?? ""
        let ext = Self.fileExtension(for: mime, url: fileURL)
        guard !ext.isEmpty else { return nil }
        let metadata = info["extmetadata"] as? [String: Any] ?? [:]
        let license = Self.metadataValue(metadata["LicenseShortName"])
        let licenseURL = Self.metadataValue(metadata["LicenseUrl"])
        let artist = Self.metadataValue(metadata["Artist"])
        let credit = Self.metadataValue(metadata["Credit"])
        var attributionParts: [String] = []
        if !artist.isEmpty { attributionParts.append(artist) }
        if !credit.isEmpty, credit != artist { attributionParts.append(credit) }
        if !licenseURL.isEmpty { attributionParts.append(licenseURL) }
        let cleaned = Self.cleanFilename(title)
        let duration = (info["duration"] as? NSNumber)?.doubleValue
        return Song(
            source: .wikimedia,
            songName: cleaned,
            singers: artist.isEmpty ? "Wikimedia Commons" : artist,
            album: "",
            identifier: title,
            format: ext.uppercased(),
            fileSizeBytes: (info["size"] as? NSNumber)?.int64Value,
            durationSeconds: duration.map { Int($0.rounded()) },
            coverURL: nil,
            payload: SongPayload(extra: ["pageTitle": title]),
            quality: Self.quality(for: ext),
            license: license.isEmpty ? nil : license,
            attribution: attributionParts.isEmpty ? nil : attributionParts.joined(separator: " · ")
        )
    }

    public func resolveDownload(title: String) async throws -> ResolvedAudio {
        var components = URLComponents(string: Self.host)!
        components.queryItems = [
            URLQueryItem(name: "action", value: "query"),
            URLQueryItem(name: "format", value: "json"),
            URLQueryItem(name: "titles", value: title),
            URLQueryItem(name: "prop", value: "imageinfo"),
            URLQueryItem(name: "iiprop", value: "url|size|mime"),
        ]
        guard let url = components.url else { throw MusicError.badURL("Wikimedia 取流") }
        let data = try await http.data(url.absoluteString, headers: Self.headers)
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let query = root["query"] as? [String: Any],
              let pages = query["pages"] as? [String: Any],
              let info = pages.values
                .compactMap({ $0 as? [String: Any] })
                .compactMap({ ($0["imageinfo"] as? [[String: Any]])?.first })
                .first,
              let urlString = info["url"] as? String else {
            throw MusicError.noDownloadURL("Wikimedia 未找到该音频文件")
        }
        var audioURL = URL(string: urlString)
        if var parts = audioURL.flatMap({ URLComponents(url: $0, resolvingAgainstBaseURL: false) }) {
            parts.queryItems = parts.queryItems?.filter { !($0.name.hasPrefix("utm_")) }
            if parts.queryItems?.isEmpty == true { parts.queryItems = nil }
            audioURL = parts.url
        }
        guard let audioURL else { throw MusicError.badURL("Wikimedia 文件地址无效") }
        let mime = (info["mime"] as? String)?.lowercased() ?? ""
        let ext = Self.fileExtension(for: mime, url: audioURL)
        guard !ext.isEmpty else {
            throw MusicError.noDownloadURL("Wikimedia 文件不是受支持的音频格式")
        }
        return ResolvedAudio(
            url: audioURL,
            format: ext.uppercased(),
            fileSizeBytes: (info["size"] as? NSNumber)?.int64Value,
            quality: Self.quality(for: ext)
        )
    }

    private static func fileExtension(for mime: String, url: URL) -> String {
        let pathExt = url.pathExtension.lowercased()
        switch mime {
        case "audio/mpeg", "audio/mp3": return "mp3"
        case "audio/flac", "audio/x-flac": return "flac"
        case "audio/ogg", "application/ogg": return pathExt == "oga" ? "ogg" : (pathExt.isEmpty ? "ogg" : pathExt)
        case "audio/wav", "audio/x-wav": return "wav"
        case "audio/mp4", "audio/x-m4a": return "m4a"
        case "audio/aac": return "aac"
        case "audio/opus": return "opus"
        default:
            return ["mp3", "flac", "ogg", "oga", "wav", "m4a", "aac", "opus"].contains(pathExt) ? pathExt : ""
        }
    }

    private static func quality(for ext: String) -> AudioQuality? {
        switch ext {
        case "flac", "wav": return .lossless
        case "mp3", "m4a", "aac", "oga", "ogg", "opus": return .standard
        default: return nil
        }
    }

    private static func metadataValue(_ value: Any?) -> String {
        guard let object = value as? [String: Any], let raw = object["value"] as? String else { return "" }
        return stripHTML(raw).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func stripHTML(_ text: String) -> String {
        let withoutTags = text.replacingOccurrences(
            of: "<[^>]+>",
            with: " ",
            options: .regularExpression
        )
        return TextUtils.decodeHTMLEntities(withoutTags)
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func cleanFilename(_ title: String) -> String {
        var name = title
        if name.hasPrefix("File:") { name = String(name.dropFirst(5)) }
        if let dot = name.lastIndex(of: "."), name.distance(from: name.startIndex, to: dot) > 0 {
            let ext = name[name.index(after: dot)...].lowercased()
            if ["mp3", "flac", "ogg", "oga", "wav", "m4a", "aac", "opus"].contains(ext) {
                name = String(name[..<dot])
            }
        }
        return name.replacingOccurrences(of: "_", with: " ").trimmingCharacters(in: .whitespaces)
    }

    private static func int(_ value: Any?) -> Int? {
        if let number = value as? NSNumber { return number.intValue }
        if let text = value as? String { return Int(text) }
        return nil
    }
}