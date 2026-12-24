import Foundation

/// Apple Music 榜单只用于选曲：读取地区热播榜后，按歌名与歌手在可用音源中逐首匹配播放版本。
public enum AppleMusicChartService {
    private static let legacyBaseURL = "https://itunes.apple.com"
    private static let marketingBaseURL = "https://rss.marketingtools.apple.com/api/v2"
    private static let cache = ChartCache()

    private actor ChartCache {
        private struct Entry {
            let tracks: [ChartTrack]
            let date: Date
        }

        private var entries: [String: Entry] = [:]
        private let ttl: TimeInterval = 300

        func cachedTracks(for storefront: String) -> [ChartTrack]? {
            guard let entry = entries[storefront],
                  Date().timeIntervalSince(entry.date) < ttl else {
                return nil
            }
            return entry.tracks
        }

        func store(_ tracks: [ChartTrack], for storefront: String) {
            entries[storefront] = Entry(tracks: tracks, date: Date())
        }
    }

    public static func songs(
        storefront: String,
        page: Int,
        limit: Int,
        sources: [MusicSource],
        forceRefresh: Bool = false
    ) async throws -> [Song] {
        guard limit > 0 else { return [] }
        let tracks = try await fetchTracks(storefront: storefront, forceRefresh: forceRefresh)
        guard !tracks.isEmpty else { return [] }

        let start = max(0, (page - 1) * limit)
        guard start < tracks.count else { return [] }
        let pageTracks = Array(tracks.dropFirst(start).prefix(limit))
        let pool = SourceCatalog.fullAudioSources(sources.isEmpty ? [.kuwo, .kugou, .netease] : sources)

        var results = [Song?](repeating: nil, count: pageTracks.count)
        let batchSize = 8
        var batchStart = 0
        while batchStart < pageTracks.count {
            let end = min(batchStart + batchSize, pageTracks.count)
            await withTaskGroup(of: (Int, Song?).self) { group in
                for index in batchStart..<end {
                    let track = pageTracks[index]
                    group.addTask {
                        (index, await match(track, sources: pool))
                    }
                }
                for await (index, song) in group {
                    results[index] = song
                }
            }
            batchStart = end
        }

        var seen = Set<String>()
        var songs: [Song] = []
        for song in results.compactMap({ $0 }) {
            let key = "\(song.source.rawValue)|\(song.identifier)"
            if seen.insert(key).inserted { songs.append(song) }
        }
        return songs
    }

    private struct ChartTrack {
        let songName: String
        let singers: String
    }

    private static func match(_ track: ChartTrack, sources: [MusicSource]) async -> Song? {
        let query = TrackQuery(songName: track.songName, singers: track.singers)
        for source in sources {
            if let song = await TrackMatcher.matchOne(query, sources: [source], limit: 6) {
                return song
            }
        }
        return nil
    }

    private static func fetchTracks(storefront: String, forceRefresh: Bool) async throws -> [ChartTrack] {
        if !forceRefresh, let cached = await cache.cachedTracks(for: storefront) {
            return cached
        }

        var tracks = (try? await fetchLegacyTracks(storefront: storefront)) ?? []
        if tracks.isEmpty {
            tracks = try await fetchMarketingTracks(storefront: storefront)
        }
        guard !tracks.isEmpty else {
            throw MusicError.parseFailed("Apple Music 榜单响应异常")
        }
        await cache.store(tracks, for: storefront)
        return tracks
    }

    /// iTunes 榜单接口响应稳定在 1 秒内；原 marketingtools 接口偶发 504 并挂起 30 秒。
    private static func fetchLegacyTracks(storefront: String) async throws -> [ChartTrack] {
        let url = "\(legacyBaseURL)/\(storefront)/rss/topsongs/limit=100/json"
        let data = try await HTTPClient.shared.data(url, timeout: 8)
        guard let object = try? JSONSerialization.jsonObject(with: data),
              let root = object as? [String: Any],
              let feed = root["feed"] as? [String: Any],
              let results = feed["entry"] as? [[String: Any]] else {
            throw MusicError.parseFailed("Apple Music 榜单响应异常")
        }
        return makeTracks(from: results) { item in
            let attributes = (item["id"] as? [String: Any])?["attributes"] as? [String: Any]
            return (
                labelValue(item["im:name"]),
                labelValue(item["im:artist"]),
                stringValue(attributes?["im:id"])
            )
        }
    }

    private static func fetchMarketingTracks(storefront: String) async throws -> [ChartTrack] {
        let url = "\(marketingBaseURL)/\(storefront)/music/most-played/100/songs.json"
        let data = try await HTTPClient.shared.data(url, timeout: 12)
        guard let object = try? JSONSerialization.jsonObject(with: data),
              let root = object as? [String: Any],
              let feed = root["feed"] as? [String: Any],
              let results = feed["results"] as? [[String: Any]] else {
            throw MusicError.parseFailed("Apple Music 榜单响应异常")
        }
        return makeTracks(from: results) { item in
            (stringValue(item["name"]), stringValue(item["artistName"]), stringValue(item["id"]))
        }
    }

    private static func makeTracks(
        from results: [[String: Any]],
        extract: ([String: Any]) -> (String, String, String)
    ) -> [ChartTrack] {
        var seen = Set<String>()
        var tracks: [ChartTrack] = []
        for item in results {
            let (rawName, rawSingers, trackID) = extract(item)
            let songName = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
            let singers = rawSingers.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !songName.isEmpty, !singers.isEmpty else { continue }

            let key = trackID.isEmpty
                ? "\(songName.lowercased())|\(singers.lowercased())"
                : trackID
            guard seen.insert(key).inserted else { continue }

            tracks.append(
                ChartTrack(
                    songName: TextUtils.decodeHTMLEntities(songName),
                    singers: TextUtils.decodeHTMLEntities(singers)
                )
            )
        }
        return tracks
    }

    private static func labelValue(_ value: Any?) -> String {
        if let object = value as? [String: Any], let label = object["label"] as? String {
            return label
        }
        return stringValue(value)
    }

    private static func stringValue(_ value: Any?) -> String {
        if let string = value as? String { return string }
        if let number = value as? NSNumber { return number.stringValue }
        return ""
    }
}