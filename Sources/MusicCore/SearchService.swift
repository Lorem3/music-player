import Foundation

public enum SearchService {
    public static func search(keyword: String, sources: [MusicSource], perSourceLimit: Int) async -> SearchOutcome {
        guard !sources.isEmpty else { return SearchOutcome(songs: [], failures: []) }
        let limit = max(1, perSourceLimit)
        var songsBySource: [MusicSource: [Song]] = [:]
        var failures: [MusicSource: String] = [:]

        await withTaskGroup(of: (MusicSource, [Song]?, String?).self) { group in
            for source in sources {
                group.addTask {
                    do {
                        let songs = try await searchOne(source: source, keyword: keyword, limit: limit)
                        return (source, songs, nil)
                    } catch {
                        return (source, nil, error.localizedDescription)
                    }
                }
            }
            for await (source, result, message) in group {
                if let result {
                    songsBySource[source] = result
                } else if let message {
                    failures[source] = message
                }
            }
        }

        var ordered: [Song] = []
        var failureList: [SourceFailure] = []
        for source in sources {
            if let songs = songsBySource[source] {
                ordered.append(contentsOf: songs)
            } else if let message = failures[source] {
                failureList.append(SourceFailure(source: source, message: message))
            }
        }
        return SearchOutcome(songs: ordered, failures: failureList)
    }

    public static func searchOne(source: MusicSource, keyword: String, limit: Int) async throws -> [Song] {
        try await MusicProviderRegistry.searchOne(source: source, keyword: keyword, limit: max(1, limit))
    }
}

public struct PlaylistOutcome: Sendable {
    public let source: MusicSource
    public let songs: [Song]
    public let title: String?

    public init(source: MusicSource, songs: [Song], title: String? = nil) {
        self.source = source
        self.songs = songs
        self.title = title
    }
}

public enum PlaylistService {
    public static func detectSource(urlString: String) -> MusicSource? {
        let lower = urlString.lowercased()
        if lower.contains("kuwo.cn") { return .kuwo }
        if lower.contains("kugou.com") { return .kugou }
        if lower.contains("music.163.com") || lower.contains("163cn.tv") || lower.contains("y.music.163.com") {
            return .netease
        }
        if lower.contains("douyin.com/qishui") || lower.contains("qishui.com") || lower.contains("qishui.douyin.com") {
            return .qishui
        }
        if lower.contains("audius.co") {
            return .audius
        }
        return nil
    }

    public static func extractID(from urlString: String, source: MusicSource) -> String? {
        let patterns: [String]
        switch source {
        case .kuwo:
            patterns = ["playlist_detail[/=](\\d+)", "[?&]id=(\\d+)"]
        case .kugou:
            patterns = ["special/single/(\\d+)", "specialid=(\\d+)"]
        case .netease:
            patterns = ["playlist\\?id=(\\d+)", "playlist/(\\d+)", "[?&]id=(\\d+)"]
        case .qishui:
            patterns = ["playlist_id=(\\d+)", "/playlist/(\\d+)", "track_id=(\\d+)", "/song/(\\d+)", "/track/(\\d+)"]
        case .audius:
            patterns = []
        default:
            patterns = []
        }
        for pattern in patterns {
            if let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
               let match = regex.firstMatch(in: urlString, range: NSRange(urlString.startIndex..., in: urlString)),
               match.numberOfRanges > 1,
               let range = Range(match.range(at: 1), in: urlString) {
                return String(urlString[range])
            }
        }
        // 兜底：取 URL 中最长的一串数字
        if let regex = try? NSRegularExpression(pattern: "\\d{5,}", options: []),
           let match = regex.firstMatch(in: urlString, range: NSRange(urlString.startIndex..., in: urlString)),
           let range = Range(match.range, in: urlString) {
            return String(urlString[range])
        }
        return nil
    }

    public static func parse(urlString: String, maxSongs: Int = 1000) async throws -> PlaylistOutcome {
        guard let source = detectSource(urlString: urlString) else {
            if QQPlaylistService.isQQPlaylistLink(urlString) {
                throw MusicError.parseFailed("QQ 歌单请使用「解析歌单链接」模式导入，应用会在其他平台逐首搜索匹配")
            }
            throw MusicError.parseFailed("无法识别歌单链接所属平台，目前支持酷我、酷狗、网易云音乐、汽水音乐的歌单链接，QQ 音乐歌单可多源匹配导入，Audius 仅支持关键词搜索")
        }
        var link = urlString
        if source == .qishui, let resolved = await QishuiClient.resolveShareLink(link) {
            link = resolved
        }
        guard let playlistID = extractID(from: link, source: source) else {
            throw MusicError.parseFailed("无法从链接中提取歌单 ID")
        }
        let songs: [Song]
        var title: String?
        switch source {
        case .kuwo: songs = try await KuwoClient().playlist(id: playlistID, maxSongs: maxSongs)
        case .kugou: songs = try await KugouClient().playlist(id: playlistID, maxSongs: maxSongs)
        case .netease: songs = try await NeteaseClient().playlist(id: playlistID, maxSongs: maxSongs)
        case .qishui:
            let lower = link.lowercased()
            if lower.contains("playlist") {
                let playlist = try await QishuiClient().playlist(id: playlistID, maxSongs: maxSongs)
                songs = playlist.songs
                title = playlist.title
            } else if lower.contains("/track") || lower.contains("track_id=") || lower.contains("/song/") {
                songs = [try await QishuiClient().track(trackID: playlistID)]
            } else if let playlist = try? await QishuiClient().playlist(id: playlistID, maxSongs: maxSongs) {
                songs = playlist.songs
                title = playlist.title
            } else {
                songs = [try await QishuiClient().track(trackID: playlistID)]
            }
        case .audius:
            throw MusicError.parseFailed("Audius 暂不支持歌单链接，请使用关键词搜索")
        default:
            throw MusicError.parseFailed("\(source.displayName) 暂不支持歌单链接，请使用关键词搜索")
        }
        if songs.isEmpty {
            throw MusicError.parseFailed("歌单 \(playlistID) 没有解析到歌曲，可能是私密歌单或链接已失效")
        }
        return PlaylistOutcome(source: source, songs: songs, title: title)
    }
}
