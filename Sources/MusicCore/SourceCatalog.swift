import Foundation

public enum SourceGroup: String, CaseIterable, Identifiable, Sendable {
    case domestic
    case domesticSupplement
    case freeLicense
    case aggregator
    case overseas

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .domestic: return "常用"
        case .domesticSupplement: return "国内补充"
        case .freeLicense: return "自由音乐"
        case .overseas: return "海外"
        case .aggregator: return "聚合与视频"
        }
    }

    public var subtitle: String {
        switch self {
        case .domestic: return "日常搜索与下载的主力音源"
        case .domesticSupplement: return "视频、原创与独立音乐"
        case .freeLicense: return "可直接下载的授权音乐"
        case .overseas: return "可能需要系统代理"
        case .aggregator: return "第三方聚合站与 Apple / Spotify / YouTube"
        }
    }

    public var icon: String {
        switch self {
        case .domestic: return "music.note.house"
        case .domesticSupplement: return "video"
        case .freeLicense: return "leaf"
        case .overseas: return "globe"
        case .aggregator: return "square.stack.3d.up"
        }
    }
}

public struct SourceCapabilities: OptionSet, Sendable {
    public let rawValue: Int

    public init(rawValue: Int) {
        self.rawValue = rawValue
    }

    public static let search = SourceCapabilities(rawValue: 1 << 0)
    public static let nativeLyrics = SourceCapabilities(rawValue: 1 << 1)
    public static let playlistURL = SourceCapabilities(rawValue: 1 << 2)
    public static let chart = SourceCapabilities(rawValue: 1 << 3)
    public static let lossless = SourceCapabilities(rawValue: 1 << 4)
    public static let requiresAuth = SourceCapabilities(rawValue: 1 << 5)
    public static let requiresReferer = SourceCapabilities(rawValue: 1 << 6)
    public static let expiringURL = SourceCapabilities(rawValue: 1 << 7)
    public static let hlsOnly = SourceCapabilities(rawValue: 1 << 8)
    public static let directFile = SourceCapabilities(rawValue: 1 << 9)
    public static let fragile = SourceCapabilities(rawValue: 1 << 10)
    public static let licensed = SourceCapabilities(rawValue: 1 << 11)
    public static let mayNeedProxy = SourceCapabilities(rawValue: 1 << 12)
    public static let previewOnly = SourceCapabilities(rawValue: 1 << 13)
}

public struct SourceDescriptor: Sendable {
    public let source: MusicSource
    public let displayName: String
    public let shortName: String
    public let group: SourceGroup
    public let sortIndex: Int
    public let referer: String?
    public let accentHex: UInt32
    public let capabilities: SourceCapabilities
    public let defaultEnabled: Bool

    public init(
        source: MusicSource,
        displayName: String,
        shortName: String,
        group: SourceGroup,
        sortIndex: Int,
        referer: String?,
        accentHex: UInt32,
        capabilities: SourceCapabilities,
        defaultEnabled: Bool
    ) {
        self.source = source
        self.displayName = displayName
        self.shortName = shortName
        self.group = group
        self.sortIndex = sortIndex
        self.referer = referer
        self.accentHex = accentHex
        self.capabilities = capabilities
        self.defaultEnabled = defaultEnabled
    }
}

public enum SourceCatalog {
    public static let all: [SourceDescriptor] = [
        SourceDescriptor(
            source: .kuwo,
            displayName: "酷我音乐",
            shortName: "酷我",
            group: .domestic,
            sortIndex: 0,
            referer: "https://www.kuwo.cn/",
            accentHex: 0xF5A623,
            capabilities: [.search, .nativeLyrics, .playlistURL, .chart, .lossless],
            defaultEnabled: true
        ),
        SourceDescriptor(
            source: .kugou,
            displayName: "酷狗音乐",
            shortName: "酷狗",
            group: .domestic,
            sortIndex: 1,
            referer: "https://www.kugou.com/",
            accentHex: 0x4A90E2,
            capabilities: [.search, .nativeLyrics, .playlistURL, .chart, .lossless],
            defaultEnabled: true
        ),
        SourceDescriptor(
            source: .netease,
            displayName: "网易云音乐",
            shortName: "网易云",
            group: .domestic,
            sortIndex: 2,
            referer: "https://music.163.com/",
            accentHex: 0xE05252,
            capabilities: [.search, .nativeLyrics, .playlistURL, .chart, .lossless],
            defaultEnabled: false
        ),
        SourceDescriptor(
            source: .qishui,
            displayName: "汽水音乐",
            shortName: "汽水",
            group: .domestic,
            sortIndex: 3,
            referer: "https://music.douyin.com/",
            accentHex: 0x5AD7C7,
            capabilities: [.search, .nativeLyrics, .playlistURL, .chart],
            defaultEnabled: false
        ),
        SourceDescriptor(
            source: .migu,
            displayName: "咪咕音乐",
            shortName: "咪咕",
            group: .domestic,
            sortIndex: 4,
            referer: "https://music.migu.cn/",
            accentHex: 0xE86A5A,
            capabilities: [.search, .nativeLyrics, .lossless],
            defaultEnabled: false
        ),
        SourceDescriptor(
            source: .bilibili,
            displayName: "哔哩哔哩",
            shortName: "B站",
            group: .domesticSupplement,
            sortIndex: 5,
            referer: "https://www.bilibili.com/",
            accentHex: 0xFB7299,
            capabilities: [.search, .requiresReferer, .expiringURL],
            defaultEnabled: false
        ),
        SourceDescriptor(
            source: .fiveSing,
            displayName: "5sing",
            shortName: "5sing",
            group: .domesticSupplement,
            sortIndex: 6,
            referer: "http://5sing.kugou.com/",
            accentHex: 0x78C46A,
            capabilities: [.search, .lossless, .fragile],
            defaultEnabled: false
        ),
        SourceDescriptor(
            source: .streetVoice,
            displayName: "街声",
            shortName: "街声",
            group: .domesticSupplement,
            sortIndex: 7,
            referer: "https://streetvoice.com/",
            accentHex: 0xA88BFA,
            capabilities: [.search, .requiresReferer, .expiringURL, .hlsOnly],
            defaultEnabled: false
        ),
        SourceDescriptor(
            source: .audius,
            displayName: "Audius",
            shortName: "Audius",
            group: .overseas,
            sortIndex: 8,
            referer: "https://audius.co/",
            accentHex: 0xCC4FFF,
            capabilities: [.search, .chart, .directFile, .mayNeedProxy],
            defaultEnabled: true
        ),
        SourceDescriptor(
            source: .jamendo,
            displayName: "Jamendo",
            shortName: "Jamendo",
            group: .freeLicense,
            sortIndex: 9,
            referer: "https://www.jamendo.com/",
            accentHex: 0x3ECF8E,
            capabilities: [.search, .lossless, .directFile, .licensed, .mayNeedProxy],
            defaultEnabled: false
        ),
        SourceDescriptor(
            source: .fma,
            displayName: "Free Music Archive",
            shortName: "FMA",
            group: .freeLicense,
            sortIndex: 10,
            referer: "https://freemusicarchive.org/",
            accentHex: 0xE0A44C,
            capabilities: [.search, .directFile, .licensed, .fragile, .mayNeedProxy],
            defaultEnabled: false
        ),
        SourceDescriptor(
            source: .ccmixter,
            displayName: "ccMixter",
            shortName: "ccMixter",
            group: .freeLicense,
            sortIndex: 11,
            referer: "https://ccmixter.org/",
            accentHex: 0x55B8E8,
            capabilities: [.search, .directFile, .licensed, .mayNeedProxy],
            defaultEnabled: false
        ),
        SourceDescriptor(
            source: .wikimedia,
            displayName: "Wikimedia Commons",
            shortName: "Wikimedia",
            group: .freeLicense,
            sortIndex: 12,
            referer: "https://commons.wikimedia.org/",
            accentHex: 0x9AA0A6,
            capabilities: [.search, .directFile, .licensed, .mayNeedProxy],
            defaultEnabled: false
        ),
        SourceDescriptor(
            source: .openGameArt,
            displayName: "OpenGameArt",
            shortName: "OGA",
            group: .freeLicense,
            sortIndex: 13,
            referer: "https://opengameart.org/",
            accentHex: 0xB3D34A,
            capabilities: [.search, .directFile, .licensed, .fragile, .mayNeedProxy],
            defaultEnabled: false
        ),
        SourceDescriptor(
            source: .soundcloud,
            displayName: "SoundCloud",
            shortName: "SoundCloud",
            group: .overseas,
            sortIndex: 14,
            referer: "https://soundcloud.com/",
            accentHex: 0xFF7700,
            capabilities: [.search, .directFile, .fragile, .mayNeedProxy],
            defaultEnabled: false
        ),
        SourceDescriptor(
            source: .youtube,
            displayName: "YouTube",
            shortName: "YouTube",
            group: .aggregator,
            sortIndex: 15,
            referer: "https://www.youtube.com/",
            accentHex: 0xFF0033,
            capabilities: [.search, .requiresReferer, .expiringURL, .mayNeedProxy],
            defaultEnabled: false
        ),
        SourceDescriptor(
            source: .apple,
            displayName: "Apple Music",
            shortName: "Apple",
            group: .aggregator,
            sortIndex: 16,
            referer: "https://music.apple.com/",
            accentHex: 0xFA2D48,
            capabilities: [.search, .previewOnly, .mayNeedProxy],
            defaultEnabled: false
        ),
        SourceDescriptor(
            source: .spotify,
            displayName: "Spotify",
            shortName: "Spotify",
            group: .aggregator,
            sortIndex: 17,
            referer: "https://open.spotify.com/",
            accentHex: 0x1ED760,
            capabilities: [.search, .fragile, .mayNeedProxy],
            defaultEnabled: false
        ),
        SourceDescriptor(
            source: .gdstudio,
            displayName: "GD 音乐台",
            shortName: "GD 音乐台",
            group: .aggregator,
            sortIndex: 18,
            referer: "https://music.gdstudio.xyz/",
            accentHex: 0x6C8CFF,
            capabilities: [.search, .nativeLyrics, .fragile],
            defaultEnabled: false
        ),
        SourceDescriptor(
            source: .jbsou,
            displayName: "JBSou",
            shortName: "JBSou",
            group: .aggregator,
            sortIndex: 19,
            referer: "https://www.jbsou.cn/",
            accentHex: 0x2FA6FF,
            capabilities: [.search, .nativeLyrics, .fragile],
            defaultEnabled: false
        ),
        SourceDescriptor(
            source: .xiaobai,
            displayName: "小白音乐",
            shortName: "小白",
            group: .aggregator,
            sortIndex: 20,
            referer: "https://music.90svip.cn/",
            accentHex: 0x7BC86C,
            capabilities: [.search, .nativeLyrics, .fragile],
            defaultEnabled: false
        ),
        SourceDescriptor(
            source: .mp3juice,
            displayName: "MP3Juice",
            shortName: "MP3Juice",
            group: .aggregator,
            sortIndex: 21,
            referer: "https://www.mp3juice.blog/",
            accentHex: 0xE2574C,
            capabilities: [.search, .fragile, .mayNeedProxy],
            defaultEnabled: false
        ),
        SourceDescriptor(
            source: .qqmp3,
            displayName: "qqmp3",
            shortName: "qqmp3",
            group: .aggregator,
            sortIndex: 22,
            referer: "https://www.qqmp3.vip/",
            accentHex: 0x37C2A2,
            capabilities: [.search, .nativeLyrics, .fragile],
            defaultEnabled: false
        ),
        SourceDescriptor(
            source: .yinyueku,
            displayName: "音乐库",
            shortName: "音乐库",
            group: .aggregator,
            sortIndex: 23,
            referer: "http://yinyueku.cn/",
            accentHex: 0xF2B544,
            capabilities: [.search, .nativeLyrics, .fragile],
            defaultEnabled: false
        ),
        SourceDescriptor(
            source: .sgogo,
            displayName: "sgogo",
            shortName: "sgogo",
            group: .aggregator,
            sortIndex: 24,
            referer: "https://www.sgogo.com/",
            accentHex: 0xA07CFF,
            capabilities: [.search, .nativeLyrics, .fragile],
            defaultEnabled: false
        ),
        SourceDescriptor(
            source: .htqyy,
            displayName: "好听轻音乐",
            shortName: "轻音乐",
            group: .aggregator,
            sortIndex: 26,
            referer: "http://www.htqyy.com/",
            accentHex: 0x62B2A8,
            capabilities: [.search, .requiresReferer, .directFile, .fragile],
            defaultEnabled: false
        ),
    ]

    public static let defaultEnabledSources: Set<MusicSource> = Set(
        all.filter(\.defaultEnabled).map(\.source)
    )

    private static let bySource: [MusicSource: SourceDescriptor] = Dictionary(
        uniqueKeysWithValues: all.map { ($0.source, $0) }
    )

    public static func descriptor(for source: MusicSource) -> SourceDescriptor {
        guard let descriptor = bySource[source] else {
            return SourceDescriptor(
                source: source,
                displayName: source.rawValue,
                shortName: source.rawValue,
                group: .domestic,
                sortIndex: 999,
                referer: nil,
                accentHex: 0x888888,
                capabilities: [],
                defaultEnabled: false
            )
        }
        return descriptor
    }

    public static func sources(in group: SourceGroup) -> [MusicSource] {
        all.filter { $0.group == group }.map(\.source)
    }

    public static func supports(_ capability: SourceCapabilities, source: MusicSource) -> Bool {
        descriptor(for: source).capabilities.contains(capability)
    }

    /// 匹配整曲时排除只提供试听的源；全部被排除时保留原集合。
    public static func fullAudioSources(_ sources: [MusicSource]) -> [MusicSource] {
        let filtered = sources.filter { !descriptor(for: $0).capabilities.contains(.previewOnly) }
        return filtered.isEmpty ? sources : filtered
    }
}