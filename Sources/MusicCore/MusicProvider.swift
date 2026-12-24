import Foundation

public protocol MusicProvider: Sendable {
    var source: MusicSource { get }
    func search(keyword: String, limit: Int) async throws -> [Song]
    func resolveAudio(for song: Song) async throws -> ResolvedAudio
    func lyric(for song: Song) async throws -> String?
}

public extension MusicProvider {
    var capabilities: SourceCapabilities {
        SourceCatalog.descriptor(for: source).capabilities
    }

    func prepared(_ audio: ResolvedAudio) -> ResolvedAudio {
        var audio = audio
        if audio.headers["Referer"] == nil, let referer = source.referer {
            audio.headers["Referer"] = referer
        }
        if audio.headers["User-Agent"] == nil {
            audio.headers["User-Agent"] = HTTPClient.userAgent
        }
        return audio
    }
}

public struct MiguProvider: MusicProvider {
    public let source: MusicSource = .migu

    public init() {}

    public func search(keyword: String, limit: Int) async throws -> [Song] {
        try await MiguClient().search(keyword: keyword, limit: limit)
    }

    public func resolveAudio(for song: Song) async throws -> ResolvedAudio {
        let extra = song.payload.extra ?? [:]
        guard let copyrightID = extra["copyrightId"], !copyrightID.isEmpty else {
            throw MusicError.noDownloadURL("咪咕歌曲缺少版权 ID")
        }
        return prepared(try await MiguClient().resolveDownload(
            contentID: song.identifier,
            copyrightID: copyrightID,
            formats: extra["formats"],
            fallbackFormat: extra["toneFlag"]
        ))
    }

    public func lyric(for song: Song) async throws -> String? {
        let extra = song.payload.extra ?? [:]
        guard let copyrightID = extra["copyrightId"], !copyrightID.isEmpty else { return nil }
        return try await MiguClient().lyric(contentID: song.identifier, copyrightID: copyrightID)
    }
}

public struct FiveSingProvider: MusicProvider {
    public let source: MusicSource = .fiveSing

    public init() {}

    public func search(keyword: String, limit: Int) async throws -> [Song] {
        try await FiveSingClient().search(keyword: keyword, limit: limit)
    }

    public func resolveAudio(for song: Song) async throws -> ResolvedAudio {
        let songType = song.payload.extra?["songType"] ?? "yc"
        return prepared(try await FiveSingClient().resolveDownload(songID: song.identifier, songType: songType))
    }

    public func lyric(for song: Song) async throws -> String? {
        nil
    }
}

public struct BilibiliProvider: MusicProvider {
    public let source: MusicSource = .bilibili

    public init() {}

    public func search(keyword: String, limit: Int) async throws -> [Song] {
        try await BilibiliClient().search(keyword: keyword, limit: limit)
    }

    public func resolveAudio(for song: Song) async throws -> ResolvedAudio {
        prepared(try await BilibiliClient().resolveDownload(bvid: song.identifier))
    }

    public func lyric(for song: Song) async throws -> String? {
        nil
    }
}

public struct StreetVoiceProvider: MusicProvider {
    public let source: MusicSource = .streetVoice

    public init() {}

    public func search(keyword: String, limit: Int) async throws -> [Song] {
        try await StreetVoiceClient().search(keyword: keyword, limit: limit)
    }

    public func resolveAudio(for song: Song) async throws -> ResolvedAudio {
        prepared(try await StreetVoiceClient().resolveStream(songID: song.identifier))
    }

    public func lyric(for song: Song) async throws -> String? {
        try await StreetVoiceClient().lyric(songID: song.identifier)
    }
}

public struct WikimediaProvider: MusicProvider {
    public let source: MusicSource = .wikimedia

    public init() {}

    public func search(keyword: String, limit: Int) async throws -> [Song] {
        try await WikimediaClient().search(keyword: keyword, limit: limit)
    }

    public func resolveAudio(for song: Song) async throws -> ResolvedAudio {
        prepared(try await WikimediaClient().resolveDownload(
            title: song.payload.extra?["pageTitle"] ?? song.identifier
        ))
    }

    public func lyric(for song: Song) async throws -> String? {
        nil
    }
}

public struct CcMixterProvider: MusicProvider {
    public let source: MusicSource = .ccmixter

    public init() {}

    public func search(keyword: String, limit: Int) async throws -> [Song] {
        try await CcMixterClient().search(keyword: keyword, limit: limit)
    }

    public func resolveAudio(for song: Song) async throws -> ResolvedAudio {
        guard let location = song.payload.extra?["location"], !location.isEmpty else {
            throw MusicError.noDownloadURL("ccMixter 歌曲缺少下载地址")
        }
        return prepared(try await CcMixterClient().resolveDownload(location: location))
    }

    public func lyric(for song: Song) async throws -> String? {
        nil
    }
}

public struct JamendoProvider: MusicProvider {
    public let source: MusicSource = .jamendo

    public init() {}

    public func search(keyword: String, limit: Int) async throws -> [Song] {
        try await JamendoClient().search(keyword: keyword, limit: limit)
    }

    public func resolveAudio(for song: Song) async throws -> ResolvedAudio {
        prepared(try await JamendoClient().resolveDownload(trackID: song.identifier))
    }

    public func lyric(for song: Song) async throws -> String? {
        nil
    }
}

public struct FmaProvider: MusicProvider {
    public let source: MusicSource = .fma

    public init() {}

    public func search(keyword: String, limit: Int) async throws -> [Song] {
        try await FmaClient().search(keyword: keyword, limit: limit)
    }

    public func resolveAudio(for song: Song) async throws -> ResolvedAudio {
        guard let fileURL = song.payload.extra?["fileURL"], !fileURL.isEmpty else {
            throw MusicError.noDownloadURL("FMA 歌曲缺少下载地址")
        }
        return prepared(try await FmaClient().resolveDownload(fileURL: fileURL))
    }

    public func lyric(for song: Song) async throws -> String? {
        nil
    }
}

public struct OpenGameArtProvider: MusicProvider {
    public let source: MusicSource = .openGameArt

    public init() {}

    public func search(keyword: String, limit: Int) async throws -> [Song] {
        try await OpenGameArtClient().search(keyword: keyword, limit: limit)
    }

    public func resolveAudio(for song: Song) async throws -> ResolvedAudio {
        guard let fileURL = song.payload.extra?["fileURL"], !fileURL.isEmpty else {
            throw MusicError.noDownloadURL("OpenGameArt 歌曲缺少下载地址")
        }
        return prepared(try await OpenGameArtClient().resolveDownload(fileURL: fileURL))
    }

    public func lyric(for song: Song) async throws -> String? {
        nil
    }
}

public struct SoundCloudProvider: MusicProvider {
    public let source: MusicSource = .soundcloud

    public init() {}

    public func search(keyword: String, limit: Int) async throws -> [Song] {
        try await SoundCloudClient().search(keyword: keyword, limit: limit)
    }

    public func resolveAudio(for song: Song) async throws -> ResolvedAudio {
        prepared(try await SoundCloudClient().resolveDownload(trackID: song.identifier))
    }

    public func lyric(for song: Song) async throws -> String? {
        nil
    }
}

public struct YouTubeProvider: MusicProvider {
    public let source: MusicSource = .youtube

    public init() {}

    public func search(keyword: String, limit: Int) async throws -> [Song] {
        try await YouTubeClient().search(keyword: keyword, limit: limit)
    }

    public func resolveAudio(for song: Song) async throws -> ResolvedAudio {
        prepared(try await YouTubeClient().resolveAudio(
            videoID: song.identifier,
            visitor: song.payload.extra?["visitor"]
        ))
    }

    public func lyric(for song: Song) async throws -> String? {
        nil
    }
}

public struct AppleProvider: MusicProvider {
    public let source: MusicSource = .apple

    public init() {}

    public func search(keyword: String, limit: Int) async throws -> [Song] {
        try await AppleMusicClient().search(keyword: keyword, limit: limit)
    }

    public func resolveAudio(for song: Song) async throws -> ResolvedAudio {
        prepared(try await AppleMusicClient().resolveAudio(
            trackID: song.identifier,
            preview: song.payload.extra?["preview"]
        ))
    }

    public func lyric(for song: Song) async throws -> String? {
        nil
    }
}

public struct SpotifyProvider: MusicProvider {
    public let source: MusicSource = .spotify

    public init() {}

    public func search(keyword: String, limit: Int) async throws -> [Song] {
        try await SpotifyClient().search(keyword: keyword, limit: limit)
    }

    public func resolveAudio(for song: Song) async throws -> ResolvedAudio {
        prepared(try await SpotifyClient().resolveAudio(
            trackID: song.identifier,
            preview: song.payload.extra?["preview"]
        ))
    }

    public func lyric(for song: Song) async throws -> String? {
        nil
    }
}

public struct GdStudioProvider: MusicProvider {
    public let source: MusicSource = .gdstudio

    public init() {}

    public func search(keyword: String, limit: Int) async throws -> [Song] {
        try await GdStudioClient().search(keyword: keyword, limit: limit)
    }

    public func resolveAudio(for song: Song) async throws -> ResolvedAudio {
        let extra = song.payload.extra ?? [:]
        guard let origin = extra["origin"], !origin.isEmpty else {
            throw MusicError.noDownloadURL("GD 音乐台歌曲缺少来源")
        }
        return prepared(try await GdStudioClient().resolveAudio(
            id: extra["urlID"] ?? song.identifier,
            origin: origin,
            preferredLossless: AppPreferences.preferLossless
        ))
    }

    public func lyric(for song: Song) async throws -> String? {
        let extra = song.payload.extra ?? [:]
        guard let origin = extra["origin"] else { return nil }
        return try await GdStudioClient().lyric(id: extra["urlID"] ?? song.identifier, origin: origin)
    }
}

public struct JbsouProvider: MusicProvider {
    public let source: MusicSource = .jbsou

    public init() {}

    public func search(keyword: String, limit: Int) async throws -> [Song] {
        try await JbsouClient().search(keyword: keyword, limit: limit)
    }

    public func resolveAudio(for song: Song) async throws -> ResolvedAudio {
        prepared(try await JbsouClient().resolveAudio(
            songID: song.identifier,
            rawPath: song.payload.extra?["url"] ?? ""
        ))
    }

    public func lyric(for song: Song) async throws -> String? {
        try await JbsouClient().lyric(rawPath: song.payload.extra?["lrc"] ?? "")
    }
}

public struct XiaoBaiProvider: MusicProvider {
    public let source: MusicSource = .xiaobai

    public init() {}

    public func search(keyword: String, limit: Int) async throws -> [Song] {
        try await XiaoBaiClient().search(keyword: keyword, limit: limit)
    }

    public func resolveAudio(for song: Song) async throws -> ResolvedAudio {
        prepared(try await XiaoBaiClient().resolveAudio(
            songID: song.identifier,
            rawPath: song.payload.extra?["url"] ?? ""
        ))
    }

    public func lyric(for song: Song) async throws -> String? {
        try await XiaoBaiClient().lyric(rawPath: song.payload.extra?["lrc"] ?? "")
    }
}

public struct Qqmp3Provider: MusicProvider {
    public let source: MusicSource = .qqmp3

    public init() {}

    public func search(keyword: String, limit: Int) async throws -> [Song] {
        try await Qqmp3Client().search(keyword: keyword, limit: limit)
    }

    public func resolveAudio(for song: Song) async throws -> ResolvedAudio {
        prepared(try await Qqmp3Client().resolveAudio(rid: song.identifier))
    }

    public func lyric(for song: Song) async throws -> String? {
        try await Qqmp3Client().lyric(rid: song.identifier)
    }
}

public struct YinyuekuProvider: MusicProvider {
    public let source: MusicSource = .yinyueku

    public init() {}

    public func search(keyword: String, limit: Int) async throws -> [Song] {
        try await YinyuekuClient().search(keyword: keyword, limit: limit)
    }

    public func resolveAudio(for song: Song) async throws -> ResolvedAudio {
        let extra = song.payload.extra ?? [:]
        guard let origin = extra["origin"], let sign = extra["sign"] else {
            throw MusicError.noDownloadURL("音乐库歌曲缺少签名")
        }
        return prepared(try await YinyuekuClient().resolveAudio(
            songID: song.identifier,
            origin: origin,
            sign: sign
        ))
    }

    public func lyric(for song: Song) async throws -> String? {
        let extra = song.payload.extra ?? [:]
        guard let origin = extra["origin"], let sign = extra["sign"] else { return nil }
        return try await YinyuekuClient().lyric(
            songID: song.identifier,
            origin: origin,
            lyricID: extra["lyricID"] ?? "",
            sign: sign
        )
    }
}

public struct SgogoProvider: MusicProvider {
    public let source: MusicSource = .sgogo

    public init() {}

    public func search(keyword: String, limit: Int) async throws -> [Song] {
        try await SgogoClient().search(keyword: keyword, limit: limit)
    }

    public func resolveAudio(for song: Song) async throws -> ResolvedAudio {
        prepared(try await SgogoClient().resolveAudio(songID: song.identifier))
    }

    public func lyric(for song: Song) async throws -> String? {
        try await SgogoClient().lyric(songID: song.identifier)
    }
}

public struct Mp3JuiceProvider: MusicProvider {
    public let source: MusicSource = .mp3juice

    public init() {}

    public func search(keyword: String, limit: Int) async throws -> [Song] {
        try await Mp3JuiceClient().search(keyword: keyword, limit: limit)
    }

    public func resolveAudio(for song: Song) async throws -> ResolvedAudio {
        prepared(try await Mp3JuiceClient().resolveAudio(videoID: song.identifier))
    }

    public func lyric(for song: Song) async throws -> String? {
        nil
    }
}

public struct HtqyyProvider: MusicProvider {
    public let source: MusicSource = .htqyy

    public init() {}

    public func search(keyword: String, limit: Int) async throws -> [Song] {
        try await HtqyyClient().search(keyword: keyword, limit: limit)
    }

    public func resolveAudio(for song: Song) async throws -> ResolvedAudio {
        prepared(try await HtqyyClient().resolveAudio(songID: song.identifier))
    }

    public func lyric(for song: Song) async throws -> String? {
        nil
    }
}

public struct KuwoProvider: MusicProvider {
    public let source: MusicSource = .kuwo

    public init() {}

    public func search(keyword: String, limit: Int) async throws -> [Song] {
        try await KuwoClient().search(keyword: keyword, limit: limit)
    }

    public func resolveAudio(for song: Song) async throws -> ResolvedAudio {
        guard let id = song.payload.kuwoID, !id.isEmpty else {
            throw MusicError.noDownloadURL("酷我歌曲缺少 ID")
        }
        return prepared(try await KuwoClient().resolveDownload(kuwoID: id))
    }

    public func lyric(for song: Song) async throws -> String? {
        guard let id = song.payload.kuwoID else { return nil }
        return try await KuwoClient().lyric(kuwoID: id)
    }
}

public struct KugouProvider: MusicProvider {
    public let source: MusicSource = .kugou

    public init() {}

    public func search(keyword: String, limit: Int) async throws -> [Song] {
        try await KugouClient().search(keyword: keyword, limit: limit)
    }

    public func resolveAudio(for song: Song) async throws -> ResolvedAudio {
        prepared(try await KugouClient().resolveDownload(payload: song.payload))
    }

    public func lyric(for song: Song) async throws -> String? {
        guard let hash = song.payload.kugouHash else { return nil }
        return try await KugouClient().lyric(
            songName: song.songName,
            duration: song.durationSeconds,
            hash: hash
        )
    }
}

public struct NeteaseProvider: MusicProvider {
    public let source: MusicSource = .netease

    public init() {}

    public func search(keyword: String, limit: Int) async throws -> [Song] {
        try await NeteaseClient().search(keyword: keyword, limit: limit)
    }

    public func resolveAudio(for song: Song) async throws -> ResolvedAudio {
        guard let id = song.payload.neteaseID else {
            throw MusicError.noDownloadURL("网易云歌曲缺少 ID")
        }
        return prepared(ResolvedAudio(url: try NeteaseClient().resolveDownloadURL(neteaseID: id), format: "MP3"))
    }

    public func lyric(for song: Song) async throws -> String? {
        guard let id = song.payload.neteaseID else { return nil }
        return try await NeteaseClient().lyric(neteaseID: id)
    }
}

public struct QishuiProvider: MusicProvider {
    public let source: MusicSource = .qishui

    public init() {}

    public func search(keyword: String, limit: Int) async throws -> [Song] {
        try await QishuiClient().search(keyword: keyword, limit: limit)
    }

    public func resolveAudio(for song: Song) async throws -> ResolvedAudio {
        guard let id = song.payload.qishuiID else {
            throw MusicError.noDownloadURL("汽水音乐歌曲缺少 ID")
        }
        return prepared(try await QishuiClient().resolveDownload(trackID: id))
    }

    public func lyric(for song: Song) async throws -> String? {
        guard let id = song.payload.qishuiID else { return nil }
        return try await QishuiClient().lyric(trackID: id)
    }
}

public struct AudiusProvider: MusicProvider {
    public let source: MusicSource = .audius

    public init() {}

    public func search(keyword: String, limit: Int) async throws -> [Song] {
        try await AudiusClient().search(keyword: keyword, limit: limit)
    }

    public func resolveAudio(for song: Song) async throws -> ResolvedAudio {
        guard let id = song.payload.audiusID else {
            throw MusicError.noDownloadURL("Audius 歌曲缺少 ID")
        }
        return prepared(try await AudiusClient().resolveDownload(audiusID: id))
    }

    public func lyric(for song: Song) async throws -> String? {
        nil
    }
}

public enum MusicProviderRegistry {
    public static func provider(for source: MusicSource) -> any MusicProvider {
        switch source {
        case .kuwo: return KuwoProvider()
        case .kugou: return KugouProvider()
        case .netease: return NeteaseProvider()
        case .qishui: return QishuiProvider()
        case .audius: return AudiusProvider()
        case .migu: return MiguProvider()
        case .fiveSing: return FiveSingProvider()
        case .bilibili: return BilibiliProvider()
        case .streetVoice: return StreetVoiceProvider()
        case .wikimedia: return WikimediaProvider()
        case .ccmixter: return CcMixterProvider()
        case .jamendo: return JamendoProvider()
        case .fma: return FmaProvider()
        case .openGameArt: return OpenGameArtProvider()
        case .soundcloud: return SoundCloudProvider()
        case .youtube: return YouTubeProvider()
        case .apple: return AppleProvider()
        case .spotify: return SpotifyProvider()
        case .gdstudio: return GdStudioProvider()
        case .jbsou: return JbsouProvider()
        case .xiaobai: return XiaoBaiProvider()
        case .qqmp3: return Qqmp3Provider()
        case .yinyueku: return YinyuekuProvider()
        case .sgogo: return SgogoProvider()
        case .mp3juice: return Mp3JuiceProvider()
        case .htqyy: return HtqyyProvider()
        }
    }

    public static func searchOne(source: MusicSource, keyword: String, limit: Int) async throws -> [Song] {
        try await provider(for: source).search(keyword: keyword, limit: limit)
    }

    public static func resolveAudio(for song: Song) async throws -> ResolvedAudio {
        try await provider(for: song.source).resolveAudio(for: song)
    }

    public static func lyric(for song: Song) async throws -> String? {
        try await provider(for: song.source).lyric(for: song)
    }
}