import Foundation
import CryptoKit

public struct PodcastClient: Sendable {
    private let http: HTTPClient

    public init(http: HTTPClient = .shared) {
        self.http = http
    }

    public static let shared = PodcastClient()

    public static let maxEpisodes = 300

    public func searchShows(source: PodcastSource, keyword: String, limit: Int = 12) async throws -> [PodcastShow] {
        let term = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty else { return [] }
        switch source {
        case .apple, .ximalaya, .lizhi, .lanting:
            var shows = try await itunesSearch(term: term, limit: max(limit, 1))
            if source != .apple {
                let hosts = Self.hostTokens(for: source)
                shows = shows.filter { show in
                    let feed = show.feedURL?.absoluteString.lowercased() ?? ""
                    let page = show.pageURL?.absoluteString.lowercased() ?? ""
                    return hosts.contains(where: { feed.contains($0) || page.contains($0) })
                }
                if shows.isEmpty {
                    throw MusicError.parseFailed("\(source.displayName)目录中暂未找到可免登录的节目。可在订阅页粘贴专辑/单集链接或 RSS。")
                }
            }
            return Array(shows.prefix(max(limit, 1)))
        case .rss:
            throw MusicError.parseFailed("RSS 订阅请直接粘贴节目 RSS 地址")
        }
    }

    public func hotShows(limit: Int = 30) async throws -> [PodcastShow] {
        let entries = try await topPodcastEntries(limit: limit)
        return entries.compactMap(Self.show(fromChartEntry:))
    }

    public func recommendedShows(source: PodcastSource, limit: Int = 12) async throws -> [PodcastShow] {
        let capped = max(1, limit)
        switch source {
        case .apple:
            return try await hotShows(limit: capped)
        case .ximalaya, .lizhi, .lanting:
            let curated = try await hotShows(on: source, limit: capped)
            if curated.count >= min(6, capped) {
                return curated
            }
            let fallback = (try? await platformSearchShows(source: source, limit: capped)) ?? []
            return Array(Self.dedupe(curated + fallback).prefix(capped))
        case .rss:
            return []
        }
    }

    private func topPodcastEntries(limit: Int) async throws -> [[String: Any]] {
        let capped = min(200, max(1, limit))
        let url = "https://itunes.apple.com/cn/rss/toppodcasts/limit=\(capped)/json"
        let data = try await http.data(url)
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let feed = object["feed"] as? [String: Any],
              let entries = feed["entry"] as? [[String: Any]] else {
            throw MusicError.parseFailed("热门播客榜单返回无法解析")
        }
        return entries
    }

    private static func show(fromChartEntry entry: [String: Any]) -> PodcastShow? {
        guard let title = label(entry["im:name"]), !title.isEmpty else { return nil }
        let pageURL = (entry["link"] as? [String: Any])
            .flatMap { $0["attributes"] as? [String: Any] }
            .flatMap { $0["href"] as? String }
            .flatMap(URL.init(string:))
        let pageString = pageURL?.absoluteString ?? ""
        let id = (entry["id"] as? [String: Any])
            .flatMap { $0["attributes"] as? [String: Any] }
            .flatMap { $0["im:id"] as? String }
            ?? firstMatch(pageString, pattern: "/id(\\d+)")
        guard let id else { return nil }
        let images = (entry["im:image"] as? [[String: Any]])?.compactMap(label) ?? []
        return PodcastShow(
            showID: "apple-\(id)",
            source: .apple,
            title: title,
            author: label(entry["im:artist"]) ?? "",
            summary: label(entry["summary"]) ?? "",
            coverURL: images.last.flatMap(URL.init(string:)),
            pageURL: pageURL
        )
    }

    private func hotShows(on source: PodcastSource, limit: Int) async throws -> [PodcastShow] {
        let hosts = Self.hostTokens(for: source)
        guard !hosts.isEmpty else { return [] }
        let entries = try await topPodcastEntries(limit: 200)
        let shows = entries.compactMap(Self.show(fromChartEntry:))
        let ids = shows.compactMap { Self.appleItunesID(from: $0.showID) }
        let feeds = try await feedURLs(itunesIDs: ids)
        let matched = shows.compactMap { show -> PodcastShow? in
            guard let id = Self.appleItunesID(from: show.showID),
                  let feed = feeds[id] else { return nil }
            let feedText = feed.absoluteString.lowercased()
            let pageText = show.pageURL?.absoluteString.lowercased() ?? ""
            guard hosts.contains(where: { feedText.contains($0) || pageText.contains($0) }) else { return nil }
            var resolved = show
            resolved.feedURL = feed
            return resolved
        }
        return Array(matched.prefix(limit))
    }

    private func feedURLs(itunesIDs: [String]) async throws -> [String: URL] {
        guard !itunesIDs.isEmpty else { return [:] }
        var feeds: [String: URL] = [:]
        var index = 0
        while index < itunesIDs.count {
            let chunk = Array(itunesIDs[index..<min(index + 100, itunesIDs.count)])
            index += 100
            let url = "https://itunes.apple.com/lookup?id=\(chunk.joined(separator: ","))&entity=podcast&country=cn"
            let data = try await http.data(url)
            guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let results = object["results"] as? [[String: Any]] else { continue }
            for item in results {
                guard let feedString = item["feedUrl"] as? String,
                      let feed = URL(string: feedString),
                      let id = Self.int(item["collectionId"]).map(String.init) ?? Self.string(item["trackId"]) else { continue }
                feeds[id] = feed
            }
        }
        return feeds
    }

    private func platformSearchShows(source: PodcastSource, limit: Int) async throws -> [PodcastShow] {
        let hosts = Self.hostTokens(for: source)
        guard !hosts.isEmpty else { return [] }
        let terms: [String]
        switch source {
        case .ximalaya: terms = ["有声书", "播客"]
        case .lizhi: terms = ["荔枝", "播客"]
        case .lanting: terms = ["懒人听书", "听书"]
        case .apple, .rss: terms = []
        }
        var shows: [PodcastShow] = []
        for term in terms {
            guard shows.count < limit else { break }
            let found = (try? await itunesSearch(term: term, limit: 50)) ?? []
            shows += found.filter { show in
                let feed = show.feedURL?.absoluteString.lowercased() ?? ""
                let page = show.pageURL?.absoluteString.lowercased() ?? ""
                return hosts.contains(where: { feed.contains($0) || page.contains($0) })
            }
            shows = Self.dedupe(shows)
        }
        return Array(shows.prefix(limit))
    }

    private static func dedupe(_ shows: [PodcastShow]) -> [PodcastShow] {
        var seen = Set<String>()
        return shows.filter { seen.insert($0.id).inserted }
    }

    public func episodes(show: PodcastShow, limit: Int = PodcastClient.maxEpisodes) async throws -> [PodcastEpisode] {
        var feedURL = show.feedURL
        if feedURL == nil, show.source == .apple, let itunesID = Self.appleItunesID(from: show.showID) {
            feedURL = try await appleFeedURL(itunesID: itunesID)
        }
        guard let feedURL else {
            throw MusicError.parseFailed("该节目没有可用的 RSS 地址，无法刷新单集")
        }
        var feed = try await parseFeed(url: feedURL)
        if feed.show.title.isEmpty {
            feed = PodcastFeed(show: show, episodes: feed.episodes)
        }
        return Array(feed.episodes.prefix(max(1, limit)))
    }

    public func subscribe(urlString: String) async throws -> PodcastFeed {
        let trimmed = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw MusicError.badURL("空的播客链接") }

        if trimmed.allSatisfy(\.isNumber) {
            return try await ximalayaTrack(id: trimmed)
        }
        if let url = URL(string: trimmed), let host = url.host?.lowercased() {
            if host.contains("podcasts.apple.com"), let id = Self.firstMatch(trimmed, pattern: "/id(\\d+)") {
                return try await appleShow(itunesID: id)
            }
            if host.contains("ximalaya.com") {
                if let albumID = Self.firstMatch(trimmed, pattern: "/album/(\\d+)") {
                    return try await parseFeed(url: URL(string: "https://www.ximalaya.com/album/\(albumID).xml")!)
                }
                if let trackID = Self.firstMatch(trimmed, pattern: "/(?:sound|track)/(\\d+)") {
                    return try await ximalayaTrack(id: trackID)
                }
            }
            if host.contains("lizhi.fm"), let voiceID = Self.firstMatch(trimmed, pattern: "/(?:voice|vod)/(\\d+)") {
                return try await lizhiVoice(id: voiceID)
            }
            if host.contains("lrts.me") || host.contains("lanting") {
                throw MusicError.parseFailed("懒人听书单集需要登录令牌，暂不支持免登录播放。可粘贴该节目的公开 RSS。")
            }
        }

        if let url = URL(string: trimmed), ["http", "https"].contains(url.scheme?.lowercased() ?? "") {
            return try await parseFeed(url: url)
        }
        throw MusicError.badURL("无法识别该播客链接，请粘贴 RSS、Apple Podcasts、喜马拉雅或荔枝链接")
    }

    public func resolve(episode: PodcastEpisode) async throws -> ResolvedAudio {
        guard episode.isFree else {
            throw MusicError.noDownloadURL("该单集为付费/会员内容，已跳过（不尝试绕过）")
        }
        var audioURL = episode.audioURL
        if audioURL == nil {
            guard let feedURL = episode.feedURL else {
                throw MusicError.noDownloadURL("缺少音频地址，且节目没有可用的 RSS")
            }
            let feed = try await parseFeed(url: feedURL)
            audioURL = feed.episodes.first(where: { $0.guid == episode.guid })?.audioURL
        }
        guard let audioURL else {
            throw MusicError.noDownloadURL("该单集没有公开的音频地址")
        }
        let ext = audioURL.pathExtension.lowercased()
        var format = Self.formatName(ext: ext)
        var contentType: String?
        var size: Int64?
        let headers = Self.headers(for: audioURL)
        var audio = ResolvedAudio(
            url: audioURL,
            format: format,
            headers: headers,
            isHLS: ext == "m3u8"
        )
        if let probe = try? await DownloadPreflight.probe(audio, http: http) {
            contentType = probe.contentType?.lowercased()
            size = probe.contentLength
            if let type = contentType {
                if type.contains("html") || type.contains("json") {
                    throw MusicError.noDownloadURL("该单集返回网页而非音频，可能需要登录或已下架")
                }
                if type.contains("flac") { format = "FLAC" }
                else if type.contains("mpegurl") { format = "M3U8" }
                else if type.contains("mp4") || type.contains("m4a") { format = "M4A" }
                else if type.contains("aac") { format = "AAC" }
                else if type.contains("mpeg") || type.contains("mp3") { format = "MP3" }
            }
        }
        audio = ResolvedAudio(
            url: audio.url,
            format: format,
            fileSizeBytes: size,
            isPreview: episode.isFree == false,
            headers: headers,
            isHLS: audio.isHLS,
            expiresAt: nil,
            quality: format == "FLAC" ? .lossless : nil
        )
        return audio
    }

    // MARK: - Apple Podcasts

    private func appleShow(itunesID: String) async throws -> PodcastFeed {
        let first = try await itunesLookup(id: itunesID)
        guard let feedString = first["feedUrl"] as? String,
              let feedURL = URL(string: feedString) else {
            throw MusicError.parseFailed("Apple Podcasts 未找到该节目")
        }
        var feed = try await parseFeed(url: feedURL)
        feed = PodcastFeed(show: Self.merge(feed.show, with: Self.appleShow(first, source: .apple)), episodes: feed.episodes)
        return feed
    }

    private func appleFeedURL(itunesID: String) async throws -> URL {
        let first = try await itunesLookup(id: itunesID)
        guard let feedString = first["feedUrl"] as? String,
              let feedURL = URL(string: feedString) else {
            throw MusicError.parseFailed("Apple Podcasts 未找到该节目的 RSS 地址")
        }
        return feedURL
    }

    private func itunesLookup(id: String) async throws -> [String: Any] {
        var components = URLComponents(string: "https://itunes.apple.com/lookup")!
        components.queryItems = [
            URLQueryItem(name: "id", value: id),
            URLQueryItem(name: "entity", value: "podcast"),
            URLQueryItem(name: "country", value: "cn"),
        ]
        guard let url = components.url else { throw MusicError.badURL("Apple Podcasts") }
        let data = try await http.data(url.absoluteString)
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let results = object["results"] as? [[String: Any]],
              let first = results.first else {
            throw MusicError.parseFailed("Apple Podcasts 未找到该节目")
        }
        return first
    }

    private func itunesSearch(term: String, limit: Int) async throws -> [PodcastShow] {
        var components = URLComponents(string: "https://itunes.apple.com/search")!
        components.queryItems = [
            URLQueryItem(name: "media", value: "podcast"),
            URLQueryItem(name: "entity", value: "podcast"),
            URLQueryItem(name: "term", value: term),
            URLQueryItem(name: "limit", value: String(min(50, max(1, limit)))),
            URLQueryItem(name: "country", value: "cn"),
        ]
        guard let url = components.url else { throw MusicError.badURL("Apple Podcasts 搜索") }
        let data = try await http.data(url.absoluteString)
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let results = object["results"] as? [[String: Any]] else {
            throw MusicError.parseFailed("Apple Podcasts 搜索返回无法解析")
        }
        let detectedSource: PodcastSource? = {
            if term.contains("喜马拉雅") { return .ximalaya }
            return nil
        }()
        return results.compactMap { item -> PodcastShow? in
            guard let collectionID = Self.int(item["collectionId"]),
                  let title = item["collectionName"] as? String,
                  !title.isEmpty else { return nil }
            let feedString = (item["feedUrl"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            let feedURL = feedString.flatMap(URL.init(string:))
            let source = detectedSource ?? feedURL.map(PodcastSource.detect(feedURL:)) ?? .apple
            return Self.appleShow(item, source: source, collectionID: String(collectionID), feedURL: feedURL)
        }
    }

    private static func appleShow(
        _ item: [String: Any],
        source: PodcastSource,
        collectionID: String? = nil,
        feedURL: URL? = nil
    ) -> PodcastShow {
        let id = collectionID ?? int(item["collectionId"]).map(String.init) ?? UUID().uuidString
        let feed = feedURL ?? (item["feedUrl"] as? String).flatMap(URL.init(string:))
        let artwork = (item["artworkUrl600"] as? String)
            ?? (item["artworkUrl100"] as? String)
            ?? (item["artworkUrl60"] as? String)
        return PodcastShow(
            showID: "apple-\(id)",
            source: source,
            title: (item["collectionName"] as? String) ?? "",
            author: (item["artistName"] as? String) ?? "",
            summary: (item["description"] as? String) ?? "",
            coverURL: artwork.flatMap(URL.init(string:)),
            feedURL: feed,
            pageURL: (item["collectionViewUrl"] as? String).flatMap(URL.init(string:)),
            episodeCount: int(item["trackCount"]),
            updatedAt: nil
        )
    }

    private static func merge(_ feedShow: PodcastShow, with searchShow: PodcastShow) -> PodcastShow {
        PodcastShow(
            showID: feedShow.showID,
            source: feedShow.source,
            title: feedShow.title.isEmpty ? searchShow.title : feedShow.title,
            author: feedShow.author.isEmpty ? searchShow.author : feedShow.author,
            summary: feedShow.summary.isEmpty ? searchShow.summary : feedShow.summary,
            coverURL: feedShow.coverURL ?? searchShow.coverURL,
            feedURL: feedShow.feedURL ?? searchShow.feedURL,
            pageURL: feedShow.pageURL ?? searchShow.pageURL,
            episodeCount: feedShow.episodeCount ?? searchShow.episodeCount,
            updatedAt: feedShow.updatedAt,
            addedAt: searchShow.addedAt
        )
    }

    // MARK: - RSS

    private func parseFeed(url: URL) async throws -> PodcastFeed {
        var requestURL = url
        if requestURL.scheme == "http", var components = URLComponents(url: requestURL, resolvingAgainstBaseURL: false) {
            components.scheme = "https"
            requestURL = components.url ?? requestURL
        }
        let data = try await http.data(requestURL.absoluteString, headers: ["Accept": "application/rss+xml, application/xml, text/xml, */*"])
        let head = String(decoding: data.prefix(512), as: UTF8.self).lowercased()
        if head.contains("<!doctype html") || head.contains("<html") {
            throw MusicError.parseFailed("该节目 RSS 返回了网页而不是订阅源（可能被网络策略拦截），请稍后重试或改用其他节目。")
        }
        let parser = PodcastRSSParser(feedURL: requestURL)
        let feed = try parser.parse(data: data)
        guard !feed.episodes.isEmpty else {
            throw MusicError.parseFailed("RSS 中没有找到可播放的单集")
        }
        return feed
    }

    // MARK: - Ximalaya

    private func ximalayaTrack(id: String) async throws -> PodcastFeed {
        let url = "https://m.ximalaya.com/tracks/\(id).json"
        let data = try await http.data(url, headers: [
            "Accept": "application/json",
            "Referer": "https://www.ximalaya.com/",
        ])
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let title = object["title"] as? String, !title.isEmpty else {
            throw MusicError.parseFailed("喜马拉雅单集解析失败，链接可能已失效")
        }
        let albumID = Self.string(object["album_id"])
        let albumTitle = (object["album_title"] as? String)?.nilIfEmpty ?? "喜马拉雅"
        if let albumID, let feed = try? await parseFeed(url: URL(string: "https://www.ximalaya.com/album/\(albumID).xml")!) {
            let mergedShow = PodcastShow(
                showID: feed.show.showID,
                source: .ximalaya,
                title: feed.show.title.isEmpty ? albumTitle : feed.show.title,
                author: feed.show.author.isEmpty ? (object["nickname"] as? String ?? "") : feed.show.author,
                summary: feed.show.summary,
                coverURL: feed.show.coverURL ?? Self.ximalayaCover(object),
                feedURL: feed.show.feedURL,
                pageURL: URL(string: "https://www.ximalaya.com/album/\(albumID)"),
                episodeCount: feed.show.episodeCount,
                updatedAt: feed.show.updatedAt
            )
            return PodcastFeed(show: mergedShow, episodes: feed.episodes)
        }

        let isFree = !(object["is_paid"] as? Bool ?? false) && !(object["isVipFirst"] as? Bool ?? false)
        let play = (object["play_path_64"] as? String)
            ?? (object["play_path"] as? String)
            ?? (object["play_path_32"] as? String)
        guard let play, let audioURL = URL(string: play) else {
            throw MusicError.noDownloadURL("该喜马拉雅单集没有公开音频地址（可能是会员内容）")
        }
        let showID = albumID.map { "apple-\($0)" } ?? "xmly-\(id)"
        let show = PodcastShow(
            showID: showID,
            source: .ximalaya,
            title: albumTitle,
            author: (object["nickname"] as? String) ?? "",
            coverURL: Self.ximalayaCover(object),
            feedURL: albumID.flatMap { URL(string: "https://www.ximalaya.com/album/\($0).xml") },
            pageURL: albumID.flatMap { URL(string: "https://www.ximalaya.com/album/\($0)") }
        )
        let episode = PodcastEpisode(
            showID: showID,
            showTitle: albumTitle,
            source: .ximalaya,
            guid: "xmly_track_\(id)",
            title: title,
            author: show.author,
            summary: (object["intro"] as? String) ?? "",
            audioURL: audioURL,
            feedURL: show.feedURL,
            pageURL: URL(string: "https://www.ximalaya.com/sound/\(id)"),
            coverURL: show.coverURL,
            durationSeconds: Self.int(object["duration"]),
            publishedAt: nil,
            fileSizeBytes: nil,
            isFree: isFree
        )
        return PodcastFeed(show: show, episodes: [episode])
    }

    private func lizhiVoice(id: String) async throws -> PodcastFeed {
        let page = "https://www.lizhi.fm/voice/\(id)"
        guard let html = try? await http.text(page) else {
            throw MusicError.parseFailed("荔枝单集页面无法访问")
        }
        let name = Self.firstMatch(html, pattern: "<title>([^<]+)</title>")?
            .replacingOccurrences(of: " - 荔枝", with: "") ?? "荔枝单集"
        let candidates = [
            Self.firstMatch(html, pattern: "\"(https?:\\\\/\\\\/[^\"]+?\\.(?:mp3|m4a)[^\"]*)\""),
            Self.firstMatch(html, pattern: "src=\"(https?://[^\"]+\\.(?:mp3|m4a)[^\"]*)\""),
        ]
        guard let raw = candidates.compactMap({ $0 }).first,
              let audioURL = URL(string: raw.replacingOccurrences(of: "\\/", with: "/")) else {
            throw MusicError.noDownloadURL("未能从荔枝页面提取音频地址，该单集可能仅限登录播放")
        }
        let show = PodcastShow(showID: "lizhi-\(id)", source: .lizhi, title: name, pageURL: URL(string: page))
        let episode = PodcastEpisode(
            showID: show.showID,
            showTitle: name,
            source: .lizhi,
            guid: "lizhi_voice_\(id)",
            title: name,
            audioURL: audioURL,
            pageURL: URL(string: page)
        )
        return PodcastFeed(show: show, episodes: [episode])
    }

    private static func ximalayaCover(_ object: [String: Any]) -> URL? {
        let raw = (object["cover_url_142"] as? String) ?? (object["cover_url"] as? String)
        guard var value = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else { return nil }
        if value.hasPrefix("//") { value = "https:" + value }
        if value.hasPrefix("http://") { value = "https://" + value.dropFirst(7) }
        return URL(string: value)
    }

    // MARK: - Helpers

    private static func appleItunesID(from showID: String) -> String? {
        let prefix = "apple-"
        guard showID.hasPrefix(prefix) else { return nil }
        let id = String(showID.dropFirst(prefix.count))
        return id.isEmpty ? nil : id
    }

    private static func hostTokens(for source: PodcastSource) -> [String] {
        switch source {
        case .ximalaya: return ["ximalaya.com", "xmly"]
        case .lizhi: return ["lizhi.fm", "lizhi"]
        case .lanting: return ["lrts.me", "lanting", "lazy"]
        case .apple: return []
        case .rss: return []
        }
    }

    private static func headers(for url: URL) -> [String: String] {
        let host = url.host?.lowercased() ?? ""
        if host.contains("ximalaya") || host.contains("xmcdn") {
            return ["User-Agent": HTTPClient.userAgent, "Referer": "https://www.ximalaya.com/"]
        }
        if host.contains("lizhi") {
            return ["User-Agent": HTTPClient.userAgent, "Referer": "https://www.lizhi.fm/"]
        }
        return ["User-Agent": HTTPClient.userAgent]
    }

    private static func formatName(ext: String) -> String {
        switch ext {
        case "m4a", "mp4": return "M4A"
        case "mp3": return "MP3"
        case "aac": return "AAC"
        case "flac": return "FLAC"
        case "ogg", "opus": return "OGG"
        case "m3u8": return "M3U8"
        default: return "M4A"
        }
    }

    private static func firstMatch(_ text: String, pattern: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              match.numberOfRanges > 1,
              let range = Range(match.range(at: 1), in: text) else { return nil }
        return String(text[range])
    }

    private static func label(_ value: Any?) -> String? {
        guard let object = value as? [String: Any],
              let text = object["label"] as? String else { return nil }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func int(_ value: Any?) -> Int? {
        if let number = value as? NSNumber { return number.intValue }
        if let text = value as? String { return Int(text) }
        return nil
    }

    private static func string(_ value: Any?) -> String? {
        if let number = value as? NSNumber { return number.stringValue }
        if let text = value as? String, !text.isEmpty { return text }
        return nil
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}

// MARK: - RSS parser

private final class PodcastRSSParser: NSObject, XMLParserDelegate {
    private struct Item {
        var title = ""
        var guid = ""
        var summary = ""
        var link = ""
        var pubDate = ""
        var duration = ""
        var author = ""
        var audioURL = ""
        var audioType = ""
        var audioLength: Int64?
        var cover = ""
    }

    private let feedURL: URL
    private var channelTitle = ""
    private var channelAuthor = ""
    private var channelSummary = ""
    private var channelLink = ""
    private var channelCover = ""
    private var currentItem: Item?
    private var items: [Item] = []
    private var buffer = ""
    private var inItem = false
    private var parseError: Error?

    init(feedURL: URL) {
        self.feedURL = feedURL
    }

    func parse(data: Data) throws -> PodcastFeed {
        let parser = XMLParser(data: data)
        parser.delegate = self
        parser.shouldProcessNamespaces = false
        guard parser.parse() else {
            throw parseError ?? parser.parserError ?? MusicError.parseFailed("RSS 解析失败")
        }
        let source = PodcastSource.detect(feedURL: feedURL)
        let showID = Self.showID(for: feedURL)
        let show = PodcastShow(
            showID: showID,
            source: source,
            title: channelTitle.nilIfEmpty ?? (feedURL.host ?? "播客"),
            author: channelAuthor,
            summary: Self.plainText(channelSummary),
            coverURL: Self.url(channelCover),
            feedURL: feedURL,
            pageURL: Self.url(channelLink),
            episodeCount: items.count
        )
        let episodes = items.compactMap { item -> PodcastEpisode? in
            guard let audioURL = Self.url(item.audioURL) else { return nil }
            let guid = item.guid.nilIfEmpty ?? item.audioURL
            return PodcastEpisode(
                showID: showID,
                showTitle: show.title,
                source: source,
                guid: guid,
                title: item.title.nilIfEmpty ?? "未命名单集",
                author: item.author.nilIfEmpty ?? show.author,
                summary: Self.plainText(item.summary),
                audioURL: audioURL,
                feedURL: feedURL,
                pageURL: Self.url(item.link),
                coverURL: Self.url(item.cover) ?? show.coverURL,
                durationSeconds: Self.duration(item.duration),
                publishedAt: Self.date(item.pubDate),
                fileSizeBytes: item.audioLength,
                isFree: true
            )
        }
        return PodcastFeed(show: show, episodes: Array(episodes.prefix(300)))
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
        let name = Self.local(elementName)
        buffer = ""
        if name == "item" {
            inItem = true
            currentItem = Item()
            return
        }
        if name == "enclosure" {
            let type = attributeDict["type"] ?? ""
            if type.isEmpty || type.contains("audio") || type.contains("mpeg") || type.contains("mp4") {
                if inItem {
                    currentItem?.audioURL = Self.decode(attributeDict["url"] ?? "")
                    currentItem?.audioType = type
                    currentItem?.audioLength = attributeDict["length"].flatMap(Int64.init)
                }
            }
        }
        if name == "image", let href = attributeDict["href"] {
            if inItem { currentItem?.cover = Self.decode(href) } else { channelCover = Self.decode(href) }
        }
        if name == "content", let url = attributeDict["url"] {
            let type = attributeDict["type"] ?? ""
            if inItem, type.isEmpty || type.contains("audio") || type.contains("mpeg") || type.contains("mp4") {
                if currentItem?.audioURL.isEmpty ?? true {
                    currentItem?.audioURL = Self.decode(url)
                    currentItem?.audioType = type
                }
            }
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        buffer += string
    }

    func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) {
        if let text = String(data: CDATABlock, encoding: .utf8) {
            buffer += text
        }
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        let name = Self.local(elementName)
        let text = buffer.trimmingCharacters(in: .whitespacesAndNewlines)
        if name == "item" {
            if let item = currentItem { items.append(item) }
            currentItem = nil
            inItem = false
            buffer = ""
            return
        }
        if inItem {
            switch name {
            case "title": if currentItem?.title.isEmpty ?? true { currentItem?.title = text }
            case "guid": currentItem?.guid = text
            case "description", "summary", "subtitle": if currentItem?.summary.isEmpty ?? true { currentItem?.summary = text }
            case "link": currentItem?.link = text
            case "pubDate", "published", "updated": if currentItem?.pubDate.isEmpty ?? true { currentItem?.pubDate = text }
            case "duration": currentItem?.duration = text
            case "author", "name": if currentItem?.author.isEmpty ?? true { currentItem?.author = text }
            case "url": if currentItem?.cover.isEmpty ?? true { currentItem?.cover = text }
            default: break
            }
        } else {
            switch name {
            case "title": if channelTitle.isEmpty { channelTitle = text }
            case "author": if channelAuthor.isEmpty { channelAuthor = text }
            case "description", "summary", "subtitle": if channelSummary.isEmpty { channelSummary = text }
            case "link": if channelLink.isEmpty { channelLink = text }
            case "url": if channelCover.isEmpty { channelCover = text }
            default: break
            }
        }
        buffer = ""
    }

    func parser(_ parser: XMLParser, parseErrorOccurred parseError: Error) {
        self.parseError = parseError
    }

    private static func local(_ name: String) -> String {
        name.split(separator: ":").last.map(String.init)?.lowercased() ?? name.lowercased()
    }

    private static func showID(for feedURL: URL) -> String {
        let digest = SHA256.hash(data: Data(feedURL.absoluteString.utf8))
        return "feed-" + digest.prefix(8).map { String(format: "%02x", $0) }.joined()
    }

    private static func decode(_ value: String) -> String {
        TextUtils.decodeHTMLEntities(value)
    }

    private static func url(_ value: String) -> URL? {
        let cleaned = decode(value).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return nil }
        return URL(string: cleaned)
    }

    private static func plainText(_ value: String) -> String {
        let decoded = TextUtils.decodeHTMLEntities(value)
        let stripped = decoded.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
        return stripped
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func duration(_ value: String) -> Int? {
        let text = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        if text.allSatisfy(\.isNumber), let seconds = Int(text) { return seconds }
        let parts = text.split(separator: ":").compactMap { Int($0) }
        if parts.count == 3 { return parts[0] * 3600 + parts[1] * 60 + parts[2] }
        if parts.count == 2 { return parts[0] * 60 + parts[1] }
        if parts.count == 1 { return parts[0] }
        return nil
    }

    private static func date(_ value: String) -> Date? {
        let text = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        for format in ["EEE, dd MMM yyyy HH:mm:ss zzz", "EEE, d MMM yyyy HH:mm:ss zzz", "yyyy-MM-dd'T'HH:mm:ssZ", "yyyy-MM-dd HH:mm:ss"] {
            formatter.dateFormat = format
            if let date = formatter.date(from: text) { return date }
        }
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime]
        return iso.date(from: text)
    }
}