import Foundation

public struct ChartStation: Identifiable, Hashable, Sendable {
    public enum Origin: Hashable, Sendable {
        case kuwoBang(Int)
        case kugouRank(Int)
        case neteasePlaylist(String)
        case audiusTrending(String?)
        case qqTopList(Int)
        case qishuiChart(String)
        case appleMusic(String)
        case spotify(String)
    }

    public let id: String
    public let title: String
    public let subtitle: String
    public let origin: Origin

    public init(id: String, title: String, subtitle: String, origin: Origin) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.origin = origin
    }

    public static let all: [ChartStation] = [
        ChartStation(id: "kuwo-hot", title: "酷我热歌榜", subtitle: "每日更新的热门单曲", origin: .kuwoBang(93)),
        ChartStation(id: "kuwo-new", title: "酷我新歌榜", subtitle: "最近上架的新歌", origin: .kuwoBang(16)),
        ChartStation(id: "kuwo-rising", title: "酷我飙升榜", subtitle: "热度蹿升的潜力曲目", origin: .kuwoBang(17)),
        ChartStation(id: "netease-hot", title: "网易云热歌榜", subtitle: "云村正在循环的歌", origin: .neteasePlaylist("3778678")),
        ChartStation(id: "netease-rising", title: "网易云飙升榜", subtitle: "本周热度上升最快", origin: .neteasePlaylist("19723756")),
        ChartStation(id: "kugou-top500", title: "酷狗 TOP500", subtitle: "酷狗总榜精选", origin: .kugouRank(8888)),
        ChartStation(id: "qq-hot", title: "QQ 热歌榜", subtitle: "QQ 音乐每日热歌", origin: .qqTopList(26)),
        ChartStation(id: "qq-new", title: "QQ 新歌榜", subtitle: "QQ 音乐近期新歌", origin: .qqTopList(27)),
        ChartStation(id: "qq-rising", title: "QQ 飙升榜", subtitle: "QQ 音乐热度蹿升", origin: .qqTopList(62)),
        ChartStation(id: "apple-us", title: "Apple Music 美区热歌", subtitle: "美国区热播 Top 100 · 自动匹配可播放音源", origin: .appleMusic("us")),
        ChartStation(id: "spotify-global", title: "Spotify 全球热歌", subtitle: "全球 Top 50 · 自动匹配可播放音源", origin: .spotify("37i9dQZEVXbMDoHDwVN2tF")),
        ChartStation(id: "spotify-us", title: "Spotify 美区热歌", subtitle: "美国区 Top 50 · 自动匹配可播放音源", origin: .spotify("37i9dQZEVXbLRQDuF5jeBp")),
        ChartStation(id: "spotify-uk", title: "Spotify 英区热歌", subtitle: "英国区 Top 50 · 自动匹配可播放音源", origin: .spotify("37i9dQZEVXbLnolsZ8PSNw")),
        ChartStation(id: "spotify-jp", title: "Spotify 日区热歌", subtitle: "日本区 Top 50 · 自动匹配可播放音源", origin: .spotify("37i9dQZEVXbKXQ4mDTEBXq")),
        ChartStation(id: "qishui-hot", title: "汽水热歌榜", subtitle: "汽水每周热度最高", origin: .qishuiChart("7036274230471712007")),
        ChartStation(id: "qishui-new", title: "汽水新歌榜", subtitle: "汽水近期热门新歌", origin: .qishuiChart("7060812597884869927")),
        ChartStation(id: "qishui-global", title: "汽水欧美榜", subtitle: "汽水热门外文歌曲", origin: .qishuiChart("7061475546400005410")),
        ChartStation(id: "audius-trending", title: "Audius 趋势榜", subtitle: "独立音乐人的本周热门", origin: .audiusTrending(nil)),
    ]
}

public enum RadioService {
    public static func chartSongs(
        _ chart: ChartStation,
        page: Int,
        limit: Int,
        sources: [MusicSource] = [.kuwo, .kugou, .netease],
        shuffle: Bool = true,
        forceRefresh: Bool = false
    ) async throws -> [Song] {
        let songs: [Song]
        let matchSources = sources
        switch chart.origin {
        case .kuwoBang(let id):
            songs = try await KuwoClient().bang(id: id, page: page, limit: limit)
        case .kugouRank(let id):
            songs = try await KugouClient().rank(id: id, page: page, limit: limit)
        case .neteasePlaylist(let id):
            let all = try await NeteaseClient().playlist(id: id, maxSongs: max(limit, page * limit))
            let start = max(0, min(all.count, (page - 1) * limit))
            songs = Array(all.dropFirst(start).prefix(limit))
        case .qqTopList(let id):
            songs = try await QQChartService.songs(
                topID: id,
                page: page,
                limit: limit,
                sources: matchSources
            )
        case .appleMusic(let storefront):
            songs = try await AppleMusicChartService.songs(
                storefront: storefront,
                page: page,
                limit: limit,
                sources: matchSources,
                forceRefresh: forceRefresh
            )
        case .spotify(let playlistID):
            songs = try await SpotifyChartService.songs(
                playlistID: playlistID,
                page: page,
                limit: limit,
                sources: matchSources
            )
        case .qishuiChart(let id):
            let all = try await QishuiClient().chart(chartID: id, page: 1, limit: 500)
            let pool = Self.playableRadioSongs(all)
            let start = max(0, (page - 1) * limit)
            songs = start < pool.count ? Array(pool.dropFirst(start).prefix(limit)) : []
        case .audiusTrending(let genre):
            songs = try await AudiusClient().trending(
                genre: genre,
                offset: max(0, (page - 1) * limit),
                limit: limit
            )
        }
        return shuffle ? songs.shuffled() : songs
    }

    public static func discover(
        keywords: [String],
        sources: [MusicSource],
        limit: Int,
        audiusGenre: String? = nil
    ) async -> [Song] {
        guard !keywords.isEmpty, !sources.isEmpty, limit > 0 else { return [] }
        let seeds = Array(keywords.shuffled().prefix(2))
        let perSource = max(6, limit / max(seeds.count, 1))

        var collected: [Song] = []
        await withTaskGroup(of: [Song].self) { group in
            for (index, seed) in seeds.enumerated() {
                let seedSources = index == 0
                    ? sources
                    : Array(sources.shuffled().prefix(max(1, sources.count - 1)))
                group.addTask {
                    let outcome = await SearchService.search(
                        keyword: seed,
                        sources: seedSources,
                        perSourceLimit: perSource
                    )
                    return outcome.songs
                }
            }
            if sources.contains(.audius) {
                group.addTask {
                    (try? await AudiusClient().trending(
                        genre: audiusGenre,
                        offset: Int.random(in: 0...40),
                        limit: max(6, perSource)
                    )) ?? []
                }
            }
            for await songs in group {
                collected.append(contentsOf: songs)
            }
        }

        var seen = Set<String>()
        var unique: [Song] = []
        for song in collected.shuffled() {
            guard !(song.source == .qishui && song.vipOnly == true) else { continue }
            let lowerName = song.songName.lowercased()
            guard !lowerName.contains("伴奏"),
                  !lowerName.contains("karaoke"),
                  !lowerName.contains("ktv") else { continue }
            let singer = song.singers
                .components(separatedBy: CharacterSet(charactersIn: "/&、,"))
                .first?
                .trimmingCharacters(in: .whitespaces) ?? song.singers
            let key = "\(lowerName)|\(singer.lowercased())"
            guard seen.insert(key).inserted else { continue }
            unique.append(song)
            if unique.count >= limit { break }
        }
        return unique
    }

    private static func playableRadioSongs(_ songs: [Song]) -> [Song] {
        // 网页端对汽水 VIP 曲目始终只下发 60 秒试听，会员 Cookie 也无法改变
        let filtered = songs.filter { !($0.source == .qishui && $0.vipOnly == true) }
        return filtered.isEmpty ? songs : filtered
    }
}