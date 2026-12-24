import Foundation
import MusicCore

@main
struct SmokeMain {
    static func main() async {
        let args = Array(CommandLine.arguments.dropFirst())
        guard let command = args.first else {
            print("用法: mdl-smoke search <音源> <关键词> [数量]   # 全部音源见 sources")
            print("      mdl-smoke download <音源> <关键词> [输出目录]")
            print("      mdl-smoke playlist <歌单链接>")
            print("      mdl-smoke qqplaylist <QQ歌单链接> [数量]")
            print("      mdl-smoke qqmatch <QQ歌单链接> [匹配数量]")
            print("      mdl-smoke rematch <原音源> <目标音源> <关键词> [数量]")
            print("      mdl-smoke radio chart <榜单ID>")
            print("      mdl-smoke radio scene <关键词1> <关键词2> ...")
            print("      mdl-smoke netradio [分类ID] [数量]")
            print("      mdl-smoke qishui-sync")
            print("      mdl-smoke fallback <kuwo|kugou|netease|qishui> <关键词>")
            print("      mdl-smoke enrich <目录> [--apply] [--limit N] [--no-cover]")
            print("      mdl-smoke lyrics <kuwo|kugou|netease|qishui|audius> <关键词>")
            print("      mdl-smoke lyrics match <标题> <歌手> [时长秒]")
            print("      mdl-smoke sources")
            print("      mdl-smoke proxy")
            print("      mdl-smoke preflight <音源> <关键词>")
            print("      mdl-smoke quality <音源> <关键词> [数量]")
            print("      mdl-smoke spotify-track <trackID> [输出目录]")
            print("      mdl-smoke podcast search <关键词> [apple|ximalaya|lizhi|lanting]")
            print("      mdl-smoke podcast hot [数量]")
            print("      mdl-smoke podcast recommend <apple|ximalaya|lizhi|lanting> [数量]")
            print("      mdl-smoke podcast episodes <RSS或节目链接>")
            print("      mdl-smoke podcast resolve <RSS或单集链接>")
            print("      mdl-smoke podcast download <RSS或单集链接> [单集序号] [输出目录]")
            return
        }
        do {
            switch command {
            case "fallback":
                guard args.count >= 3, let source = MusicSource(rawValue: args[1]) else {
                    print("参数错误")
                    return
                }
                let songs = try await search(source: source, keyword: args[2], limit: 1)
                guard let found = songs.first else {
                    print("没有搜索结果")
                    return
                }
                // 用缺失 payload 的副本模拟“原平台不可下载”，验证跨平台自动换源
                let broken = Song(
                    source: found.source,
                    songName: found.songName,
                    singers: found.singers,
                    album: found.album,
                    identifier: "broken",
                    format: found.format,
                    durationSeconds: found.durationSeconds,
                    coverURL: found.coverURL,
                    payload: SongPayload()
                )
                let outDir = URL(fileURLWithPath: NSTemporaryDirectory())
                    .appendingPathComponent("mdl-fallback-\(UUID().uuidString)", isDirectory: true)
                defer { try? FileManager.default.removeItem(at: outDir) }
                print("原始: [\(broken.source.displayName)] \(broken.songName) - \(broken.singers)")
                let outcome = await DownloadService.download(song: broken, to: outDir)
                print("结果: success=\(outcome.success) source=\(outcome.song.source.rawValue) file=\(outcome.filePath.map { URL(fileURLWithPath: $0).lastPathComponent } ?? "-")")
                print("消息: \(outcome.message ?? "-")")
            case "qishui-sync":
                let outcome = try await QishuiCookieSync.refreshFromLocalApp()
                print("同步成功: \(outcome.account.nickname.isEmpty ? "(无昵称)" : outcome.account.nickname) VIP=\(outcome.account.isVIP) changed=\(outcome.changed)")
            case "search":
                guard args.count >= 3, let source = MusicSource(rawValue: args[1]) else {
                    print("参数错误")
                    return
                }
                let limit = args.count >= 4 ? Int(args[3]) ?? 5 : 5
                let keyword = args[2]
                let songs = try await search(source: source, keyword: keyword, limit: limit)
                print("共 \(songs.count) 首结果：")
                for song in songs {
                    print("- [\(song.source.displayName)] \(song.songName) - \(song.singers) | \(song.album) | \(song.format) | \(song.displaySize) | \(song.displayDuration) | \(song.identifier)")
                    print("  封面: \(song.coverURL?.absoluteString ?? "-")")
                }
            case "download":
                guard args.count >= 3, let source = MusicSource(rawValue: args[1]) else {
                    print("参数错误")
                    return
                }
                let keyword = args[2]
                let outDir = URL(fileURLWithPath: args.count >= 4 ? args[3] : (NSTemporaryDirectory() + "mdl-smoke"))
                let songs = try await search(source: source, keyword: keyword, limit: 1)
                guard let song = songs.first else {
                    print("没有搜索结果")
                    return
                }
                print("开始下载: \(song.songName) - \(song.singers)")
                let outcome = await DownloadService.download(song: song, to: outDir)
                if let message = outcome.message, !message.isEmpty {
                    print("提示: \(message)")
                }
                if outcome.success, let path = outcome.filePath {
                    let size = (try? FileManager.default.attributesOfItem(atPath: path)[.size] as? NSNumber)?.int64Value ?? 0
                    print("成功: \(path) (\(size) bytes)")
                    if let warning = outcome.warning { print("警告: \(warning)") }
                    let lyricPath = (path as NSString).deletingPathExtension + ".lrc"
                    print("歌词: \(FileManager.default.fileExists(atPath: lyricPath) ? "已写入" : "无")")
                } else {
                    print("失败: \(outcome.message ?? "未知错误")")
                }
            case "playlist":
                guard args.count >= 2 else { print("缺少歌单链接"); return }
                let outcome = try await PlaylistService.parse(urlString: args[1])
                print("平台: \(outcome.source.displayName)，共 \(outcome.songs.count) 首")
                for song in outcome.songs.prefix(10) {
                    print("- \(song.songName) - \(song.singers) | \(song.album) | \(song.displayDuration)")
                }
            case "qqplaylist":
                guard args.count >= 2 else { print("缺少 QQ 歌单链接"); return }
                let info = try await QQPlaylistService.fetch(urlString: args[1])
                let preview = args.count >= 3 ? Int(args[2]) ?? 10 : 10
                print("歌单: \(info.title)，共 \(info.tracks.count) 首")
                for track in info.tracks.prefix(preview) {
                    print("- \(track.songName) - \(track.singers) | \(track.album) | \(track.durationSeconds.map { "\($0)s" } ?? "-")")
                }
            case "qqmatch":
                guard args.count >= 2 else { print("缺少 QQ 歌单链接"); return }
                let info = try await QQPlaylistService.fetch(urlString: args[1])
                let limit = args.count >= 3 ? Int(args[2]) ?? 8 : 8
                let tracks = Array(info.tracks.prefix(limit))
                print("歌单: \(info.title)，预览匹配前 \(tracks.count)/\(info.tracks.count) 首")
                let started = Date()
                let result = await QQPlaylistService.match(tracks: tracks, sources: [.kuwo, .kugou, .netease])
                for song in result.songs {
                    print("- [\(song.source.displayName)] \(song.songName) - \(song.singers) | \(song.displayDuration)")
                }
                print("匹配 \(result.songs.count)/\(tracks.count) 首，耗时 \(String(format: "%.1f", Date().timeIntervalSince(started)))s")
                for track in result.unmatched {
                    print("未匹配: \(track.songName) - \(track.singers)")
                }
            case "rematch":
                guard args.count >= 4,
                      let from = MusicSource(rawValue: args[1]),
                      let to = MusicSource(rawValue: args[2]) else {
                    print("参数错误")
                    return
                }
                let keyword = args[3]
                let count = args.count >= 5 ? Int(args[4]) ?? 3 : 3
                let pool = Array(try await search(source: from, keyword: keyword, limit: count))
                guard !pool.isEmpty else { print("没有搜索结果"); return }
                print("原音源 \(from.displayName) 取到 \(pool.count) 首，尝试换源到 \(to.displayName)")
                let started = Date()
                let result = await SourceSwitchService.rematch(pool, to: to)
                for pair in result.pairs {
                    let vip = pair.replacement.requiresVIP ? " [VIP]" : ""
                    print("✓ \(pair.original.songName) - \(pair.original.singers) → \(pair.replacement.songName) - \(pair.replacement.singers)\(vip)")
                }
                for song in result.unmatched {
                    print("✗ 未匹配: \(song.songName) - \(song.singers)")
                }
                print("匹配 \(result.pairs.count)/\(pool.count) 首，耗时 \(String(format: "%.1f", Date().timeIntervalSince(started)))s")
            case "radio":
                guard args.count >= 3 else { print("缺少电台参数"); return }
                let songs: [Song]
                if args[1] == "chart" {
                    guard let chart = ChartStation.all.first(where: { $0.id == args[2] }) else {
                        print("可用榜单: \(ChartStation.all.map(\.id).joined(separator: ", "))")
                        return
                    }
                    songs = try await RadioService.chartSongs(chart, page: 1, limit: 8)
                    print("榜单: \(chart.title)（随机 8 首）")
                } else {
                    let keywords = Array(args.dropFirst(2))
                    songs = await RadioService.discover(keywords: keywords, sources: [.kuwo, .kugou, .netease, .audius], limit: 8)
                    print("情景关键词: \(keywords.joined(separator: " / "))")
                }
                if songs.isEmpty { print("没有获取到歌曲"); return }
                for song in songs {
                    print("- [\(song.source.displayName)] \(song.songName) - \(song.singers) | \(song.album) | \(song.displayDuration)")
                }
            case "netradio":
                if args.count < 2 {
                    print("可用网络电台分类：")
                    for genre in InternetRadioGenre.all {
                        print("- \(genre.id) · \(genre.title)")
                    }
                    return
                }
                guard let genre = InternetRadioGenre.all.first(where: { $0.id == args[1] || $0.title == args[1] }) else {
                    print("未知分类，可用: \(InternetRadioGenre.all.map(\.id).joined(separator: ", "))")
                    return
                }
                let limit = args.count >= 3 ? Int(args[2]) ?? 8 : 8
                let stations = try await RadioBrowserService.stations(for: genre, limit: limit)
                print("分类: \(genre.title)，共 \(stations.count) 个电台")
                for station in stations {
                    print("- \(station.name) | \(station.detailLine) | votes=\(station.votes) | \(station.streamURL.absoluteString)")
                }
            case "lyrics":
                guard args.count >= 3 else { print("缺少歌词查询参数"); return }
                let song: Song
                if args[1] == "match" {
                    guard args.count >= 4 else { print("用法: lyrics match <标题> <歌手> [时长秒]"); return }
                    song = Song(
                        source: .audius,
                        songName: args[2],
                        singers: args[3],
                        durationSeconds: args.count >= 5 ? Int(args[4]) : nil
                    )
                } else {
                    guard let source = MusicSource(rawValue: args[1]) else { print("参数错误"); return }
                    let songs = try await search(source: source, keyword: args[2], limit: 5)
                    guard let first = songs.first else { print("没有搜索结果"); return }
                    song = first
                }
                print("歌曲: [\(song.source.displayName)] \(song.songName) - \(song.singers) | \(song.album) | \(song.displayDuration)")
                let started = Date()
                if let lyric = try await DownloadService.lyric(for: song) {
                    let lines = lyric.components(separatedBy: .newlines)
                        .filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
                    print("歌词: \(lines.count) 行，耗时 \(String(format: "%.1f", Date().timeIntervalSince(started)))s")
                    for line in lines.prefix(8) { print("  \(line)") }
                } else {
                    print("未获取到歌词，耗时 \(String(format: "%.1f", Date().timeIntervalSince(started)))s")
                }
            case "sources":
                printSources()
            case "proxy":
                let status = NetworkDiagnostics.proxyStatus()
                print(NetworkDiagnostics.summary())
                print("HTTP: \(status.http ?? "-")")
                print("HTTPS: \(status.https ?? "-")")
                print("SOCKS: \(status.socks ?? "-")")
                print("PAC: \(status.pac ?? "-")")
            case "preflight":
                guard args.count >= 3, let source = MusicSource(rawValue: args[1]) else {
                    print("参数错误")
                    return
                }
                let songs = try await search(source: source, keyword: args[2], limit: 1)
                guard let song = songs.first else {
                    print("没有搜索结果")
                    return
                }
                let audio = try await StreamService.resolveAudio(song: song)
                let headerKeys = audio.headers.keys.sorted().joined(separator: ",")
                print("歌曲: \(song.songName) - \(song.singers)")
                print("解析: format=\(audio.format) hls=\(audio.isHLS) headers=[\(headerKeys)]")
                print("链接: \(audio.url.absoluteString)")
                let probe = try await DownloadPreflight.probe(audio)
                print("预检: type=\(probe.contentType ?? "-") length=\(probe.contentLength.map(String.init) ?? "-")")
                print("最终: \(probe.finalURL.absoluteString)")
            case "quality":
                guard args.count >= 3, let source = MusicSource(rawValue: args[1]) else {
                    print("参数错误")
                    return
                }
                let limit = args.count >= 4 ? Int(args[3]) ?? 5 : 5
                let songs = try await search(source: source, keyword: args[2], limit: limit)
                print("优先无损: \(AppPreferences.preferLossless ? "开" : "关")，共 \(songs.count) 首")
                for song in songs {
                    let bitrate = song.bitrateKbps.map { "\($0)kbps" } ?? "-"
                    let sample = song.sampleRateHz.map { "\($0)Hz" } ?? "-"
                    print("- \(song.songName) | \(song.displayQuality) | \(song.format) | \(bitrate) | \(sample)")
                }
            case "spotify-track":
                guard args.count >= 2 else { print("用法: spotify-track <trackID> [输出目录]"); return }
                let trackID = args[1]
                if args.count >= 3 {
                    let song = (try? await SpotifyClient().track(id: trackID)) ?? Song(
                        source: .spotify,
                        songName: trackID,
                        singers: "Spotify",
                        album: "",
                        identifier: trackID,
                        format: "MP3"
                    )
                    let outcome = await DownloadService.download(song: song, to: URL(fileURLWithPath: args[2]))
                    print("成功: \(outcome.success) \(outcome.filePath ?? outcome.message ?? "-")")
                    if let warning = outcome.warning { print("警告: \(warning)") }
                } else {
                    let audio = try await SpotifyClient().resolveAudio(trackID: trackID, preview: nil)
                    print("下载解析: format=\(audio.format) preview=\(audio.isPreview) quality=\(audio.quality?.displayName ?? "-")")
                    print("链接: \(audio.url.absoluteString)")
                    let probe = try await DownloadPreflight.probe(audio)
                    print("预检: type=\(probe.contentType ?? "-") length=\(probe.contentLength.map(String.init) ?? "-")")
                    let playable = try await StreamService.playbackAudio(song: Song(
                        source: .spotify,
                        songName: trackID,
                        singers: "Spotify",
                        album: "",
                        identifier: trackID,
                        format: "MP3"
                    ))
                    print("播放解析: format=\(playable.format) preview=\(playable.isPreview) quality=\(playable.quality?.displayName ?? "-")")
                    print("播放链接: \(playable.url.absoluteString)")
                    let playProbe = try await DownloadPreflight.probe(playable)
                    print("播放预检: type=\(playProbe.contentType ?? "-") length=\(playProbe.contentLength.map(String.init) ?? "-")")
                }
            case "podcast":
                try await runPodcast(args: Array(args.dropFirst()))
            case "enrich":
                guard args.count >= 2 else { print("缺少目录"); return }
                let directory = URL(fileURLWithPath: args[1])
                let apply = args.contains("--apply")
                let embedCover = !args.contains("--no-cover")
                let limit = args.firstIndex(of: "--limit").flatMap { index in
                    index + 1 < args.count ? Int(args[index + 1]) : nil
                } ?? 20
                try await runEnrich(directory: directory, apply: apply, embedCover: embedCover, limit: limit)
            default:
                print("未知命令: \(command)")
            }
        } catch {
            print("错误: \(error.localizedDescription)")
        }
    }

    static func printSources() {
        for group in SourceGroup.allCases {
            print("== \(group.title) ==  \(group.subtitle)")
            for source in SourceCatalog.sources(in: group) {
                let descriptor = SourceCatalog.descriptor(for: source)
                let enabled = descriptor.defaultEnabled ? "默认开" : "默认关"
                let caps = capabilityNames(descriptor.capabilities)
                print("- \(descriptor.displayName) [\(source.rawValue)] \(enabled) | \(caps)")
            }
        }
    }

    static func capabilityNames(_ caps: SourceCapabilities) -> String {
        let map: [(SourceCapabilities, String)] = [
            (.search, "搜索"), (.nativeLyrics, "原生歌词"), (.playlistURL, "歌单"),
            (.chart, "榜单"), (.lossless, "无损"), (.requiresAuth, "需登录"),
            (.requiresReferer, "需Referer"), (.expiringURL, "链接过期"),
            (.hlsOnly, "仅HLS"), (.directFile, "直链"), (.fragile, "不稳定"),
            (.licensed, "授权素材"), (.mayNeedProxy, "需代理"), (.previewOnly, "仅试听"),
        ]
        let names = map.filter { caps.contains($0.0) }.map(\.1)
        return names.isEmpty ? "无" : names.joined(separator: "/")
    }

    static func runPodcast(args: [String]) async throws {
        guard let command = args.first else {
            print("用法: podcast hot [数量] | search <关键词> [源] | episodes <链接> | resolve <链接> | download <链接> [序号] [目录]")
            return
        }
        let client = PodcastClient.shared
        switch command {
        case "recommend":
            guard args.count >= 2, let source = PodcastSource(rawValue: args[1]) else {
                print("缺少平台: apple|ximalaya|lizhi|lanting")
                return
            }
            let limit = args.count >= 3 ? Int(args[2]) ?? 10 : 10
            let shows = try await client.recommendedShows(source: source, limit: limit)
            print("\(source.displayName) 热门推荐 \(shows.count) 个节目：")
            for (index, show) in shows.enumerated() {
                print("\(index + 1). \(show.title) | \(show.author) | feed: \(show.feedURL?.absoluteString ?? "-")")
            }
        case "hot":
            let limit = args.count >= 2 ? Int(args[1]) ?? 10 : 10
            let shows = try await client.hotShows(limit: limit)
            print("热门播客共 \(shows.count) 个节目：")
            for (index, show) in shows.enumerated() {
                print("\(index + 1). \(show.title) | \(show.author) | \(show.pageURL?.absoluteString ?? "-")")
            }
            if args.contains("--episodes"), let first = shows.first {
                let episodes = try await client.episodes(show: first, limit: 3)
                print("「\(first.title)」单集 \(episodes.count) 条：")
                for (index, episode) in episodes.enumerated() {
                    print("\(index). \(episode.title) | \(episode.displayDuration) | \(episode.publishedText)")
                }
            }
        case "search":
            guard args.count >= 2 else { print("缺少关键词"); return }
            let source = args.count >= 3 ? (PodcastSource(rawValue: args[2]) ?? .apple) : .apple
            let shows = try await client.searchShows(source: source, keyword: args[1], limit: 10)
            print("\(source.displayName) 共 \(shows.count) 个节目：")
            for show in shows {
                print("- \(show.title) | \(show.author) | \(show.episodeCount.map { "\($0) 集" } ?? "-") | \(show.source.displayName)")
                print("  feed: \(show.feedURL?.absoluteString ?? "-")")
            }
        case "episodes", "subscribe":
            guard args.count >= 2 else { print("缺少链接"); return }
            let feed = try await client.subscribe(urlString: args[1])
            print("节目: \(feed.show.title) | \(feed.show.author) | \(feed.show.source.displayName)")
            print("单集: \(feed.episodes.count) 集（显示前 10）")
            for (index, episode) in feed.episodes.prefix(10).enumerated() {
                print("\(index). \(episode.title) | \(episode.displayDuration) | \(episode.publishedText) | free=\(episode.isFree)")
                print("   audio: \(episode.audioURL?.absoluteString ?? "-")")
            }
        case "resolve":
            guard args.count >= 2 else { print("缺少链接"); return }
            let feed = try await client.subscribe(urlString: args[1])
            guard let episode = feed.episodes.first else { print("没有单集"); return }
            let audio = try await client.resolve(episode: episode)
            print("单集: \(episode.title)")
            print("解析: format=\(audio.format) hls=\(audio.isHLS) size=\(audio.fileSizeBytes.map(String.init) ?? "-")")
            print("链接: \(audio.url.absoluteString)")
        case "download":
            guard args.count >= 2 else { print("缺少链接"); return }
            let feed = try await client.subscribe(urlString: args[1])
            let index = args.count >= 3 ? Int(args[2]) ?? 0 : 0
            guard feed.episodes.indices.contains(index) else { print("单集序号越界"); return }
            let episode = feed.episodes[index]
            let directory = URL(fileURLWithPath: args.count >= 4 ? args[3] : (NSTemporaryDirectory() + "mdl-podcast"))
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let audio = try await client.resolve(episode: episode)
            print("下载: \(episode.title)")
            print("来源: \(audio.url.absoluteString)")
            let timeout = max(60, min(300, Double(audio.fileSizeBytes ?? 0) / 200_000))
            let (tempURL, _) = try await HTTPClient.shared.download(audio.url, headers: audio.headers, timeout: timeout)
            let ext = audio.url.pathExtension.isEmpty ? "m4a" : audio.url.pathExtension
            let name = PodcastFileNaming.fileName(
                show: feed.show.title,
                episode: episode.title,
                date: episode.publishedAt,
                ext: ext
            )
            let target = PodcastFileNaming.uniqueURL(in: directory, name: name)
            try? FileManager.default.removeItem(at: target)
            try FileManager.default.moveItem(at: tempURL, to: target)
            let size = (try? FileManager.default.attributesOfItem(atPath: target.path)[.size] as? NSNumber)?.int64Value ?? 0
            print("成功: \(target.path) (\(size) bytes)")
        default:
            print("未知播客命令: \(command)")
        }
    }

    static func search(source: MusicSource, keyword: String, limit: Int) async throws -> [Song] {
        try await SearchService.searchOne(source: source, keyword: keyword, limit: limit)
    }

    static func runEnrich(directory: URL, apply: Bool, embedCover: Bool, limit: Int) async throws {
        let extensions: Set<String> = ["mp3", "flac", "m4a", "aac", "wav", "ogg", "ape"]
        let entries = (try? FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles, .skipsSubdirectoryDescendants]
        )) ?? []
        let files = entries
            .filter { extensions.contains($0.pathExtension.lowercased()) }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        print("目录: \(directory.path)，音频文件 \(files.count) 个，预览 \(min(limit, files.count)) 个，模式: \(apply ? "写入" : "预览")")
        guard !files.isEmpty else { return }

        let enricher = MetadataEnricher()
        let http = HTTPClient.shared
        var written = 0
        var matched = 0

        for file in files.prefix(limit) {
            let tags = await AudioTagReader.read(url: file)
            let fallback = parseFileName(file)
            let title = tags.title ?? fallback.title
            let artist = tags.artist ?? fallback.artist
            let query = MetadataQuery(
                fileURL: file,
                title: title,
                artist: artist,
                duration: tags.duration,
                needsTitle: tags.title == nil,
                needsArtist: tags.artist == nil,
                needsAlbum: tags.album == nil,
                needsYear: tags.year == nil,
                needsCover: !tags.hasArtwork
            )
            let suggestion = await enricher.suggest(for: query)
            let incomplete = [tags.title == nil ? "标题" : nil, tags.artist == nil ? "歌手" : nil,
                              tags.album == nil ? "专辑" : nil, tags.year == nil ? "年份" : nil,
                              tags.hasArtwork ? nil : "封面"].compactMap { $0 }
            print("\n[\(file.lastPathComponent)] 缺失: \(incomplete.joined(separator: "/"))")
            guard suggestion.isMatched else {
                print("  ✗ \(suggestion.note)")
                continue
            }
            matched += 1
            print("  → \(suggestion.providerName ?? "-") \(suggestion.title ?? "-") - \(suggestion.artist ?? "-") | \(suggestion.album ?? "-") | \(suggestion.year.map(String.init) ?? "-") | 置信度 \(String(format: "%.2f", suggestion.confidence))")
            print("  封面: \(suggestion.coverURL?.absoluteString ?? "-")")
            guard apply else { continue }

            var coverData: Data?
            if query.needsCover, embedCover, let coverURL = suggestion.coverURL {
                coverData = try? await http.data(coverURL.absoluteString)
                if let data = coverData, data.count > 8 * 1024 * 1024 { coverData = nil }
            }
            let edit = MetadataEdit(
                title: query.needsTitle ? suggestion.title : nil,
                artist: query.needsArtist ? suggestion.artist : nil,
                album: query.needsAlbum ? suggestion.album : nil,
                year: query.needsYear ? suggestion.year : nil,
                coverData: coverData
            )
            guard !edit.isEmpty else {
                print("  跳过：没有可写入字段")
                continue
            }
            do {
                let result = try await MetadataWriter.write(fileURL: file, edit: edit)
                let after = await AudioTagReader.read(url: file)
                print("  ✓ 已写入 \(result.fields.joined(separator: "/"))")
                print("  校验: 标题=\(after.title ?? "-") 歌手=\(after.artist ?? "-") 专辑=\(after.album ?? "-") 年份=\(after.year.map(String.init) ?? "-") 封面=\(after.hasArtwork ? "有" : "无")")
                written += 1
            } catch {
                print("  ✗ \(error.localizedDescription)")
            }
        }
        print("\n完成：匹配 \(matched) 首，写入 \(written) 首")
    }

    static func parseFileName(_ url: URL) -> (title: String, artist: String) {
        let base = url.deletingPathExtension().lastPathComponent
        let fields = base.split(separator: "-").map { $0.trimmingCharacters(in: .whitespaces) }
        guard let first = fields.first, !first.isEmpty else { return (base, "未知歌手") }
        let artist = fields.count > 1 && !fields[1].isEmpty ? fields[1] : "未知歌手"
        return (first, artist)
    }
}
