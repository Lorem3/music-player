import Foundation

/// 源原生歌词缺失时，按歌名 / 歌手 / 时长到 LRCLib 与原平台搜索结果中匹配同步歌词。
enum LyricsMatcher {
    private static let cache = NSCache<NSString, NSString>()
    private static let lrclibUserAgent = "MusicDownloader/1.0 (macOS; lyrics match)"

    static func lyric(for song: Song) async -> String? {
        let key = "\(song.source.rawValue)|\(song.identifier)" as NSString
        if let cached = cache.object(forKey: key) {
            return cached.length > 0 ? (cached as String) : nil
        }
        var result = await lrclibLyric(for: song)
        if result == nil { result = await sourceLyric(for: song, source: .netease) }
        if result == nil { result = await sourceLyric(for: song, source: .kugou) }
        if result == nil { result = await sourceLyric(for: song, source: .kuwo) }
        // 空串用于记住「没找到」，避免电台循环时反复请求
        cache.setObject((result ?? "") as NSString, forKey: key)
        return result
    }

    // MARK: - LRCLib

    private static func lrclibLyric(for song: Song) async -> String? {
        if let exact = await lrclibGet(song) { return exact }
        return await lrclibSearch(song)
    }

    private static func lrclibGet(_ song: Song) async -> String? {
        var components = URLComponents(string: "https://lrclib.net/api/get")!
        var items = [
            URLQueryItem(name: "track_name", value: song.songName),
            URLQueryItem(name: "artist_name", value: song.singers),
        ]
        if let duration = song.durationSeconds, duration > 0 {
            items.append(URLQueryItem(name: "duration", value: String(duration)))
        }
        components.queryItems = items
        guard let url = components.url,
              let json = try? await http.json(url.absoluteString, headers: headers) else {
            return nil
        }
        guard (json["instrumental"] as? Bool) != true else { return nil }
        let synced = (json["syncedLyrics"] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard let synced, !synced.isEmpty else { return nil }
        return synced
    }

    private static func lrclibSearch(_ song: Song) async -> String? {
        var components = URLComponents(string: "https://lrclib.net/api/search")!
        components.queryItems = [URLQueryItem(name: "track_name", value: song.songName)]
        guard let url = components.url,
              let data = try? await http.data(url.absoluteString, headers: headers),
              let records = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
            return nil
        }
        let targetTitle = normalize(song.songName)
        let targetArtists = artistSet(song.singers)
        guard !targetTitle.isEmpty else { return nil }

        var best: (score: Double, lyric: String)?
        for record in records {
            guard (record["instrumental"] as? Bool) != true else { continue }
            let title = record["trackName"] as? String ?? ""
            var score = titleScore(targetTitle, normalize(title))
            guard score > 0 else { continue }
            guard !hasDistractingVariant(title, comparedTo: song.songName) else { continue }

            let artists = artistSet(record["artistName"] as? String ?? "")
            if !targetArtists.isEmpty, !artists.isEmpty {
                if !targetArtists.isDisjoint(with: artists) {
                    score += 4
                } else if targetArtists.contains(where: { target in
                    artists.contains(where: { $0.contains(target) || target.contains($0) })
                }) {
                    score += 2
                } else {
                    continue
                }
            }

            if let mine = song.durationSeconds,
               let theirs = (record["duration"] as? NSNumber)?.intValue, mine > 0, theirs > 0 {
                let diff = abs(mine - theirs)
                if diff <= 3 { score += 2 }
                else if diff <= 10 { score += 1 }
                else if diff > 30 { continue }
            }

            let synced = (record["syncedLyrics"] as? String)?
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard let synced, !synced.isEmpty else { continue }
            if best == nil || score > best!.score {
                best = (score, synced)
            }
        }
        return best?.lyric
    }

    private static var headers: [String: String] {
        ["User-Agent": lrclibUserAgent, "Accept": "application/json"]
    }

    private static let http = HTTPClient.shared

    // MARK: - 其它平台兜底

    private static func sourceLyric(for song: Song, source: MusicSource) async -> String? {
        guard let match = await bestMatch(for: song, source: source) else { return nil }
        let lyric: String?
        switch source {
        case .netease:
            guard let id = match.payload.neteaseID else { return nil }
            lyric = try? await NeteaseClient().lyric(neteaseID: id)
        case .kugou:
            guard let hash = match.payload.kugouHash else { return nil }
            lyric = try? await KugouClient().lyric(
                songName: match.songName,
                duration: match.durationSeconds,
                hash: hash
            )
        case .kuwo:
            guard let id = match.payload.kuwoID else { return nil }
            lyric = try? await KuwoClient().lyric(kuwoID: id)
        default:
            return nil
        }
        guard let lyric, !lyric.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return nil
        }
        // 各平台歌词接口偶尔会返回同接口下别人的歌词，用 LRC 头信息兜底校验
        guard lyricConsistent(lyric, with: song) else { return nil }
        return lyric
    }

    private static func lyricConsistent(_ lyric: String, with song: Song) -> Bool {
        let targetTitle = normalize(song.songName)
        if let title = metadataHeader("ti", in: lyric), !targetTitle.isEmpty,
           titleScore(targetTitle, normalize(title)) <= 0 {
            return false
        }
        let targetArtists = artistSet(song.singers)
        if let artist = metadataHeader("ar", in: lyric), !targetArtists.isEmpty {
            let artists = artistSet(artist)
            if !artists.isEmpty,
               artists.isDisjoint(with: targetArtists),
               !targetArtists.contains(where: { target in
                   artists.contains(where: { $0.contains(target) || target.contains($0) })
               }) {
                return false
            }
        }
        return true
    }

    private static func metadataHeader(_ name: String, in lyric: String) -> String? {
        for line in lyric.components(separatedBy: .newlines).prefix(15) {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            guard trimmed.hasPrefix("["), trimmed.hasSuffix("]") else { continue }
            let body = trimmed.dropFirst().dropLast()
            guard let colon = body.firstIndex(of: ":"),
                  body[..<colon].lowercased() == name else { continue }
            let value = body[body.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            if !value.isEmpty { return value }
        }
        return nil
    }

    private static func bestMatch(for song: Song, source: MusicSource) async -> Song? {
        let firstArtist = artistParts(song.singers).first ?? ""
        var keywords = [firstArtist.isEmpty ? song.songName : "\(song.songName) \(firstArtist)"]
        if !firstArtist.isEmpty { keywords.append(song.songName) }

        var candidates: [Song] = []
        for keyword in keywords {
            let found: [Song]
            switch source {
            case .netease: found = (try? await NeteaseClient().search(keyword: keyword, limit: 6)) ?? []
            case .kugou: found = (try? await KugouClient().search(keyword: keyword, limit: 6)) ?? []
            case .kuwo: found = (try? await KuwoClient().search(keyword: keyword, limit: 6)) ?? []
            default: found = []
            }
            candidates.append(contentsOf: found)
            if !candidates.isEmpty { break }
        }
        guard !candidates.isEmpty else { return nil }
        return pick(from: candidates, target: song)
    }

    private static func pick(from candidates: [Song], target: Song) -> Song? {
        let targetTitle = normalize(target.songName)
        let targetArtists = artistSet(target.singers)
        guard !targetTitle.isEmpty else { return nil }

        var best: (song: Song, score: Double)?
        for candidate in candidates {
            guard !hasDistractingVariant(candidate.songName, comparedTo: target.songName) else { continue }
            var score = titleScore(targetTitle, normalize(candidate.songName))
            guard score > 0 else { continue }

            let artists = artistSet(candidate.singers)
            var artistMatched = false
            if !targetArtists.isEmpty, !artists.isEmpty {
                if !targetArtists.isDisjoint(with: artists) {
                    score += 4
                    artistMatched = true
                } else if targetArtists.contains(where: { t in
                    artists.contains(where: { $0.contains(t) || t.contains($0) })
                }) {
                    score += 2
                    artistMatched = true
                }
            }

            var durationClose = false
            if let mine = target.durationSeconds,
               let theirs = candidate.durationSeconds, mine > 0, theirs > 0 {
                let diff = abs(mine - theirs)
                if diff <= 3 {
                    score += 3
                    durationClose = true
                } else if diff <= 10 {
                    score += 1
                } else if diff > 30 {
                    continue
                }
            }
            // 歌手不一致时必须时长几乎一致，避免同名不同歌拿到错歌词
            if !targetArtists.isEmpty, !artists.isEmpty, !artistMatched, !durationClose {
                continue
            }

            if best == nil || score > best!.score {
                best = (candidate, score)
            }
        }
        return best?.song
    }

    // MARK: - 文本评分

    private static func titleScore(_ target: String, _ candidate: String) -> Double {
        guard !candidate.isEmpty else { return 0 }
        if candidate == target { return 6 }
        if candidate.contains(target) || target.contains(candidate) { return 3 }
        return 0
    }

    private static func hasDistractingVariant(_ candidate: String, comparedTo target: String) -> Bool {
        let lowerCandidate = candidate.lowercased()
        let lowerTarget = target.lowercased()
        for token in ["伴奏", "ktv", "karaoke", "纯音乐", "instrumental"] {
            if lowerCandidate.contains(token), !lowerTarget.contains(token) { return true }
        }
        return false
    }

    private static func normalize(_ text: String) -> String {
        let scalars = text.lowercased().unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }
        return String(String.UnicodeScalarView(scalars))
    }

    private static func artistParts(_ text: String) -> [String] {
        text
            .split(whereSeparator: { "/、&,，;；".contains($0) })
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }

    private static func artistSet(_ text: String) -> Set<String> {
        Set(artistParts(text).map(normalize).filter { !$0.isEmpty })
    }
}
