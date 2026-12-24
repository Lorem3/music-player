import Foundation

public enum PodcastSource: String, CaseIterable, Identifiable, Codable, Sendable {
    case apple
    case ximalaya
    case lizhi
    case lanting
    case rss

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .apple: return "Apple Podcasts"
        case .ximalaya: return "喜马拉雅"
        case .lizhi: return "荔枝"
        case .lanting: return "懒人听书"
        case .rss: return "RSS 订阅"
        }
    }

    public var supportsSearch: Bool {
        switch self {
        case .apple, .ximalaya, .lizhi, .lanting: return true
        case .rss: return false
        }
    }

    public var searchHint: String {
        switch self {
        case .apple:
            return "Apple Podcasts 官方目录，支持搜索节目并订阅 RSS。"
        case .ximalaya:
            return "免登录使用 Apple 目录中的喜马拉雅 RSS；也可直接粘贴喜马拉雅专辑链接（自动转换为官方 RSS）。"
        case .lizhi:
            return "荔枝搜索接口需要登录，当前仅展示目录中的公开 RSS；可点击「订阅链接」粘贴单集链接。"
        case .lanting:
            return "懒人听书搜索接口需要登录，当前仅展示目录中的公开 RSS；可点击「订阅链接」粘贴单集链接。"
        case .rss:
            return "粘贴任意播客 RSS 地址，或 Apple Podcasts、喜马拉雅专辑链接。"
        }
    }

    public static func detect(feedURL: URL) -> PodcastSource {
        let host = feedURL.host?.lowercased() ?? ""
        if host.contains("ximalaya") || host.contains("xmcdn") { return .ximalaya }
        if host.contains("lizhi") { return .lizhi }
        if host.contains("lrts") || host.contains("lanting") || host.contains("lazy") { return .lanting }
        return .rss
    }
}

public struct PodcastShow: Identifiable, Hashable, Codable, Sendable {
    public var showID: String
    public var source: PodcastSource
    public var title: String
    public var author: String
    public var summary: String
    public var coverURL: URL?
    public var feedURL: URL?
    public var pageURL: URL?
    public var episodeCount: Int?
    public var updatedAt: Date?
    public var addedAt: Date?

    public var id: String { "\(source.rawValue)|\(showID)" }

    public init(
        showID: String,
        source: PodcastSource,
        title: String,
        author: String = "",
        summary: String = "",
        coverURL: URL? = nil,
        feedURL: URL? = nil,
        pageURL: URL? = nil,
        episodeCount: Int? = nil,
        updatedAt: Date? = nil,
        addedAt: Date? = nil
    ) {
        self.showID = showID
        self.source = source
        self.title = title
        self.author = author
        self.summary = summary
        self.coverURL = coverURL
        self.feedURL = feedURL
        self.pageURL = pageURL
        self.episodeCount = episodeCount
        self.updatedAt = updatedAt
        self.addedAt = addedAt
    }
}

public struct PodcastEpisode: Identifiable, Hashable, Codable, Sendable {
    public var showID: String
    public var showTitle: String
    public var source: PodcastSource
    public var guid: String
    public var title: String
    public var author: String
    public var summary: String
    public var audioURL: URL?
    public var feedURL: URL?
    public var pageURL: URL?
    public var coverURL: URL?
    public var durationSeconds: Int?
    public var publishedAt: Date?
    public var fileSizeBytes: Int64?
    public var isFree: Bool

    public var id: String { "\(source.rawValue)|\(guid)" }

    public var displayDuration: String {
        guard let durationSeconds, durationSeconds > 0 else { return "--:--" }
        let hours = durationSeconds / 3600
        let minutes = (durationSeconds % 3600) / 60
        let seconds = durationSeconds % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, seconds)
        }
        return String(format: "%d:%02d", minutes, seconds)
    }

    public var publishedText: String {
        guard let publishedAt else { return "" }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: publishedAt)
    }

    public init(
        showID: String,
        showTitle: String,
        source: PodcastSource,
        guid: String,
        title: String,
        author: String = "",
        summary: String = "",
        audioURL: URL? = nil,
        feedURL: URL? = nil,
        pageURL: URL? = nil,
        coverURL: URL? = nil,
        durationSeconds: Int? = nil,
        publishedAt: Date? = nil,
        fileSizeBytes: Int64? = nil,
        isFree: Bool = true
    ) {
        self.showID = showID
        self.showTitle = showTitle
        self.source = source
        self.guid = guid
        self.title = title
        self.author = author
        self.summary = summary
        self.audioURL = audioURL
        self.feedURL = feedURL
        self.pageURL = pageURL
        self.coverURL = coverURL
        self.durationSeconds = durationSeconds
        self.publishedAt = publishedAt
        self.fileSizeBytes = fileSizeBytes
        self.isFree = isFree
    }
}

public struct PodcastProgress: Codable, Sendable {
    public var episodeID: String
    public var position: Double
    public var duration: Double
    public var updatedAt: Date
    public var finished: Bool

    public init(episodeID: String, position: Double, duration: Double, updatedAt: Date = Date(), finished: Bool = false) {
        self.episodeID = episodeID
        self.position = position
        self.duration = duration
        self.updatedAt = updatedAt
        self.finished = finished
    }

    public var fraction: Double {
        guard duration > 0 else { return 0 }
        return min(1, max(0, position / duration))
    }
}

public struct PodcastFeed: Sendable {
    public let show: PodcastShow
    public let episodes: [PodcastEpisode]

    public init(show: PodcastShow, episodes: [PodcastEpisode]) {
        self.show = show
        self.episodes = episodes
    }
}

public enum PodcastFileNaming {
    private static let illegal = CharacterSet(charactersIn: "/\\:?%*|\"<>")

    public static func safeSegment(_ text: String, limit: Int = 80) -> String {
        let cleaned = text
            .components(separatedBy: illegal)
            .joined(separator: " ")
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\r", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let collapsed = cleaned.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        if collapsed.isEmpty { return "未命名" }
        return String(collapsed.prefix(limit)).trimmingCharacters(in: .whitespaces)
    }

    public static func fileName(show: String, episode: String, date: Date?, ext: String) -> String {
        var parts = [safeSegment(show, limit: 60), safeSegment(episode, limit: 80)]
        if let date {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.dateFormat = "yyyyMMdd"
            parts.append(formatter.string(from: date))
        }
        let suffix = ext.isEmpty ? "m4a" : ext.lowercased()
        return parts.joined(separator: " - ") + "." + suffix
    }

    public static func uniqueURL(in directory: URL, name: String) -> URL {
        let fm = FileManager.default
        let base = (name as NSString).deletingPathExtension
        let ext = (name as NSString).pathExtension
        var candidate = directory.appendingPathComponent(name)
        var index = 2
        while fm.fileExists(atPath: candidate.path) {
            candidate = directory.appendingPathComponent("\(base) (\(index)).\(ext)")
            index += 1
        }
        return candidate
    }
}