import Foundation

public enum MusicSource: String, CaseIterable, Identifiable, Codable, Sendable {
    case kuwo
    case kugou
    case netease
    case qishui
    case audius
    case migu
    case bilibili
    case fiveSing = "fivesing"
    case streetVoice = "streetvoice"
    case jamendo
    case fma
    case ccmixter
    case wikimedia
    case openGameArt = "opengameart"
    case soundcloud
    case youtube
    case apple
    case spotify
    case gdstudio
    case jbsou
    case xiaobai
    case mp3juice
    case qqmp3
    case yinyueku
    case sgogo
    case htqyy

    public var id: String { rawValue }

    public var descriptor: SourceDescriptor {
        SourceCatalog.descriptor(for: self)
    }

    public var displayName: String { descriptor.displayName }

    public var shortName: String { descriptor.shortName }

    public var sortIndex: Int { descriptor.sortIndex }

    public var referer: String? { descriptor.referer }

    public var group: SourceGroup { descriptor.group }
}

public struct SongPayload: Hashable, Codable, Sendable {
    public var kuwoID: String?
    public var kugouHash: String?
    public var kugouSQHash: String?
    public var kugouHQHash: String?
    public var kugouAlbumID: String?
    public var neteaseID: String?
    public var qishuiID: String?
    public var audiusID: String?
    public var extra: [String: String]?

    public init(
        kuwoID: String? = nil,
        kugouHash: String? = nil,
        kugouSQHash: String? = nil,
        kugouHQHash: String? = nil,
        kugouAlbumID: String? = nil,
        neteaseID: String? = nil,
        qishuiID: String? = nil,
        audiusID: String? = nil,
        extra: [String: String]? = nil
    ) {
        self.kuwoID = kuwoID
        self.kugouHash = kugouHash
        self.kugouSQHash = kugouSQHash
        self.kugouHQHash = kugouHQHash
        self.kugouAlbumID = kugouAlbumID
        self.neteaseID = neteaseID
        self.qishuiID = qishuiID
        self.audiusID = audiusID
        self.extra = extra
    }
}

public struct Song: Identifiable, Hashable, Codable, Sendable {
    public let id: String
    public var source: MusicSource
    public var songName: String
    public var singers: String
    public var album: String
    public var identifier: String
    public var format: String
    public var fileSizeBytes: Int64?
    public var durationSeconds: Int?
    public var coverURL: URL?
    public var vipOnly: Bool?
    public var payload: SongPayload
    public var quality: AudioQuality?
    public var bitrateKbps: Int?
    public var sampleRateHz: Int?
    public var license: String?
    public var attribution: String?

    public init(
        id: String = UUID().uuidString,
        source: MusicSource,
        songName: String,
        singers: String,
        album: String = "",
        identifier: String = "",
        format: String = "未知",
        fileSizeBytes: Int64? = nil,
        durationSeconds: Int? = nil,
        coverURL: URL? = nil,
        vipOnly: Bool? = nil,
        payload: SongPayload = SongPayload(),
        quality: AudioQuality? = nil,
        bitrateKbps: Int? = nil,
        sampleRateHz: Int? = nil,
        license: String? = nil,
        attribution: String? = nil
    ) {
        self.id = id
        self.source = source
        self.songName = songName
        self.singers = singers
        self.album = album
        self.identifier = identifier
        self.format = format
        self.fileSizeBytes = fileSizeBytes
        self.durationSeconds = durationSeconds
        self.coverURL = coverURL
        self.vipOnly = vipOnly
        self.payload = payload
        self.quality = quality
        self.bitrateKbps = bitrateKbps
        self.sampleRateHz = sampleRateHz
        self.license = license
        self.attribution = attribution
    }

    public var displaySize: String {
        guard let bytes = fileSizeBytes, bytes > 0 else { return "未知" }
        return ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }

    public var displayDuration: String {
        guard let seconds = durationSeconds, seconds > 0 else { return "未知" }
        return String(format: "%d:%02d", seconds / 60, seconds % 60)
    }

    public var sizeSortKey: Double { Double(fileSizeBytes ?? 0) }
    public var durationSortKey: Double { Double(durationSeconds ?? 0) }
    public var sourceSortKey: Int { source.sortIndex }
    public var qualitySortKey: Int { quality?.sortIndex ?? inferredQuality.sortIndex }

    public var inferredQuality: AudioQuality {
        if let quality { return quality }
        let upper = format.uppercased()
        if upper.contains("FLAC") || upper.contains("SQ") || upper.contains("LOSSLESS") || upper.contains("WAV") {
            return .lossless
        }
        if let bitrateKbps, bitrateKbps > 0 {
            if bitrateKbps >= 256 { return .high }
            if bitrateKbps >= 160 { return .standard }
            return .low
        }
        if upper.contains("320") { return .high }
        if upper.contains("128") { return .standard }
        return .unknown
    }

    public var displayQuality: String {
        if let bitrateKbps, bitrateKbps > 0 { return "\(bitrateKbps)k" }
        let quality = inferredQuality
        return quality == .unknown ? "—" : quality.displayName
    }

    public var requiresVIP: Bool {
        if vipOnly == true { return true }
        return format.uppercased().contains("VIP")
    }
}

public enum AudioQuality: String, Codable, CaseIterable, Sendable, Comparable {
    case unknown
    case low
    case standard
    case high
    case lossless
    case hiRes

    public var displayName: String {
        switch self {
        case .unknown: return "—"
        case .low: return "低码率"
        case .standard: return "标准"
        case .high: return "高品"
        case .lossless: return "无损"
        case .hiRes: return "Hi-Res"
        }
    }

    public var sortIndex: Int {
        switch self {
        case .unknown: return 0
        case .low: return 1
        case .standard: return 2
        case .high: return 3
        case .lossless: return 4
        case .hiRes: return 5
        }
    }

    public static func < (lhs: AudioQuality, rhs: AudioQuality) -> Bool {
        lhs.sortIndex < rhs.sortIndex
    }
}

public struct ResolvedAudio: Sendable {
    public let url: URL
    public let format: String
    public let fileSizeBytes: Int64?
    public let isPreview: Bool
    public var headers: [String: String]
    public let isHLS: Bool
    public let expiresAt: Date?
    public let quality: AudioQuality?
    public internal(set) var alternateSource: MusicSource?
    var expectedDurationSeconds: Int?

    public init(
        url: URL,
        format: String,
        fileSizeBytes: Int64? = nil,
        isPreview: Bool = false,
        headers: [String: String] = [:],
        isHLS: Bool = false,
        expiresAt: Date? = nil,
        quality: AudioQuality? = nil
    ) {
        self.url = url
        self.format = format
        self.fileSizeBytes = fileSizeBytes
        self.isPreview = isPreview
        self.headers = headers
        self.isHLS = isHLS
        self.expiresAt = expiresAt
        self.quality = quality
    }
}

public struct SourceFailure: Sendable {    public let source: MusicSource
    public let message: String

    public init(source: MusicSource, message: String) {
        self.source = source
        self.message = message
    }
}

public struct SearchOutcome: Sendable {
    public let songs: [Song]
    public let failures: [SourceFailure]

    public init(songs: [Song], failures: [SourceFailure]) {
        self.songs = songs
        self.failures = failures
    }
}

public enum MusicError: LocalizedError {
    case badURL(String)
    case invalidResponse(String)
    case httpStatus(Int, String)
    case noDownloadURL(String)
    case parseFailed(String)
    case authFailed(String)
    case fileWriteFailed(String)

    public var errorDescription: String? {
        switch self {
        case .badURL(let value): return "无效的地址：\(value)"
        case .invalidResponse(let value): return "响应格式异常：\(value)"
        case .httpStatus(let code, let url): return "请求失败（HTTP \(code)）：\(url)"
        case .noDownloadURL(let reason): return "未获取到可用的下载地址：\(reason)"
        case .parseFailed(let reason): return "解析失败：\(reason)"
        case .authFailed(let reason): return "账号校验失败：\(reason)"
        case .fileWriteFailed(let reason): return "文件写入失败：\(reason)"
        }
    }
}
