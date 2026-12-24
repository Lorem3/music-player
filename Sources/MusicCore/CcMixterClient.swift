import Foundation

public struct CcMixterClient: Sendable {
    private let http: HTTPClient

    public init(http: HTTPClient = .shared) {
        self.http = http
    }

    private static let headers: [String: String] = [
        "Accept": "application/xml, text/xml, */*",
        "User-Agent": HTTPClient.userAgent,
    ]

    private static let audioExtensions: Set<String> = ["mp3", "flac", "ogg", "oga", "m4a", "wav"]

    public func search(keyword: String, limit: Int) async throws -> [Song] {
        var components = URLComponents(string: "https://ccmixter.org/api/query")!
        components.queryItems = [
            URLQueryItem(name: "f", value: "xspf"),
            URLQueryItem(name: "search", value: keyword),
            URLQueryItem(name: "limit", value: String(max(limit, 1))),
        ]
        guard let url = components.url else { throw MusicError.badURL("ccMixter 搜索") }
        let data = try await http.data(url.absoluteString, headers: Self.headers)
        let parser = XSPFParser()
        let parserInstance = XMLParser(data: data)
        parserInstance.delegate = parser
        guard parserInstance.parse() else {
            throw MusicError.parseFailed("ccMixter 搜索返回无法解析")
        }
        return parser.tracks.compactMap(Self.makeSong).prefix(max(limit, 1)).map { $0 }
    }

    public func resolveDownload(location: String) async throws -> ResolvedAudio {
        guard let url = URL(string: location), ["http", "https"].contains(url.scheme?.lowercased() ?? "") else {
            throw MusicError.noDownloadURL("ccMixter 未提供有效的音频地址")
        }
        let ext = url.pathExtension.lowercased()
        guard Self.audioExtensions.contains(ext) else {
            throw MusicError.noDownloadURL("ccMixter 文件不是受支持的音频格式")
        }
        return ResolvedAudio(
            url: url,
            format: ext.uppercased(),
            quality: ext == "flac" || ext == "wav" ? .lossless : .standard
        )
    }

    private static func makeSong(_ track: XSPFTrack) -> Song? {
        guard !track.location.isEmpty,
              let url = URL(string: track.location) else { return nil }
        let ext = url.pathExtension.lowercased()
        guard audioExtensions.contains(ext) else { return nil }
        let name = track.title.isEmpty ? url.deletingPathExtension().lastPathComponent : track.title
        let licenseName = licenseDisplayName(track.licenseURL)
        var attribution = track.creator
        if !track.licenseURL.isEmpty {
            attribution = attribution.isEmpty ? track.licenseURL : "\(attribution) · \(track.licenseURL)"
        }
        return Song(
            source: .ccmixter,
            songName: name,
            singers: track.creator.isEmpty ? "ccMixter" : track.creator,
            album: "",
            identifier: track.identifier.isEmpty ? track.location : track.identifier,
            format: ext.uppercased(),
            coverURL: track.imageURL.flatMap(URL.init(string:)),
            payload: SongPayload(extra: ["location": track.location]),
            quality: ext == "flac" || ext == "wav" ? .lossless : .standard,
            license: licenseName,
            attribution: attribution.isEmpty ? nil : attribution
        )
    }

    private static func licenseDisplayName(_ url: String) -> String? {
        guard !url.isEmpty else { return nil }
        let lower = url.lowercased()
        guard let range = lower.range(of: "/licenses/") else { return url }
        let parts = lower[range.upperBound...]
            .split(separator: "/")
            .map(String.init)
        guard parts.count >= 2 else { return url }
        let kinds = parts[0].split(separator: "-").map { $0.uppercased() }
        return (["CC"] + kinds + [parts[1]]).joined(separator: " ")
    }
}

private struct XSPFTrack {
    var location = ""
    var identifier = ""
    var title = ""
    var creator = ""
    var licenseURL = ""
    var imageURL: String?
}

private final class XSPFParser: NSObject, XMLParserDelegate {
    private(set) var tracks: [XSPFTrack] = []
    private var current: XSPFTrack?
    private var currentElement = ""
    private var buffer = ""
    private var metaRel = ""

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String] = [:]
    ) {
        currentElement = elementName
        buffer = ""
        switch elementName {
        case "track":
            current = XSPFTrack()
        case "meta":
            metaRel = attributeDict["rel"] ?? ""
        default:
            break
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        buffer += string
    }

    func parser(
        _ parser: XMLParser,
        didEndElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?
    ) {
        let text = buffer.trimmingCharacters(in: .whitespacesAndNewlines)
        if current != nil {
            switch elementName {
            case "location": current?.location = text
            case "identifier": current?.identifier = text
            case "title": current?.title = text
            case "creator": current?.creator = text
            case "image": current?.imageURL = text.isEmpty ? nil : text
            case "meta":
                if metaRel.lowercased().contains("/licenses/") {
                    current?.licenseURL = metaRel
                } else if text.lowercased().contains("/licenses/") {
                    current?.licenseURL = text
                }
            case "track":
                if let current { tracks.append(current) }
                self.current = nil
            default:
                break
            }
        }
        buffer = ""
        if elementName == "meta" { metaRel = "" }
    }
}