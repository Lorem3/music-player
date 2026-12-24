import Foundation

public enum OnlinePlaylistPlatform: String, CaseIterable, Codable, Identifiable, Sendable {
    case netease
    case qq
    case kuwo
    case kugou
    case qishui

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .netease: return "网易云音乐"
        case .qq: return "QQ 音乐"
        case .kuwo: return "酷我音乐"
        case .kugou: return "酷狗音乐"
        case .qishui: return "汽水音乐"
        }
    }

    public var shortName: String {
        switch self {
        case .netease: return "网易云"
        case .qq: return "QQ"
        case .kuwo: return "酷我"
        case .kugou: return "酷狗"
        case .qishui: return "汽水"
        }
    }

    public var source: MusicSource? {
        switch self {
        case .netease: return .netease
        case .qq: return nil
        case .kuwo: return .kuwo
        case .kugou: return .kugou
        case .qishui: return .qishui
        }
    }

    public var symbol: String {
        switch self {
        case .netease: return "cloud.fill"
        case .qq: return "chart.bar.fill"
        case .kuwo: return "flame.fill"
        case .kugou: return "crown.fill"
        case .qishui: return "drop.fill"
        }
    }
}

public struct OnlinePlaylist: Identifiable, Hashable, Codable, Sendable {
    public let platform: OnlinePlaylistPlatform
    public let remoteID: String
    public let name: String
    public let coverURL: URL?
    public let trackCount: Int
    public let playCount: Int?
    public let creator: String
    public let intro: String
    public let tags: [String]

    public var id: String { "\(platform.rawValue):\(remoteID)" }

    public init(
        platform: OnlinePlaylistPlatform,
        remoteID: String,
        name: String,
        coverURL: URL?,
        trackCount: Int = 0,
        playCount: Int? = nil,
        creator: String = "",
        intro: String = "",
        tags: [String] = []
    ) {
        self.platform = platform
        self.remoteID = remoteID
        self.name = name
        self.coverURL = coverURL
        self.trackCount = trackCount
        self.playCount = playCount
        self.creator = creator
        self.intro = intro
        self.tags = tags
    }
}

public struct OnlinePlaylistSearchOutcome: Sendable {
    public var playlists: [OnlinePlaylist]
    public var failures: [OnlinePlaylistPlatform: String]

    public init(playlists: [OnlinePlaylist], failures: [OnlinePlaylistPlatform: String] = [:]) {
        self.playlists = playlists
        self.failures = failures
    }
}

public enum OnlinePlaylistService {
    /// 支持关键词搜索公开歌单的平台；QQ 与汽水暂无公开搜索接口。
    public static let searchablePlatforms: [OnlinePlaylistPlatform] = [.netease, .kuwo, .kugou]

    public static func search(
        keyword: String,
        platforms: [OnlinePlaylistPlatform] = searchablePlatforms,
        limitPerPlatform: Int = 12
    ) async -> OnlinePlaylistSearchOutcome {
        let query = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return OnlinePlaylistSearchOutcome(playlists: []) }
        let limit = max(1, min(limitPerPlatform, 30))

        var results: [OnlinePlaylistPlatform: [OnlinePlaylist]] = [:]
        var failures: [OnlinePlaylistPlatform: String] = [:]
        await withTaskGroup(of: (OnlinePlaylistPlatform, Result<[OnlinePlaylist], Error>).self) { group in
            for platform in platforms {
                group.addTask {
                    do {
                        let list = try await searchPlaylists(platform, keyword: query, limit: limit)
                        return (platform, .success(list))
                    } catch {
                        return (platform, .failure(error))
                    }
                }
            }
            for await (platform, result) in group {
                switch result {
                case .success(let list): results[platform] = list
                case .failure(let error): failures[platform] = error.localizedDescription
                }
            }
        }

        var seen = Set<String>()
        var merged: [OnlinePlaylist] = []
        for platform in platforms {
            for playlist in results[platform] ?? [] where seen.insert(playlist.id).inserted {
                merged.append(playlist)
            }
        }
        return OnlinePlaylistSearchOutcome(playlists: merged, failures: failures)
    }

    private static func searchPlaylists(
        _ platform: OnlinePlaylistPlatform,
        keyword: String,
        limit: Int
    ) async throws -> [OnlinePlaylist] {
        switch platform {
        case .netease: return try await neteasePlaylistSearch(keyword: keyword, limit: limit)
        case .kuwo: return try await kuwoPlaylistSearch(keyword: keyword, limit: limit)
        case .kugou: return try await kugouPlaylistSearch(keyword: keyword, limit: limit)
        case .qq: throw MusicError.parseFailed("QQ 音乐暂不支持歌单关键词搜索，可在热门列表中浏览")
        case .qishui: throw MusicError.parseFailed("汽水音乐暂不支持歌单搜索，仅提供榜单歌单")
        }
    }

    private static func neteasePlaylistSearch(keyword: String, limit: Int) async throws -> [OnlinePlaylist] {
        var components = URLComponents(string: "https://music.163.com/api/search/get/web")!
        components.queryItems = [
            URLQueryItem(name: "s", value: keyword),
            URLQueryItem(name: "type", value: "1000"),
            URLQueryItem(name: "offset", value: "0"),
            URLQueryItem(name: "total", value: "true"),
            URLQueryItem(name: "limit", value: String(limit)),
        ]
        guard let url = components.url else { throw MusicError.badURL("网易云歌单搜索") }
        let json = try await HTTPClient.shared.json(url.absoluteString, headers: ["Referer": "https://music.163.com/"])
        let items = ((json["result"] as? [String: Any])?["playlists"] as? [[String: Any]] ?? [])
        return items.compactMap { item in
            guard let id = stringValue(item["id"]), !id.isEmpty else { return nil }
            let name = TextUtils.decodeHTMLEntities(stringValue(item["name"]) ?? "")
            guard !name.isEmpty else { return nil }
            let creator = (item["creator"] as? [String: Any]).flatMap { stringValue($0["nickname"]) } ?? ""
            return OnlinePlaylist(
                platform: .netease,
                remoteID: id,
                name: name,
                coverURL: httpsURL(item["coverImgUrl"] as? String),
                trackCount: intValue(item["trackCount"]) ?? 0,
                playCount: intValue(item["playCount"]),
                creator: creator,
                intro: stringValue(item["description"]) ?? ""
            )
        }
    }

    private static func kugouPlaylistSearch(keyword: String, limit: Int) async throws -> [OnlinePlaylist] {
        var components = URLComponents(string: "https://msearch.kugou.com/api/v3/search/special")!
        components.queryItems = [
            URLQueryItem(name: "format", value: "json"),
            URLQueryItem(name: "keyword", value: keyword),
            URLQueryItem(name: "page", value: "1"),
            URLQueryItem(name: "pagesize", value: String(limit)),
        ]
        guard let url = components.url else { throw MusicError.badURL("酷狗歌单搜索") }
        let json = try await HTTPClient.shared.json(url.absoluteString, headers: ["Referer": "https://m.kugou.com/"])
        let items = (json["data"] as? [String: Any])?["info"] as? [[String: Any]] ?? []
        return items.compactMap { item in
            guard let id = stringValue(item["specialid"]), !id.isEmpty else { return nil }
            let name = TextUtils.decodeHTMLEntities(stringValue(item["specialname"]) ?? "")
            guard !name.isEmpty else { return nil }
            let cover = (item["imgurl"] as? String)?
                .replacingOccurrences(of: "{size}", with: "400")
            return OnlinePlaylist(
                platform: .kugou,
                remoteID: id,
                name: name,
                coverURL: httpsURL(cover),
                trackCount: intValue(item["songcount"]) ?? 0,
                playCount: intValue(item["playcount"]),
                creator: stringValue(item["nickname"]) ?? "",
                intro: stringValue(item["intro"]) ?? ""
            )
        }
    }

    public static func featured(_ platform: OnlinePlaylistPlatform, limit: Int = 30) async throws -> [OnlinePlaylist] {
        switch platform {
        case .netease:
            return try await neteaseFeatured(limit: limit)
        case .qq:
            return try await qqFeatured(limit: limit)
        case .kuwo:
            return try await kuwoFeatured(limit: limit)
        case .kugou:
            return try await kugouFeatured(limit: limit)
        case .qishui:
            return qishuiFeatured()
        }
    }

    public static func songs(for playlist: OnlinePlaylist, maxSongs: Int = 1000) async throws -> [Song] {
        switch playlist.platform {
        case .netease:
            return try await NeteaseClient().playlist(id: playlist.remoteID, maxSongs: maxSongs)
        case .kugou:
            return try await KugouClient().playlist(id: playlist.remoteID, maxSongs: maxSongs)
        case .kuwo:
            return try await KuwoClient().playlist(id: playlist.remoteID, maxSongs: maxSongs)
        case .qishui:
            return try await qishuiSongs(chartID: playlist.remoteID, maxSongs: maxSongs)
        case .qq:
            throw MusicError.parseFailed("QQ 歌单需要在所选音乐源中逐首匹配后才能播放")
        }
    }

    public static func qqPlaylistInfo(_ playlist: OnlinePlaylist, maxSongs: Int = 1000) async throws -> QQPlaylistInfo {
        try await QQPlaylistService.fetch(
            urlString: "https://y.qq.com/n/ryqq/playlist/\(playlist.remoteID)",
            maxSongs: maxSongs
        )
    }

    private static func neteaseFeatured(limit: Int) async throws -> [OnlinePlaylist] {
        let capped = max(1, min(limit, 60))
        let url = "https://music.163.com/api/personalized/playlist?limit=\(capped)"
        let json = try await HTTPClient.shared.json(url, headers: ["Referer": "https://music.163.com/"])
        let items = json["result"] as? [[String: Any]] ?? []
        return items.compactMap { item in
            guard let id = stringValue(item["id"]), !id.isEmpty else { return nil }
            let name = TextUtils.decodeHTMLEntities(stringValue(item["name"]) ?? "")
            guard !name.isEmpty else { return nil }
            return OnlinePlaylist(
                platform: .netease,
                remoteID: id,
                name: name,
                coverURL: httpsURL(item["picUrl"] as? String),
                trackCount: intValue(item["trackCount"]) ?? 0,
                playCount: intValue(item["playCount"]),
                creator: "网易云音乐",
                intro: stringValue(item["copywriter"]) ?? ""
            )
        }
    }

    private static func qqFeatured(limit: Int) async throws -> [OnlinePlaylist] {
        let capped = max(1, min(limit, 60))
        var components = URLComponents(string: "https://c.y.qq.com/splcloud/fcgi-bin/fcg_get_diss_by_tag.fcg")!
        components.queryItems = [
            URLQueryItem(name: "picmid", value: "1"),
            URLQueryItem(name: "rnd", value: "0.1"),
            URLQueryItem(name: "g_tk", value: "5381"),
            URLQueryItem(name: "loginUin", value: "0"),
            URLQueryItem(name: "hostUin", value: "0"),
            URLQueryItem(name: "format", value: "json"),
            URLQueryItem(name: "inCharset", value: "utf8"),
            URLQueryItem(name: "outCharset", value: "utf-8"),
            URLQueryItem(name: "notice", value: "0"),
            URLQueryItem(name: "platform", value: "yqq.json"),
            URLQueryItem(name: "needNewCode", value: "0"),
            URLQueryItem(name: "categoryId", value: "10000000"),
            URLQueryItem(name: "sortId", value: "5"),
            URLQueryItem(name: "sin", value: "0"),
            URLQueryItem(name: "ein", value: String(capped - 1)),
        ]
        guard let url = components.url else { throw MusicError.badURL("QQ 歌单目录") }
        let json = try await HTTPClient.shared.json(url.absoluteString, headers: ["Referer": "https://y.qq.com/"])
        let items = ((json["data"] as? [String: Any])?["list"] as? [[String: Any]] ?? [])
            .sorted { (intValue($0["listennum"]) ?? 0) > (intValue($1["listennum"]) ?? 0) }
        return items.compactMap { item in
            guard let id = stringValue(item["dissid"]), !id.isEmpty else { return nil }
            let name = TextUtils.decodeHTMLEntities(stringValue(item["dissname"]) ?? "")
            guard !name.isEmpty else { return nil }
            let creator = (item["creator"] as? [String: Any]).flatMap { stringValue($0["name"]) } ?? ""
            return OnlinePlaylist(
                platform: .qq,
                remoteID: id,
                name: name,
                coverURL: httpsURL(item["imgurl"] as? String),
                trackCount: intValue(item["song_count"]) ?? intValue(item["songnum"]) ?? 0,
                playCount: intValue(item["listennum"]),
                creator: creator,
                intro: stringValue(item["introduction"]) ?? ""
            )
        }
    }

    private static func kuwoFeatured(limit: Int) async throws -> [OnlinePlaylist] {
        let keywords = ["热歌", "经典老歌", "粤语", "纯音乐"]
        let perKeyword = max(10, min(limit, 20))
        let batches = await withTaskGroup(of: [OnlinePlaylist].self) { group in
            for keyword in keywords {
                group.addTask {
                    (try? await kuwoPlaylistSearch(keyword: keyword, limit: perKeyword)) ?? []
                }
            }
            var result: [OnlinePlaylist] = []
            for await batch in group {
                result.append(contentsOf: batch)
            }
            return result
        }

        let genericNames = Set(keywords)
        var seenIDs = Set<String>()
        var seenNames = Set<String>()
        var playlists: [OnlinePlaylist] = []
        for playlist in batches.sorted(by: { ($0.playCount ?? 0) > ($1.playCount ?? 0) }) {
            guard !genericNames.contains(playlist.name) else { continue }
            guard seenIDs.insert(playlist.remoteID).inserted else { continue }
            guard seenNames.insert(playlist.name).inserted else { continue }
            playlists.append(playlist)
            if playlists.count >= limit { break }
        }
        guard !playlists.isEmpty else {
            throw MusicError.parseFailed("酷我歌单目录暂时没有返回结果")
        }
        return playlists
    }

    private static func kuwoPlaylistSearch(keyword: String, limit: Int) async throws -> [OnlinePlaylist] {
        let encoded = keyword.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? keyword
        let url = "https://search.kuwo.cn/r.s?all=\(encoded)&ft=playlist&pn=0&rn=\(limit)&rformat=json&encoding=utf8&itemset=web_2013&client=kt"
        let text = try await HTTPClient.shared.text(url, headers: ["Referer": "https://www.kuwo.cn/"])
        let value = try LooseJSONParser.parse(text)
        return value["abslist"]?.arrayValue.compactMap { item in
            guard item["DC_TARGETTYPE"]?.stringValue == "songlist",
                  let id = item["playlistid"]?.stringValue ?? item["DC_TARGETID"]?.stringValue,
                  !id.isEmpty else { return nil }
            let name = TextUtils.decodeHTMLEntities(item["name"]?.stringValue ?? "")
            guard !name.isEmpty else { return nil }
            let rawIntro = item["intro"]?.stringValue ?? ""
            let intro = rawIntro
                .components(separatedBy: "\\").first?
                .replacingOccurrences(of: "\n", with: " ")
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let tags = (item["tags"]?.stringValue ?? "")
                .split(separator: ";")
                .map { String($0).trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
            return OnlinePlaylist(
                platform: .kuwo,
                remoteID: id,
                name: name,
                coverURL: httpsURL(item["pic"]?.stringValue ?? item["hts_pic"]?.stringValue),
                trackCount: item["songnum"]?.intValue ?? 0,
                playCount: item["playcnt"]?.intValue,
                creator: item["nickname"]?.stringValue ?? "",
                intro: intro,
                tags: tags
            )
        } ?? []
    }

    private static func kugouFeatured(limit: Int) async throws -> [OnlinePlaylist] {
        let json = try await HTTPClient.shared.json(
            "https://m.kugou.com/plist/index&json=true",
            headers: ["Referer": "https://m.kugou.com/"]
        )
        guard let plist = json["plist"] as? [String: Any],
              let list = plist["list"] as? [String: Any],
              let items = list["info"] as? [[String: Any]] else {
            throw MusicError.parseFailed("酷狗歌单目录暂时没有返回结果")
        }
        return items.prefix(max(1, min(limit, 60))).compactMap { item in
            guard let id = stringValue(item["specialid"]), !id.isEmpty else { return nil }
            let name = TextUtils.decodeHTMLEntities(stringValue(item["specialname"]) ?? "")
            guard !name.isEmpty else { return nil }
            let cover = (item["imgurl"] as? String)?
                .replacingOccurrences(of: "{size}", with: "400")
            return OnlinePlaylist(
                platform: .kugou,
                remoteID: id,
                name: name,
                coverURL: httpsURL(cover),
                trackCount: intValue(item["songcount"]) ?? 0,
                playCount: intValue(item["playcount"]),
                creator: stringValue(item["username"]) ?? "",
                intro: stringValue(item["intro"]) ?? ""
            )
        }
    }

    private static func qishuiFeatured() -> [OnlinePlaylist] {
        [
            OnlinePlaylist(
                platform: .qishui,
                remoteID: "7036274230471712007",
                name: "汽水热歌榜",
                coverURL: nil,
                creator: "汽水音乐",
                intro: "汽水每周热度最高的歌曲"
            ),
            OnlinePlaylist(
                platform: .qishui,
                remoteID: "7060812597884869927",
                name: "汽水新歌榜",
                coverURL: nil,
                creator: "汽水音乐",
                intro: "汽水近期热门新歌"
            ),
            OnlinePlaylist(
                platform: .qishui,
                remoteID: "7061475546400005410",
                name: "汽水欧美榜",
                coverURL: nil,
                creator: "汽水音乐",
                intro: "汽水热门外文歌曲"
            ),
        ]
    }

    private static func qishuiSongs(chartID: String, maxSongs: Int) async throws -> [Song] {
        var songs: [Song] = []
        var page = 1
        let client = QishuiClient()
        while songs.count < maxSongs, page <= 4 {
            let batch = try await client.chart(chartID: chartID, page: page, limit: 50)
            if batch.isEmpty { break }
            songs.append(contentsOf: batch)
            page += 1
        }
        return Array(songs.prefix(maxSongs))
    }

    private static func stringValue(_ value: Any?) -> String? {
        if let text = value as? String { return text }
        if let number = value as? NSNumber { return number.stringValue }
        return nil
    }

    private static func intValue(_ value: Any?) -> Int? {
        if let number = value as? NSNumber { return number.intValue }
        if let text = value as? String { return Int(text) }
        return nil
    }

    private static func httpsURL(_ raw: String?) -> URL? {
        guard let raw, !raw.isEmpty else { return nil }
        let normalized = raw.replacingOccurrences(of: "http://", with: "https://")
        return URL(string: normalized)
    }
}