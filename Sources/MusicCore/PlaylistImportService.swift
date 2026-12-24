import Foundation

public struct PlaylistImportOutcome: Sendable {
    public let title: String
    public let source: MusicSource?
    public let songs: [Song]
    public let totalCount: Int
    public let unmatchedCount: Int

    public init(title: String, source: MusicSource?, songs: [Song], totalCount: Int, unmatchedCount: Int) {
        self.title = title
        self.source = source
        self.songs = songs
        self.totalCount = totalCount
        self.unmatchedCount = unmatchedCount
    }
}

public enum PlaylistImportService {
    public static func load(
        link: String,
        sources: [MusicSource],
        nameHint: String = "",
        maxSongs: Int = 1000,
        progress: (@Sendable (Int, Int) async -> Void)? = nil
    ) async throws -> PlaylistImportOutcome {
        let trimmed = link.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw MusicError.parseFailed("请粘贴歌单链接")
        }

        if QQPlaylistService.isQQPlaylistLink(trimmed) {
            guard !sources.isEmpty else {
                throw MusicError.parseFailed("QQ 歌单需要先勾选至少一个音乐源，用于逐首匹配可播放的版本")
            }
            let info = try await QQPlaylistService.fetch(urlString: trimmed, maxSongs: maxSongs)
            let result = await QQPlaylistService.match(tracks: info.tracks, sources: SourceCatalog.fullAudioSources(sources), progress: progress)
            guard !result.songs.isEmpty else {
                throw MusicError.parseFailed("未能在所选音乐源中匹配到《\(info.title)》中的歌曲，请勾选更多音乐源后重试")
            }
            let title = nameHint.isEmpty ? info.title : nameHint
            return PlaylistImportOutcome(
                title: title,
                source: nil,
                songs: result.songs,
                totalCount: info.tracks.count,
                unmatchedCount: result.unmatched.count
            )
        }

        let outcome = try await PlaylistService.parse(urlString: trimmed, maxSongs: maxSongs)
        guard !outcome.songs.isEmpty else {
            throw MusicError.parseFailed("歌单中没有可导入的歌曲")
        }
        let title = nameHint.isEmpty ? (outcome.title ?? "\(outcome.source.displayName)歌单") : nameHint
        return PlaylistImportOutcome(
            title: title,
            source: outcome.source,
            songs: outcome.songs,
            totalCount: outcome.songs.count,
            unmatchedCount: 0
        )
    }
}