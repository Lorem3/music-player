import Foundation

public struct InternetRadioGenre: Identifiable, Hashable, Sendable {
    public let id: String
    public let title: String
    public let subtitle: String
    public let queryTags: [String]
    public let symbol: String
    public let colors: [UInt32]

    public init(
        id: String,
        title: String,
        subtitle: String,
        queryTags: [String],
        symbol: String,
        colors: [UInt32]
    ) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.queryTags = queryTags
        self.symbol = symbol
        self.colors = colors
    }

    private init(_ id: String, _ title: String, _ symbol: String, _ tags: [String]) {
        self.init(id: id, title: title, subtitle: "", queryTags: tags, symbol: symbol, colors: [])
    }

    public static let categories: [InternetRadioGenre] = [
        .init("news", "新闻时事", "newspaper", ["news", "news talk", "news and talk", "current affairs", "politics", "noticias", "actualidad", "nachrichten", "新闻", "时事"]),
        .init("talk", "谈话访谈", "mic", ["talk", "talk radio", "news talk", "news and talk", "interview", "speech", "podcast", "public affairs", "访谈", "谈话"]),
        .init("sports", "体育赛事", "sportscourt", ["sports", "sport", "sports talk", "football", "soccer", "cricket", "deportes", "体育"]),
        .init("traffic", "交通出行", "car", ["traffic", "traffic radio", "travel", "交通", "交通广播"]),
        .init("culture", "文化教育", "book", ["culture", "cultural", "education", "educational", "science", "public radio", "文化", "教育"]),
        .init("stories", "故事与有声书", "books.vertical", ["audiobook", "audiobooks", "storytelling", "story", "old time radio", "radio drama", "hörspiel", "有声书", "故事", "广播剧"]),
        .init("entertainment", "娱乐综艺", "popcorn", ["entertainment", "comedy", "humor", "variety", "娱乐", "综艺"]),
        .init("life", "生活健康", "leaf", ["lifestyle", "health", "wellness", "food", "cooking", "生活", "健康"]),
        .init("community", "社区校园", "person.3", ["community", "community radio", "local", "college", "university", "campus", "student", "社区", "校园"]),
        .init("kids", "亲子儿童", "balloon", ["children", "children's music", "kids", "family", "儿童", "亲子"]),
        .init("religion", "宗教信仰", "sparkles", ["religion", "religious", "christian", "christian music", "catholic", "gospel", "islam", "quran", "spiritual", "sermon", "宗教"]),
        .init("weather", "天气资讯", "cloud.sun", ["weather", "noaa", "天气"]),
    ]

    public static let musicGenres: [InternetRadioGenre] = [
        .init("pop", "流行金曲", "music.mic", ["pop", "pop music", "top 40", "top40", "adult contemporary", "流行"]),
        .init("chinese", "华语流行", "globe.asia.australia", ["chinese pop", "c-pop", "cpop", "cantopop", "mandopop", "华语", "粤语", "中文歌曲"]),
        .init("rock", "摇滚现场", "bolt", ["rock", "rock music", "classic rock", "alternative rock", "hard rock", "indie rock", "punk", "metal", "摇滚"]),
        .init("electronic", "电子律动", "waveform.path.ecg", ["electronic", "electronica", "dance", "edm", "house", "techno", "trance", "dubstep", "电子"]),
        .init("hiphop", "嘻哈节奏", "mic", ["hip-hop", "hip hop", "hiphop", "rap", "r&b", "rnb", "soul", "funk", "嘻哈"]),
        .init("jazz", "爵士夜色", "music.quarternote.3", ["jazz", "smooth jazz", "blues", "swing", "bossa nova", "爵士", "蓝调"]),
        .init("classical", "古典乐章", "pianokeys", ["classical", "classical music", "opera", "baroque", "orchestral", "piano", "古典"]),
        .init("chillout", "舒缓氛围", "moon.stars", ["chillout", "chill", "ambient", "lofi", "lo-fi", "lounge", "easy listening", "relax", "new age", "轻音乐"]),
        .init("country", "乡村音乐", "guitars", ["country", "country music", "classic country", "bluegrass", "americana", "乡村"]),
        .init("folk", "民谣与独立", "music.note", ["folk", "folk music", "indie", "alternative", "singer-songwriter", "民谣", "独立音乐"]),
        .init("oldies", "怀旧年代", "clock.arrow.circlepath", ["oldies", "retro", "classic hits", "60s", "70s", "80s", "90s", "00s", "怀旧"]),
        .init("world", "世界音乐", "globe", ["world", "world music", "latin", "salsa", "reggae", "afrobeats", "bollywood", "k-pop", "j-pop", "民族音乐"]),
        .init("soundtrack", "原声与配乐", "film", ["soundtrack", "film music", "video game music", "anime", "instrumental", "原声", "配乐"]),
    ]

    public static let music = InternetRadioGenre(
        "music", "音乐", "music.note.list",
        ["music", "musica", "musik", "musique", "音乐", "gospel", "christian music", "children's music"]
            + musicGenres.flatMap(\.queryTags)
    )
    public static let all = [music] + categories + musicGenres
}

public struct InternetRadioStation: Identifiable, Hashable, Codable, Sendable {
    public struct Coordinates: Hashable, Codable, Sendable {
        public let latitude: Double
        public let longitude: Double

        public init?(latitude: Double, longitude: Double) {
            guard (-90...90).contains(latitude), (-180...180).contains(longitude),
                  latitude != 0 || longitude != 0 else { return nil }
            self.latitude = latitude
            self.longitude = longitude
        }
    }

    public let id: String
    public let name: String
    public let streamURL: URL
    public let homepageURL: URL?
    public let faviconURL: URL?
    public let country: String
    public let countryCode: String
    public let state: String
    public let language: String
    public let tags: [String]
    public let codec: String
    public let bitrate: Int
    public let votes: Int
    public let clickCount: Int
    public let isHLS: Bool
    public let coordinates: Coordinates?

    public init(
        id: String,
        name: String,
        streamURL: URL,
        homepageURL: URL? = nil,
        faviconURL: URL? = nil,
        country: String = "",
        countryCode: String = "",
        state: String = "",
        language: String = "",
        tags: [String] = [],
        codec: String = "",
        bitrate: Int = 0,
        votes: Int = 0,
        clickCount: Int = 0,
        isHLS: Bool = false,
        coordinates: Coordinates? = nil
    ) {
        self.id = id
        self.name = name
        self.streamURL = streamURL
        self.homepageURL = homepageURL
        self.faviconURL = faviconURL
        self.country = country
        self.countryCode = countryCode
        self.state = state
        self.language = language
        self.tags = tags
        self.codec = codec
        self.bitrate = bitrate
        self.votes = votes
        self.clickCount = clickCount
        self.isHLS = isHLS
        self.coordinates = coordinates
    }

    public var countryLabel: String {
        if countryCode.count == 2,
           let localized = Locale(identifier: "zh_CN").localizedString(forRegionCode: countryCode),
           !localized.isEmpty {
            return localized
        }
        return country
    }

    public var flag: String {
        guard countryCode.count == 2 else { return "🌐" }
        let base: UInt32 = 127397
        var scalars = String.UnicodeScalarView()
        for scalar in countryCode.uppercased().unicodeScalars {
            guard let flagScalar = UnicodeScalar(base + scalar.value) else { return "🌐" }
            scalars.append(flagScalar)
        }
        return String(scalars)
    }

    public var qualityLabel: String {
        var parts: [String] = []
        if isHLS { parts.append("HLS") }
        let normalizedCodec = codec.uppercased()
        if !normalizedCodec.isEmpty, normalizedCodec != "UNKNOWN", normalizedCodec != "HLS" {
            parts.append(normalizedCodec)
        }
        if bitrate > 0 {
            parts.append("\(bitrate) kbps")
        }
        return parts.joined(separator: " · ")
    }

    public var detailLine: String {
        let parts = [countryLabel, state, qualityLabel].filter { !$0.isEmpty }
        return parts.isEmpty ? "网络电台 · 直播" : parts.joined(separator: " · ")
    }

    public var tagline: String {
        tags
            .filter { !$0.isEmpty && $0.lowercased() != "music" }
            .prefix(3)
            .joined(separator: " · ")
    }
}

public enum RadioBrowserService {
    private static let mirrors = [
        "https://all.api.radio-browser.info",
        "https://de1.api.radio-browser.info",
        "https://at1.api.radio-browser.info",
    ]

    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 12
        config.timeoutIntervalForResource = 35
        return URLSession(configuration: config)
    }()

    public static func stations(for genre: InternetRadioGenre, limit: Int = 24) async throws -> [InternetRadioStation] {
        guard limit > 0 else { return [] }
        return Array(try await catalog().matching(genre: genre).prefix(limit))
    }

    public static func catalog() async throws -> InternetRadioCatalog {
        var lastError: Error?
        for mirror in mirrors {
            try Task.checkCancellation()
            do {
                return try await paginatedCatalog { offset, limit in
                    let path = "/json/stations/search?hidebroken=true&order=votes&reverse=true&offset=\(offset)&limit=\(limit)"
                    guard let url = URL(string: mirror + path) else {
                        throw MusicError.badURL(mirror)
                    }
                    var request = URLRequest(url: url)
                    request.setValue("MusicDownloaderMac/1.0", forHTTPHeaderField: "User-Agent")
                    let (data, response) = try await session.data(for: request)
                    guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                        throw MusicError.invalidResponse("网络电台目录响应异常")
                    }
                    return data
                }
            } catch {
                lastError = error
            }
        }
        try Task.checkCancellation()
        throw lastError ?? MusicError.parseFailed("网络电台目录暂无可用结果")
    }

    static func paginatedCatalog(
        pageSize: Int = 5_000,
        fetchPage: @escaping @Sendable (Int, Int) async throws -> Data
    ) async throws -> InternetRadioCatalog {
        let parallelPages = 3
        var offset = 0
        var seen = Set<String>()
        var stations: [InternetRadioStation] = []

        while true {
            try Task.checkCancellation()
            let pages = try await withThrowingTaskGroup(of: (Int, Page).self) { group in
                for index in 0..<parallelPages {
                    let start = offset + index * pageSize
                    group.addTask {
                        (start, try await parsePage(fetchPage(start, pageSize)))
                    }
                }
                var results: [(Int, Page)] = []
                for try await result in group { results.append(result) }
                return results.sorted { $0.0 < $1.0 }
            }
            for (_, page) in pages {
                stations.append(contentsOf: page.stations.filter { seen.insert($0.id).inserted })
                if page.rowCount < pageSize {
                    guard !stations.isEmpty else {
                        throw MusicError.parseFailed("网络电台目录暂无可用结果")
                    }
                    return InternetRadioCatalog(stations: stations)
                }
            }
            offset += parallelPages * pageSize
        }
    }

    private struct Page: Sendable {
        let rowCount: Int
        let stations: [InternetRadioStation]
    }

    private static func parsePage(_ data: Data) throws -> Page {
        guard let items = try JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
            throw MusicError.parseFailed("网络电台目录响应异常")
        }
        return Page(rowCount: items.count, stations: items.compactMap(makeStation))
    }

    private static func makeStation(_ item: [String: Any]) -> InternetRadioStation? {
        let name = cleanName(string(item["name"]))
        guard !name.isEmpty else { return nil }
        guard let streamURL = url(from: item["url_resolved"]) ?? url(from: item["url"]) else {
            return nil
        }

        let hls = integer(item["hls"]) == 1
        let path = streamURL.path.lowercased()
        let codec = string(item["codec"]).uppercased()
        let isHLS = hls || path.hasSuffix(".m3u8")
        let supportedCodec = ["MP3", "AAC", "AAC+"].contains(codec)
        guard isHLS || supportedCodec else { return nil }
        if !isHLS, path.hasSuffix(".ogg") || path.hasSuffix(".flac") || path.hasSuffix(".opus") { return nil }
        if item["lastcheckok"] != nil, integer(item["lastcheckok"]) == 0 { return nil }

        let countryCode = string(item["countrycode"]).uppercased()
        let tags = string(item["tags"])
            .components(separatedBy: ",")
            .map { TextUtils.decodeHTMLEntities($0.trimmingCharacters(in: .whitespaces)) }
            .filter { !$0.isEmpty }
        let stationID = string(item["stationuuid"])
        let coordinates: InternetRadioStation.Coordinates?
        if let latitude = Double(string(item["geo_lat"])), let longitude = Double(string(item["geo_long"])) {
            coordinates = .init(latitude: latitude, longitude: longitude)
        } else {
            coordinates = nil
        }
        return InternetRadioStation(
            id: stationID.isEmpty ? streamURL.absoluteString : stationID,
            name: name,
            streamURL: streamURL,
            homepageURL: url(from: item["homepage"]),
            faviconURL: url(from: item["favicon"]),
            country: TextUtils.decodeHTMLEntities(string(item["country"])),
            countryCode: countryCode,
            state: TextUtils.decodeHTMLEntities(string(item["state"])).trimmingCharacters(in: .whitespacesAndNewlines),
            language: string(item["language"]),
            tags: tags,
            codec: codec,
            bitrate: integer(item["bitrate"]),
            votes: integer(item["votes"]),
            clickCount: integer(item["clickcount"]),
            isHLS: isHLS,
            coordinates: coordinates
        )
    }

    private static func cleanName(_ raw: String) -> String {
        var name = TextUtils.decodeHTMLEntities(raw)
        name = name.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
        name = name.replacingOccurrences(of: "^\\s*#+\\s*", with: "", options: .regularExpression)
        name = name.replacingOccurrences(
            of: "\\s*\\|\\s*(?:MP3|AAC\\+?|OGG|OPUS|FLAC|HLS)\\s*$",
            with: "",
            options: [.regularExpression, .caseInsensitive]
        )
        return name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func url(from value: Any?) -> URL? {
        let text = string(value)
        guard let url = URL(string: text),
              let scheme = url.scheme?.lowercased(),
              ["http", "https"].contains(scheme),
              let host = url.host, !host.isEmpty else { return nil }
        return url
    }

    private static func string(_ value: Any?) -> String {
        if let text = value as? String { return text }
        if let number = value as? NSNumber { return number.stringValue }
        return ""
    }

    private static func integer(_ value: Any?) -> Int {
        if let number = value as? NSNumber { return number.intValue }
        if let text = value as? String { return Int(text) ?? 0 }
        return 0
    }
}
