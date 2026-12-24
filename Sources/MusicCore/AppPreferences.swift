import Foundation

public enum AppPreferences {
    private enum Key {
        static let enabledSources = "mdl.enabledSources"
        static let perSourceLimit = "mdl.perSourceLimit"
        static let saveDirectory = "mdl.saveDirectory"
        static let autoEmbedTags = "mdl.autoEmbedTags"
        static let embedLyrics = "mdl.embedLyrics"
        static let crossSourceFallback = "mdl.crossSourceFallback"
        static let preferLossless = "mdl.preferLossless"
        static let ffmpegHintShown = "mdl.ffmpegHintShown"
        static let podcastDirectory = "mdl.podcastDirectory"
        static let podcastAutoRefresh = "mdl.podcastAutoRefresh"
        static let searchSource = "mdl.searchSource"
    }

    private static let defaults = UserDefaults.standard

    public static var defaultSaveDirectory: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Music", isDirectory: true)
            .appendingPathComponent("已下载音乐", isDirectory: true)
    }

    public static var defaultPodcastDirectory: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Music", isDirectory: true)
            .appendingPathComponent("已下载播客", isDirectory: true)
    }

    public static var podcastDirectory: URL {
        get {
            guard let path = defaults.string(forKey: Key.podcastDirectory), !path.isEmpty else {
                return defaultPodcastDirectory
            }
            return URL(fileURLWithPath: path, isDirectory: true)
        }
        set {
            defaults.set(newValue.path, forKey: Key.podcastDirectory)
        }
    }

    public static var podcastAutoRefresh: Bool {
        get { boolValue(forKey: Key.podcastAutoRefresh, default: true) }
        set { defaults.set(newValue, forKey: Key.podcastAutoRefresh) }
    }

    public static var enabledSources: Set<MusicSource> {
        get {
            guard let raw = defaults.array(forKey: Key.enabledSources) as? [String] else {
                return SourceCatalog.defaultEnabledSources
            }
            let sources = Set(raw.compactMap(MusicSource.init(rawValue:)))
            return sources.isEmpty ? SourceCatalog.defaultEnabledSources : sources
        }
        set {
            defaults.set(newValue.map(\.rawValue).sorted(), forKey: Key.enabledSources)
        }
    }

    /// 搜索结果页选中的音源；nil 表示「全部已启用音源」。
    public static var searchSource: MusicSource? {
        get {
            guard let raw = defaults.string(forKey: Key.searchSource) else { return .kugou }
            if raw == allSourcesToken { return nil }
            return MusicSource(rawValue: raw)
        }
        set { defaults.set(newValue?.rawValue ?? allSourcesToken, forKey: Key.searchSource) }
    }

    private static let allSourcesToken = "all"

    public static var perSourceLimit: Int {
        get {
            guard defaults.object(forKey: Key.perSourceLimit) != nil else { return 10 }
            return min(100, max(1, defaults.integer(forKey: Key.perSourceLimit)))
        }
        set {
            defaults.set(min(100, max(1, newValue)), forKey: Key.perSourceLimit)
        }
    }

    public static var saveDirectory: URL {
        get {
            guard let path = defaults.string(forKey: Key.saveDirectory), !path.isEmpty else {
                return defaultSaveDirectory
            }
            return URL(fileURLWithPath: path, isDirectory: true)
        }
        set {
            defaults.set(newValue.path, forKey: Key.saveDirectory)
        }
    }

    public static var autoEmbedTags: Bool {
        get { boolValue(forKey: Key.autoEmbedTags, default: true) }
        set { defaults.set(newValue, forKey: Key.autoEmbedTags) }
    }

    public static var embedLyrics: Bool {
        get { boolValue(forKey: Key.embedLyrics, default: true) }
        set { defaults.set(newValue, forKey: Key.embedLyrics) }
    }

    public static var crossSourceFallback: Bool {
        get { boolValue(forKey: Key.crossSourceFallback, default: true) }
        set { defaults.set(newValue, forKey: Key.crossSourceFallback) }
    }

    public static var preferLossless: Bool {
        get { boolValue(forKey: Key.preferLossless, default: true) }
        set { defaults.set(newValue, forKey: Key.preferLossless) }
    }

    public static var hasShownFFmpegHint: Bool {
        get { boolValue(forKey: Key.ffmpegHintShown, default: false) }
        set { defaults.set(newValue, forKey: Key.ffmpegHintShown) }
    }

    private static func boolValue(forKey key: String, default defaultValue: Bool) -> Bool {
        guard defaults.object(forKey: key) != nil else { return defaultValue }
        return defaults.bool(forKey: key)
    }
}