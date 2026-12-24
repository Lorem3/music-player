import Foundation

public struct MetadataQuery: Sendable {
    public let fileURL: URL
    public let title: String
    public let artist: String
    public let duration: Double?
    public let needsTitle: Bool
    public let needsArtist: Bool
    public let needsAlbum: Bool
    public let needsYear: Bool
    public let needsCover: Bool

    public init(
        fileURL: URL,
        title: String,
        artist: String,
        duration: Double?,
        needsTitle: Bool,
        needsArtist: Bool,
        needsAlbum: Bool,
        needsYear: Bool,
        needsCover: Bool
    ) {
        self.fileURL = fileURL
        self.title = title
        self.artist = artist
        self.duration = duration
        self.needsTitle = needsTitle
        self.needsArtist = needsArtist
        self.needsAlbum = needsAlbum
        self.needsYear = needsYear
        self.needsCover = needsCover
    }

    public var hasWork: Bool {
        needsTitle || needsArtist || needsAlbum || needsYear || needsCover
    }
}

public struct MetadataSuggestion: Sendable, Identifiable {
    public var id: String { query.fileURL.path }
    public let query: MetadataQuery
    public let title: String?
    public let artist: String?
    public let album: String?
    public let year: Int?
    public let coverURL: URL?
    public let providerName: String?
    public let confidence: Double
    public let note: String

    public var isMatched: Bool { providerName != nil }

    public var primaryArtist: String? { artist }

    public init(
        query: MetadataQuery,
        title: String?,
        artist: String?,
        album: String?,
        year: Int?,
        coverURL: URL?,
        providerName: String?,
        confidence: Double,
        note: String
    ) {
        self.query = query
        self.title = title
        self.artist = artist
        self.album = album
        self.year = year
        self.coverURL = coverURL
        self.providerName = providerName
        self.confidence = confidence
        self.note = note
    }

    public var hasAnyValue: Bool {
        (query.needsTitle && title != nil)
            || (query.needsArtist && artist != nil)
            || (query.needsAlbum && album != nil)
            || (query.needsYear && year != nil)
            || (query.needsCover && coverURL != nil)
    }
}

public struct MetadataEnricher: Sendable {
    private let http: HTTPClient

    public init(http: HTTPClient = .shared) {
        self.http = http
    }

    public func suggest(for query: MetadataQuery) async -> MetadataSuggestion {
        guard query.hasWork else {
            return MetadataSuggestion(
                query: query, title: nil, artist: nil, album: nil, year: nil,
                coverURL: nil, providerName: nil, confidence: 0, note: "标签完整"
            )
        }

        let threshold = Self.threshold(for: query)
        async let netease = searchNetease(query: query)
        async let qqList = searchQQ(query: query)
        let primaryPool = Self.usable((await netease ?? []) + (await qqList ?? []), query: query)

        guard let primary = Self.best(in: primaryPool, threshold: threshold) else {
            // 网易云 / QQ 都没有可信结果时，改用酷我、酷狗补充
            guard let supplement = await supplementaryMatch(
                for: query, matching: nil, threshold: threshold
            ) else {
                return MetadataSuggestion(
                    query: query, title: nil, artist: nil, album: nil, year: nil,
                    coverURL: nil, providerName: nil, confidence: 0, note: "未找到可信匹配"
                )
            }
            return Self.makeSuggestion(
                query: query,
                primary: supplement,
                values: Self.values(from: supplement),
                providers: [supplement.provider]
            )
        }

        var values = await values(for: query, primary: primary, pool: primaryPool)
        var providers = values.providers

        if Self.stillMissing(query: query, values: values.merged) {
            if let supplement = await supplementaryMatch(
                for: query, matching: primary, threshold: threshold
            ) {
                Self.fill(&values, from: supplement)
                providers = values.providers
            }
        }

        return Self.makeSuggestion(
            query: query,
            primary: primary,
            values: values,
            providers: providers
        )
    }

    private struct CandidateValues {
        var merged: (title: String, artist: String, album: String?, year: Int?, coverURL: URL?)
        var providers: [String]
    }

    private static func values(from candidate: Candidate) -> CandidateValues {
        CandidateValues(
            merged: (candidate.title, candidate.artist, candidate.album, candidate.year, candidate.coverURL),
            providers: [candidate.provider]
        )
    }

    private func values(
        for query: MetadataQuery,
        primary: Candidate,
        pool: [Candidate]
    ) async -> CandidateValues {
        let title = primary.title
        var artist = primary.artist
        var album = primary.album
        var year = primary.year
        var cover = primary.coverURL
        var providers = [primary.provider]

        let others = pool
            .filter { $0.score > 0 && !($0.provider == primary.provider && $0.title == primary.title) }
            .sorted { $0.score > $1.score }
            .filter { Self.compatible($0, primary) }
        for candidate in others {
            if artist.isEmpty, !candidate.artist.isEmpty {
                artist = candidate.artist
                providers.append(candidate.provider)
            }
            if album == nil, let value = candidate.album {
                album = value
                providers.append(candidate.provider)
            }
            if year == nil, let value = candidate.year {
                year = value
                providers.append(candidate.provider)
            }
            if cover == nil, let value = candidate.coverURL {
                cover = value
                providers.append(candidate.provider)
            }
        }
        if query.needsCover, cover == nil, let songID = primary.neteaseID {
            cover = await neteaseCoverURL(songID: songID)
            if cover != nil { providers.append("网易云") }
        }
        return CandidateValues(merged: (title, artist, album, year, cover), providers: providers)
    }

    private static func fill(_ values: inout CandidateValues, from candidate: Candidate) {
        var merged = values.merged
        if merged.artist.isEmpty, !candidate.artist.isEmpty {
            merged.artist = candidate.artist
            values.providers.append(candidate.provider)
        }
        if merged.album == nil, let value = candidate.album {
            merged.album = value
            values.providers.append(candidate.provider)
        }
        if merged.year == nil, let value = candidate.year {
            merged.year = value
            values.providers.append(candidate.provider)
        }
        if merged.coverURL == nil, let value = candidate.coverURL {
            merged.coverURL = value
            values.providers.append(candidate.provider)
        }
        values.merged = merged
    }

    private static func stillMissing(
        query: MetadataQuery,
        values: (title: String, artist: String, album: String?, year: Int?, coverURL: URL?)
    ) -> Bool {
        // 酷我、酷狗只提供标题 / 歌手 / 专辑 / 封面，只缺年份时不必再查
        (query.needsTitle && values.title.isEmpty)
            || (query.needsArtist && values.artist.isEmpty)
            || (query.needsAlbum && values.album == nil)
            || (query.needsCover && values.coverURL == nil)
    }

    private static func makeSuggestion(
        query: MetadataQuery,
        primary: Candidate,
        values: CandidateValues,
        providers: [String]
    ) -> MetadataSuggestion {
        var seen = Set<String>()
        let names = providers.filter { seen.insert($0).inserted }
        let confidence = min(0.99, primary.score / 210.0)
        let note = primary.exactTitle && primary.exactArtist ? "标题、歌手完全匹配" : "按标题与歌手相似度匹配"
        return MetadataSuggestion(
            query: query,
            title: values.merged.title,
            artist: values.merged.artist.isEmpty ? nil : values.merged.artist,
            album: values.merged.album,
            year: values.merged.year,
            coverURL: values.merged.coverURL,
            providerName: names.joined(separator: " + "),
            confidence: confidence,
            note: note
        )
    }

    private static func threshold(for query: MetadataQuery) -> Double {
        let normalizedTitle = normalize(query.title)
        var threshold = 60.0
        if normalizedTitle.count <= 2 { threshold = 150 }
        if normalizedTitle.isEmpty && query.needsTitle { threshold = 80 }
        let coverOnly = query.needsCover
            && !query.needsTitle && !query.needsArtist && !query.needsAlbum && !query.needsYear
        if coverOnly { threshold = max(threshold, 150) }
        return threshold
    }

    private static func usable(_ candidates: [Candidate], query: MetadataQuery) -> [Candidate] {
        // 标题是曲目身份的核心，标题无任何重叠的候选即便歌手、时长吻合也不可信。
        let normalizedTitle = normalize(query.title)
        return candidates.filter { normalizedTitle.isEmpty || $0.titleMatched }
    }

    private static func best(in candidates: [Candidate], threshold: Double) -> Candidate? {
        guard let best = candidates.max(by: { $0.score < $1.score }), best.score >= threshold else {
            return nil
        }
        return best
    }

    private static func compatible(_ candidate: Candidate, _ primary: Candidate) -> Bool {
        guard candidate.titleMatched, primary.titleMatched else { return false }
        let lhs = normalize(candidate.artist)
        let rhs = normalize(primary.artist)
        if lhs.isEmpty || rhs.isEmpty {
            return candidate.exactTitle && primary.exactTitle
        }
        return lhs == rhs || lhs.contains(rhs) || rhs.contains(lhs)
    }

    private func supplementaryMatch(
        for query: MetadataQuery,
        matching primary: Candidate?,
        threshold: Double
    ) async -> Candidate? {
        async let kuwo = searchKuwo(query: query)
        async let kugou = searchKugou(query: query)
        let pool = Self.usable((await kuwo ?? []) + (await kugou ?? []), query: query)
        let candidates = primary.map { value in
            pool.filter { Self.compatible($0, value) }
        } ?? pool
        return Self.best(in: candidates, threshold: threshold)
    }

    private struct Candidate {
        let provider: String
        let title: String
        let artist: String
        let album: String?
        let year: Int?
        let duration: Double?
        let coverURL: URL?
        let neteaseID: String?
        let score: Double
        let exactTitle: Bool
        let exactArtist: Bool
        let titleMatched: Bool
    }

    private func searchNetease(query: MetadataQuery) async -> [Candidate]? {
        let keyword = Self.keyword(for: query)
        guard !keyword.isEmpty,
              let encoded = keyword.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let url = URL(string: "https://api-music.imsyy.com/search?keywords=\(encoded)&limit=20") else {
            return nil
        }
        guard let data = try? await http.data(url.absoluteString),
              let response = try? JSONDecoder().decode(NESearchResponse.self, from: data) else {
            return nil
        }
        return response.result.songs.compactMap { song in
            let title = song.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !title.isEmpty, !Self.isNoise(title, queryTitle: query.title) else { return nil }
            let artist = song.artists.map(\.name).joined(separator: " / ")
            let year = song.album.publishTime.flatMap(Self.year(fromMilliseconds:))
            let duration = song.duration.map { Double($0) / 1000.0 }
            let scored = Self.score(
                candidateTitle: title,
                candidateArtist: artist,
                candidateDuration: duration,
                query: query
            )
            return Candidate(
                provider: "网易云",
                title: title,
                artist: artist,
                album: Self.clean(song.album.name),
                year: year,
                duration: duration,
                coverURL: nil,
                neteaseID: String(song.id),
                score: scored.score,
                exactTitle: scored.exactTitle,
                exactArtist: scored.exactArtist,
                titleMatched: scored.titleMatched
            )
        }
    }

    private func neteaseCoverURL(songID: String) async -> URL? {
        guard let url = URL(string: "https://api-music.imsyy.com/song/detail?ids=\(songID)"),
              let data = try? await http.data(url.absoluteString),
              let response = try? JSONDecoder().decode(NEDetailResponse.self, from: data),
              let pic = response.songs.first?.al.picUrl,
              !pic.isEmpty else { return nil }
        return URL(string: pic)
    }

    private func searchQQ(query: MetadataQuery) async -> [Candidate]? {
        let keyword = Self.keyword(for: query)
        guard !keyword.isEmpty else { return nil }
        let body: [String: Any] = [
            "comm": ["ct": 19, "cv": 1859, "uin": 0],
            "req": [
                "method": "DoSearchForQQMusicDesktop",
                "module": "music.search.SearchCgiService",
                "param": [
                    "num_per_page": 20,
                    "page_num": 1,
                    "query": keyword,
                    "search_type": 0,
                ],
            ],
        ]
        guard let payload = try? JSONSerialization.data(withJSONObject: body),
              let data = try? await http.data(
                "https://u.y.qq.com/cgi-bin/musicu.fcg",
                method: "POST",
                headers: ["Content-Type": "application/json"],
                body: payload
              ),
              let object = try? JSONSerialization.jsonObject(with: data),
              let root = object as? [String: Any],
              let req = root["req"] as? [String: Any],
              let reqData = req["data"] as? [String: Any],
              let bodyObject = reqData["body"] as? [String: Any],
              let songObject = bodyObject["song"] as? [String: Any],
              let list = songObject["list"] as? [[String: Any]] else {
            return nil
        }
        return list.compactMap { item in
            guard let title = Self.clean(item["name"] as? String) ?? Self.clean(item["title"] as? String),
                  !Self.isNoise(title, queryTitle: query.title) else { return nil }
            let singers = (item["singer"] as? [[String: Any]] ?? []).compactMap { $0["name"] as? String }
            let artist = singers.joined(separator: " / ")
            let albumObject = item["album"] as? [String: Any]
            let album = Self.clean(albumObject?["name"] as? String)
            let albumMid = albumObject?["mid"] as? String
            let year = Self.year(fromDateText: item["time_public"] as? String)
            let interval = (item["interval"] as? NSNumber)?.doubleValue
            let cover = albumMid.flatMap { mid -> URL? in
                guard !mid.isEmpty else { return nil }
                return URL(string: "https://y.qq.com/music/photo_new/T002R300x300M000\(mid).jpg")
            }
            let scored = Self.score(
                candidateTitle: title,
                candidateArtist: artist,
                candidateDuration: interval,
                query: query
            )
            return Candidate(
                provider: "QQ音乐",
                title: title,
                artist: artist,
                album: album,
                year: year,
                duration: interval,
                coverURL: cover,
                neteaseID: nil,
                score: scored.score,
                exactTitle: scored.exactTitle,
                exactArtist: scored.exactArtist,
                titleMatched: scored.titleMatched
            )
        }
    }

    private func searchKuwo(query: MetadataQuery) async -> [Candidate]? {
        let keyword = Self.keyword(for: query)
        guard !keyword.isEmpty,
              let songs = try? await KuwoClient().search(keyword: keyword, limit: 20) else {
            return nil
        }
        return songs.compactMap { Self.candidate(from: $0, provider: "酷我", query: query) }
    }

    private func searchKugou(query: MetadataQuery) async -> [Candidate]? {
        let keyword = Self.keyword(for: query)
        guard !keyword.isEmpty,
              let songs = try? await KugouClient().search(keyword: keyword, limit: 20) else {
            return nil
        }
        return songs.compactMap { Self.candidate(from: $0, provider: "酷狗", query: query) }
    }

    private static func candidate(from song: Song, provider: String, query: MetadataQuery) -> Candidate? {
        let title = song.songName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, !isNoise(title, queryTitle: query.title) else { return nil }
        let artist = song.singers
        let duration = song.durationSeconds.map(Double.init)
        let scored = score(
            candidateTitle: title,
            candidateArtist: artist,
            candidateDuration: duration,
            query: query
        )
        return Candidate(
            provider: provider,
            title: title,
            artist: artist,
            album: clean(song.album),
            year: nil,
            duration: duration,
            coverURL: song.coverURL,
            neteaseID: nil,
            score: scored.score,
            exactTitle: scored.exactTitle,
            exactArtist: scored.exactArtist,
            titleMatched: scored.titleMatched
        )
    }

    private static func keyword(for query: MetadataQuery) -> String {
        let title = query.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let artist = query.artist.trimmingCharacters(in: .whitespacesAndNewlines)
        let hasArtist = !artist.isEmpty && artist != "未知歌手"
        if !title.isEmpty, hasArtist { return "\(artist) \(title)" }
        return title.isEmpty ? artist : title
    }

    private static func score(
        candidateTitle: String,
        candidateArtist: String,
        candidateDuration: Double?,
        query: MetadataQuery
    ) -> (score: Double, exactTitle: Bool, exactArtist: Bool, titleMatched: Bool) {
        let title = normalize(query.title)
        let artist = normalize(query.artist)
        let candidateTitleNorm = normalize(candidateTitle)
        let candidateArtistNorm = normalize(candidateArtist)

        var score = 0.0
        var exactTitle = false
        var exactArtist = false
        var titleMatched = false

        if !title.isEmpty || !candidateTitleNorm.isEmpty {
            if candidateTitleNorm == title {
                score += 100
                exactTitle = true
                titleMatched = true
            } else if candidateTitleNorm.contains(title) || title.contains(candidateTitleNorm) {
                score += 50
                titleMatched = true
            }
        }
        if !artist.isEmpty, artist != "未知歌手" {
            if candidateArtistNorm == artist {
                score += 80
                exactArtist = true
            } else if candidateArtistNorm.contains(artist) || artist.contains(candidateArtistNorm) {
                score += 40
            }
        }
        if let expected = query.duration, let actual = candidateDuration, expected > 0, actual > 0 {
            let delta = abs(expected - actual)
            if delta <= 3 { score += 20 }
            else if delta <= 8 { score += 10 }
        }
        if !candidateArtistNorm.isEmpty { score += 5 }
        return (score, exactTitle, exactArtist, titleMatched)
    }

    private static func normalize(_ text: String) -> String {
        let lowered = text.lowercased()
        let scalars = lowered.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }
        return String(String.UnicodeScalarView(scalars))
    }

    private static func isNoise(_ title: String, queryTitle: String) -> Bool {
        let lowered = title.lowercased()
        let query = queryTitle.lowercased()
        for word in ["伴奏", "karaoke", "ktv", "纯音乐", "instrumental"] where lowered.contains(word) && !query.contains(word) {
            return true
        }
        return false
    }

    private static func clean(_ value: String?) -> String? {
        guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
            return nil
        }
        return trimmed
    }

    private static func year(fromMilliseconds value: Int64) -> Int? {
        guard value > 0 else { return nil }
        let date = Date(timeIntervalSince1970: Double(value) / 1000.0)
        let year = Calendar(identifier: .gregorian).component(.year, from: date)
        return (1900...2100).contains(year) ? year : nil
    }

    private static func year(fromDateText text: String?) -> Int? {
        guard let text else { return nil }
        let chars = Array(text)
        guard chars.count >= 4 else { return nil }
        for start in 0...(chars.count - 4) {
            let slice = chars[start...(start + 3)]
            guard slice.allSatisfy(\.isNumber), let year = Int(String(slice)) else { continue }
            if (1900...2100).contains(year) { return year }
        }
        return nil
    }
}

private struct NESearchResponse: Decodable {
    struct Result: Decodable {
        let songs: [Song]
    }
    struct Song: Decodable {
        let id: Int
        let name: String
        let artists: [Artist]
        let album: Album
        let duration: Int?
    }
    struct Artist: Decodable {
        let name: String
    }
    struct Album: Decodable {
        let name: String?
        let publishTime: Int64?
    }
    let result: Result
}

private struct NEDetailResponse: Decodable {
    struct Song: Decodable {
        struct Album: Decodable {
            let picUrl: String?
        }
        let al: Album
    }
    let songs: [Song]
}
