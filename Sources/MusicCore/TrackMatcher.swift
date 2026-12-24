import Foundation

struct TrackQuery: Sendable, Hashable {
    let songName: String
    let singers: String
    let durationSeconds: Int?

    init(songName: String, singers: String, durationSeconds: Int? = nil) {
        self.songName = songName
        self.singers = singers
        self.durationSeconds = durationSeconds
    }

    init(song: Song) {
        self.init(songName: song.songName, singers: song.singers, durationSeconds: song.durationSeconds)
    }

    init(track: QQPlaylistTrack) {
        self.init(songName: track.songName, singers: track.singers, durationSeconds: track.durationSeconds)
    }
}

enum TrackMatcher {
    static func matchOne(_ query: TrackQuery, sources: [MusicSource], limit: Int) async -> Song? {
        let matches = await rankedCandidates(query, sources: sources, limit: limit)
        return matches.first
    }

    static func rankedCandidates(_ query: TrackQuery, sources: [MusicSource], limit: Int) async -> [Song] {
        let firstSinger = query.singers
            .split(whereSeparator: { "/、&,，".contains($0) })
            .first
            .map { $0.trimmingCharacters(in: .whitespaces) } ?? ""
        var keywords = [query.songName + (firstSinger.isEmpty ? "" : " " + firstSinger)]
        if !firstSinger.isEmpty {
            keywords.append(query.songName)
        }
        var seen = Set<String>()
        var ranked: [Song] = []
        for keyword in keywords {
            for source in sources {
                guard let candidates = try? await search(source: source, keyword: keyword, limit: limit),
                      !candidates.isEmpty else { continue }
                for song in rankedMatches(query, candidates: candidates) {
                    let key = "\(song.source.rawValue)|\(song.identifier)"
                    guard seen.insert(key).inserted else { continue }
                    ranked.append(song)
                }
            }
        }
        return ranked
    }

    private static func rankedMatches(_ query: TrackQuery, candidates: [Song]) -> [Song] {
        candidates
            .map { (song: $0, score: score(query: query, song: $0)) }
            .filter { $0.score >= 4 }
            .enumerated()
            .sorted { left, right in
                left.element.score != right.element.score
                    ? left.element.score > right.element.score
                    : left.offset < right.offset
            }
            .map { $0.element.song }
    }

    private static func score(query: TrackQuery, song: Song) -> Double {
        let target = normalize(query.songName)
        let candidate = normalize(song.songName)
        guard !target.isEmpty, !candidate.isEmpty else { return -1 }

        var value = 0.0
        if target == candidate {
            value += 6
        } else if candidate.contains(target) || target.contains(candidate) {
            value += 3
        } else {
            return -1
        }

        let targetSingers = singerSet(query.singers)
        let candidateSingers = singerSet(song.singers)
        if !targetSingers.isEmpty, !candidateSingers.isEmpty {
            if !targetSingers.isDisjoint(with: candidateSingers) {
                value += 4
            } else if candidateSingers.contains(where: { c in targetSingers.contains(where: { $0.contains(c) || c.contains($0) }) }) {
                value += 2
            } else {
                // 歌手完全不同时多半是同名翻唱，宁可不匹配也不要下错版本
                return -1
            }
        }

        if let first = query.durationSeconds, let second = song.durationSeconds, first > 0, second > 0 {
            let diff = abs(first - second)
            if diff <= 3 {
                value += 2
            } else if diff <= 10 {
                value += 1
            } else if diff > 30 {
                value -= 1
            }
        }

        let lowerTrack = query.songName.lowercased()
        let lowerCandidate = song.songName.lowercased()
        for token in ["伴奏", "ktv", "karaoke", "纯音乐", "instrumental"] where lowerCandidate.contains(token) && !lowerTrack.contains(token) {
            return -1
        }
        if lowerCandidate.contains("live") && !lowerTrack.contains("live") {
            value -= 1.5
        }
        return value
    }

    private static func normalize(_ text: String) -> String {
        let lowered = text.lowercased()
        let scalars = lowered.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }
        return String(String.UnicodeScalarView(scalars))
    }

    private static func singerSet(_ text: String) -> Set<String> {
        let parts = text.split(whereSeparator: { "/、&,，;；".contains($0) })
        var result = Set<String>()
        for part in parts {
            let normalized = normalize(String(part))
            if !normalized.isEmpty {
                result.insert(normalized)
            }
        }
        return result
    }

    private static func search(source: MusicSource, keyword: String, limit: Int) async throws -> [Song] {
        try await SearchService.searchOne(source: source, keyword: keyword, limit: limit)
    }
}

public struct SourceSwitchPair: Sendable {
    public let original: Song
    public let replacement: Song

    public init(original: Song, replacement: Song) {
        self.original = original
        self.replacement = replacement
    }
}

public struct SourceSwitchResult: Sendable {
    public let pairs: [SourceSwitchPair]
    public let unmatched: [Song]
    public let target: MusicSource

    public init(pairs: [SourceSwitchPair], unmatched: [Song], target: MusicSource) {
        self.pairs = pairs
        self.unmatched = unmatched
        self.target = target
    }
}

public enum SourceSwitchService {
    public static func rematch(
        _ songs: [Song],
        to source: MusicSource,
        perSongLimit: Int = 8,
        progress: (@Sendable (Int, Int) -> Void)? = nil
    ) async -> SourceSwitchResult {
        guard !songs.isEmpty else {
            return SourceSwitchResult(pairs: [], unmatched: [], target: source)
        }
        var results = [Song?](repeating: nil, count: songs.count)
        var completed = 0
        let batchSize = 4
        var start = 0
        while start < songs.count {
            let end = min(start + batchSize, songs.count)
            await withTaskGroup(of: (Int, Song?).self) { group in
                for index in start..<end {
                    let song = songs[index]
                    group.addTask {
                        if song.source == source {
                            return (index, song)
                        }
                        let query = TrackQuery(song: song)
                        return (index, await TrackMatcher.matchOne(query, sources: [source], limit: perSongLimit))
                    }
                }
                for await (index, song) in group {
                    results[index] = song
                    completed += 1
                    progress?(completed, songs.count)
                }
            }
            start = end
        }

        var seen = Set<String>()
        var pairs: [SourceSwitchPair] = []
        var unmatched: [Song] = []
        for (index, song) in songs.enumerated() {
            guard let replacement = results[index] else {
                unmatched.append(song)
                continue
            }
            let key = "\(replacement.source.rawValue)|\(replacement.identifier)"
            guard seen.insert(key).inserted else { continue }
            pairs.append(SourceSwitchPair(original: song, replacement: replacement))
        }
        return SourceSwitchResult(pairs: pairs, unmatched: unmatched, target: source)
    }
}