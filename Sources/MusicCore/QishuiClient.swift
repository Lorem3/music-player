import Foundation

public struct QishuiPlaylist: Sendable {
    public let title: String
    public let songs: [Song]
    public let totalCount: Int

    public init(title: String, songs: [Song], totalCount: Int) {
        self.title = title
        self.songs = songs
        self.totalCount = totalCount
    }
}

public struct QishuiClient: Sendable {
    private static let searchEndpoint = "https://api-vehicle.volcengine.com/v2/search/type"
    private static let chartEndpoint = "https://api.qishui.com/luna/pc/charts"
    private static let playlistEndpoint = "https://api.qishui.com/luna/pc/playlist/detail"
    private static let seoTrackEndpoint = "https://beta-luna.douyin.com/luna/h5/seo_track"
    private static let shareTrackEndpoint = "https://music.douyin.com/qishui/share/track"
    private static let accountEndpoint = "https://api.qishui.com/luna/pc/me"
    private static let browserUA = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36"
    private static let pcUA = "LunaPC/3.0.0(290101097)"
    private static let deviceIID = String(Int.random(in: 10_000_000_000_000...99_999_999_999_999))

    private let http: HTTPClient

    public init(http: HTTPClient = .shared) {
        self.http = http
    }

    public func search(keyword: String, limit: Int) async throws -> [Song] {
        let requestLimit = min(100, max(limit * 3, 36))
        var components = URLComponents(string: Self.searchEndpoint)!
        components.queryItems = [
            URLQueryItem(name: "keyword", value: keyword),
            URLQueryItem(name: "search_type", value: "music"),
            URLQueryItem(name: "limit", value: String(requestLimit)),
            URLQueryItem(name: "real_offset", value: "0"),
            URLQueryItem(name: "search_source", value: "qishui"),
        ]
        guard let url = components.url else { throw MusicError.badURL("汽水音乐搜索") }
        let json = try await http.json(
            url.absoluteString,
            headers: [
                "Accept": "application/json,text/plain,*/*",
                "User-Agent": Self.browserUA,
            ]
        )
        let list = (json["data"] as? [String: Any])?["list"] as? [[String: Any]] ?? []
        let songs = list.compactMap(Self.parseSearchItem)
        return Self.rank(songs, keyword: keyword, limit: limit)
    }

    public func chart(chartID: String, page: Int, limit: Int) async throws -> [Song] {
        guard limit > 0 else { return [] }
        let json = try await http.json(
            "\(Self.chartEndpoint)/\(chartID)",
            headers: [
                "Accept": "application/json,text/plain,*/*",
                "User-Agent": Self.pcUA,
            ]
        )
        guard Self.intValue(json["status_code"]) == 0 else {
            throw MusicError.parseFailed("汽水音乐榜单加载失败")
        }
        guard let chart = json["chart"] as? [String: Any],
              let ranks = chart["track_ranks"] as? [[String: Any]] else { return [] }
        let songs = ranks.compactMap { item -> Song? in
            guard let track = item["track"] as? [String: Any] else { return nil }
            return Self.parseChartTrack(track)
        }
        let start = max(0, (page - 1) * limit)
        guard start < songs.count else { return [] }
        return Array(songs.dropFirst(start).prefix(limit))
    }

    private static func parseChartTrack(_ track: [String: Any]) -> Song? {
        guard let trackID = stringValue(track["id"]), !trackID.isEmpty else { return nil }
        let title = TextUtils.decodeHTMLEntities((track["name"] as? String ?? "").trimmingCharacters(in: .whitespaces))
        guard !title.isEmpty else { return nil }
        let artists = (track["artists"] as? [[String: Any]] ?? []).compactMap { $0["name"] as? String }
        let albumObject = track["album"] as? [String: Any]
        var cover: URL?
        if let coverObject = albumObject?["url_cover"] as? [String: Any],
           let bases = coverObject["urls"] as? [String], let base = bases.first,
           let uri = coverObject["uri"] as? String,
           let prefix = coverObject["template_prefix"] as? String {
            cover = CoverArt.highRes(URL(string: base + uri + "~" + prefix + ":0:1080.image"))
        }
        var duration = intValue(track["duration"])
        if duration > 10_000 { duration /= 1000 }
        let sizes = (track["bit_rates"] as? [[String: Any]] ?? []).compactMap { int64Value($0["size"]) }
        let label = track["label_info"] as? [String: Any]
        return Song(
            source: .qishui,
            songName: title,
            singers: artists.joined(separator: "/"),
            album: TextUtils.decodeHTMLEntities(albumObject?["name"] as? String ?? ""),
            identifier: trackID,
            format: "M4A",
            fileSizeBytes: sizes.max(),
            durationSeconds: duration > 0 ? duration : nil,
            coverURL: cover,
            vipOnly: boolValue(label?["only_vip_playable"]),
            payload: SongPayload(qishuiID: trackID)
        )
    }

    public func playlist(id: String, maxSongs: Int = 1000) async throws -> QishuiPlaylist {
        let playlistID = id.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !playlistID.isEmpty else { throw MusicError.parseFailed("缺少汽水音乐歌单 ID") }
        guard maxSongs > 0 else {
            throw MusicError.parseFailed("歌单曲目数量上限必须大于 0")
        }

        var songs: [Song] = []
        var title = ""
        var totalCount = 0

        if let page = try? await fetchPlaylistPage(id: playlistID, cursor: "0", count: min(2000, max(1000, maxSongs)), appMode: false) {
            songs = page.songs
            title = page.title
            totalCount = page.totalCount
        }

        if songs.isEmpty {
            // Web 接口偶尔对部分歌单返回空，回退到客户端参数分页
            var cursor = "0"
            for _ in 0..<80 {
                guard let page = try? await fetchPlaylistPage(id: playlistID, cursor: cursor, count: 20, appMode: true) else { break }
                if title.isEmpty { title = page.title }
                if totalCount == 0 { totalCount = page.totalCount }
                songs.append(contentsOf: page.songs)
                guard page.hasMore, let next = page.nextCursor, next != cursor, !next.isEmpty else { break }
                cursor = next
            }
        }

        var seen = Set<String>()
        let unique = songs.filter { seen.insert($0.identifier).inserted }
        guard !unique.isEmpty else {
            throw MusicError.parseFailed("歌单 \(playlistID) 没有解析到可用歌曲，可能是私密歌单或链接已失效")
        }
        if totalCount < unique.count { totalCount = unique.count }
        return QishuiPlaylist(
            title: title.isEmpty ? "汽水音乐歌单" : title,
            songs: Array(unique.prefix(maxSongs)),
            totalCount: totalCount
        )
    }

    public static func resolveShareLink(_ link: String) async -> String? {
        let trimmed = link.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed), let host = url.host?.lowercased() else { return nil }
        let isShortLink = host == "qishui.douyin.com" || (host.hasSuffix("qishui.com") && url.path.hasPrefix("/s/"))
        guard isShortLink else { return nil }
        do {
            let (_, response) = try await HTTPClient.shared.request(url, headers: ["User-Agent": browserUA])
            guard let resolved = response.url?.absoluteString, resolved != trimmed else { return nil }
            return resolved
        } catch {
            return nil
        }
    }

    private struct PlaylistPage {
        let title: String
        let totalCount: Int
        let songs: [Song]
        let hasMore: Bool
        let nextCursor: String?
    }

    private func fetchPlaylistPage(id: String, cursor: String, count: Int, appMode: Bool) async throws -> PlaylistPage {
        var components = URLComponents(string: Self.playlistEndpoint)!
        var items = [
            URLQueryItem(name: "playlist_id", value: id),
            URLQueryItem(name: "cursor", value: cursor),
            URLQueryItem(name: "count", value: String(count)),
            URLQueryItem(name: "aid", value: "386088"),
        ]
        if appMode {
            items += [
                URLQueryItem(name: "app_name", value: "luna_pc"),
                URLQueryItem(name: "region", value: "cn"),
                URLQueryItem(name: "geo_region", value: "cn"),
                URLQueryItem(name: "os_region", value: "cn"),
                URLQueryItem(name: "iid", value: Self.deviceIID),
                URLQueryItem(name: "version_name", value: "3.5.1"),
                URLQueryItem(name: "version_code", value: "30050100"),
                URLQueryItem(name: "channel", value: "official"),
                URLQueryItem(name: "build_mode", value: "master"),
                URLQueryItem(name: "ac", value: "wifi"),
                URLQueryItem(name: "tz_name", value: "Asia/Shanghai"),
                URLQueryItem(name: "device_platform", value: "windows"),
                URLQueryItem(name: "device_type", value: "Windows"),
            ]
        } else {
            items += [
                URLQueryItem(name: "device_platform", value: "web"),
                URLQueryItem(name: "channel", value: "pc_web"),
            ]
        }
        components.queryItems = items
        guard let url = components.url else { throw MusicError.badURL("汽水音乐歌单") }

        let json = try await http.json(url.absoluteString, headers: webHeaders(referer: "https://www.qishui.com/"))
        guard let playlist = json["playlist"] as? [String: Any] else {
            throw MusicError.parseFailed("汽水音乐歌单不存在或已失效")
        }
        let resources = json["media_resources"] as? [[String: Any]] ?? []
        let songs = resources.compactMap { item -> Song? in
            guard let entity = item["entity"] as? [String: Any],
                  let wrapper = entity["track_wrapper"] as? [String: Any],
                  let track = wrapper["track"] as? [String: Any] else { return nil }
            return Self.parseChartTrack(track)
        }
        let title = TextUtils.decodeHTMLEntities(
            (playlist["public_title"] as? String).flatMap { $0.isEmpty ? nil : $0 }
                ?? (playlist["title"] as? String)
                ?? ""
        )
        let total = max(
            Self.intValue((playlist["resource_cnt"] as? [String: Any])?["track_cnt"]),
            Self.intValue(playlist["count_tracks"])
        )
        return PlaylistPage(
            title: title,
            totalCount: total > 0 ? total : songs.count,
            songs: songs,
            hasMore: Self.boolValue(json["has_more"]),
            nextCursor: Self.stringValue(json["next_cursor"])
        )
    }

    private static func parseSearchItem(_ item: [String: Any]) -> Song? {
        guard let trackID = stringValue(item["item_id"] ?? item["id"]), !trackID.isEmpty else { return nil }
        let title = TextUtils.decodeHTMLEntities((item["title"] as? String ?? "").trimmingCharacters(in: .whitespaces))
        guard !title.isEmpty else { return nil }
        let author = item["author_info"] as? [String: Any]
        let singers = TextUtils.decodeHTMLEntities(author?["name"] as? String ?? "")
        let album = TextUtils.decodeHTMLEntities(
            item["album_name"] as? String
                ?? (item["album_info"] as? [String: Any])?["name"] as? String
                ?? ""
        )
        let label = item["qishui_label_info"] as? [String: Any]
        let vipOnly = boolValue(label?["only_vip_playable"])
        var duration = intValue(item["duration"])
        if duration > 10_000 { duration /= 1000 }
        let coverString = item["cover_url"] as? String ?? ""
        return Song(
            source: .qishui,
            songName: title,
            singers: singers,
            album: album,
            identifier: trackID,
            format: "M4A",
            fileSizeBytes: nil,
            durationSeconds: duration > 0 ? duration : nil,
            coverURL: CoverArt.highRes(coverString.hasPrefix("http") ? URL(string: coverString) : nil),
            vipOnly: vipOnly,
            payload: SongPayload(qishuiID: trackID)
        )
    }

    public func track(trackID: String) async throws -> Song {
        let json = try await fetchSeoTrack(trackID: trackID)
        guard let seo = json["seo_track"] as? [String: Any],
              let track = seo["track"] as? [String: Any] else {
            throw MusicError.parseFailed("汽水音乐未返回歌曲信息")
        }
        let title = (track["name"] as? String ?? "").trimmingCharacters(in: .whitespaces)
        guard !title.isEmpty else { throw MusicError.parseFailed("汽水音乐歌曲信息缺少标题") }
        let artists = (track["artists"] as? [[String: Any]] ?? []).compactMap { $0["name"] as? String }
        let albumObject = track["album"] as? [String: Any]
        let label = track["label_info"] as? [String: Any]
        let vipOnly = Self.boolValue(label?["only_vip_playable"])
        var cover: URL?
        if let coverObject = albumObject?["url_cover"] as? [String: Any],
           let bases = coverObject["urls"] as? [String], let base = bases.first,
           let uri = coverObject["uri"] as? String,
           let prefix = coverObject["template_prefix"] as? String {
            cover = CoverArt.highRes(URL(string: base + uri + "~" + prefix + ":0:1080.image"))
        }
        let durationMs = Self.intValue(track["duration"])
        return Song(
            source: .qishui,
            songName: TextUtils.decodeHTMLEntities(title),
            singers: artists.joined(separator: "/"),
            album: TextUtils.decodeHTMLEntities(albumObject?["name"] as? String ?? ""),
            identifier: trackID,
            format: "M4A",
            durationSeconds: durationMs > 0 ? durationMs / 1000 : nil,
            coverURL: cover,
            vipOnly: vipOnly,
            payload: SongPayload(qishuiID: trackID)
        )
    }

    public func resolveDownload(trackID: String) async throws -> ResolvedAudio {
        let detail = try await fetchTrackDetail(trackID: trackID)
        var candidates = Self.modelCandidates(detail.model, expectedSeconds: detail.expectedSeconds)
        if detail.model == nil || !detail.vipOnly {
            candidates += await vodCandidates(detail)
        }
        if var audio = Self.pickFullLength(candidates) {
            audio.expectedDurationSeconds = detail.durationSeconds
            return audio
        }

        let loggedIn = QishuiAuth.isConfigured
        if loggedIn || !detail.vipOnly,
           let shared = try? await resolveFromSharePage(trackID: trackID, expectedSeconds: detail.expectedSeconds),
           !shared.isPreview {
            return shared
        }
        let previewSeconds = detail.streamSeconds
        if previewSeconds > 0 && detail.expectedSeconds > previewSeconds {
            if loggedIn {
                throw MusicError.noDownloadURL(
                    "《\(detail.name)》仍只能获取 \(Int(previewSeconds)) 秒试听：请确认 Cookie 来自已开通会员的汽水音乐账号且未过期，过期后请重新抓取"
                )
            }
            if detail.vipOnly {
                throw MusicError.noDownloadURL(
                    "《\(detail.name)》仅能获取 \(Int(previewSeconds)) 秒试听片段。请在「设置 → 汽水音乐」中填入会员账号的 Cookie 后重试"
                )
            }
            throw MusicError.noDownloadURL("《\(detail.name)》仅能获取 \(Int(previewSeconds)) 秒试听片段，暂不支持下载完整音频")
        }
        if !detail.vipOnly {
            throw MusicError.noDownloadURL("《\(detail.name)》未返回可下载的完整音频，可能仅支持在汽水音乐客户端内播放")
        }
        if loggedIn {
            throw MusicError.noDownloadURL("《\(detail.name)》是会员专享曲目，当前账号未获取到完整音频")
        }
        throw MusicError.noDownloadURL(
            "《\(detail.name)》是汽水音乐会员专享曲目。请在「设置 → 汽水音乐」中填入会员账号的 Cookie 后重试"
        )
    }

    public func resolvePlayback(trackID: String, expectedSeconds: Int? = nil) async throws -> ResolvedAudio {
        let detail: TrackDetail
        do {
            detail = try await fetchTrackDetail(trackID: trackID)
        } catch {
            try Task.checkCancellation()
            if let shared = try? await resolveFromSharePage(trackID: trackID, expectedSeconds: Double(expectedSeconds ?? 0)) {
                return shared
            }
            throw error
        }
        var candidates = Self.modelCandidates(detail.model, expectedSeconds: detail.expectedSeconds)
        if var audio = Self.pickFullLength(candidates) {
            audio.expectedDurationSeconds = detail.durationSeconds
            return audio
        }
        if detail.model == nil || !detail.vipOnly {
            candidates += await vodCandidates(detail)
            if var audio = Self.pickFullLength(candidates) {
                audio.expectedDurationSeconds = detail.durationSeconds
                return audio
            }
        }
        let expected = detail.expectedSeconds > 0 ? detail.expectedSeconds : Double(expectedSeconds ?? 0)
        if let shared = try? await resolveFromSharePage(trackID: trackID, expectedSeconds: expected) {
            if !shared.isPreview {
                return shared
            }
            if candidates.isEmpty {
                return shared
            }
        }
        if var audio = candidates.first {
            audio.expectedDurationSeconds = detail.durationSeconds
            return audio
        }
        throw MusicError.noDownloadURL("《\(detail.name)》暂时无法获取试听音频")
    }

    private struct TrackDetail {
        let name: String
        let expectedSeconds: Double
        let vipOnly: Bool
        let model: [String: Any]?
        let vodURL: String?

        var durationSeconds: Int? {
            expectedSeconds >= 1 ? Int(expectedSeconds.rounded()) : nil
        }

        var streamSeconds: Double {
            (model?["video_duration"] as? NSNumber)?.doubleValue ?? 0
        }
    }

    private func fetchTrackDetail(trackID: String) async throws -> TrackDetail {
        let json = try await fetchSeoTrack(trackID: trackID)
        guard let seo = json["seo_track"] as? [String: Any],
              let track = seo["track"] as? [String: Any] else {
            throw MusicError.parseFailed("汽水音乐未返回歌曲信息")
        }
        let player = json["track_player"] as? [String: Any]
        var videoModel: Any? = player?["video_model"]
        if let text = videoModel as? String, let data = text.data(using: .utf8) {
            videoModel = try? JSONSerialization.jsonObject(with: data)
        }
        let vodURL = (player?["url_player_info"] as? String).flatMap { $0.hasPrefix("http") ? $0 : nil }
        return TrackDetail(
            name: TextUtils.decodeHTMLEntities(track["name"] as? String ?? trackID),
            expectedSeconds: Double(Self.intValue(track["duration"])) / 1000,
            vipOnly: Self.boolValue((track["label_info"] as? [String: Any])?["only_vip_playable"]),
            model: videoModel as? [String: Any],
            vodURL: vodURL
        )
    }

    public func account(cookie: String? = nil) async throws -> QishuiAccount {
        guard let value = QishuiAuth.normalize(cookie) ?? QishuiAuth.cookie else {
            throw MusicError.authFailed("Cookie 格式不正确：需要包含 sessionid=…")
        }
        var components = URLComponents(string: Self.accountEndpoint)!
        components.queryItems = [URLQueryItem(name: "aid", value: "386088")]
        guard let url = components.url else { throw MusicError.badURL("汽水音乐账号") }
        let json = try await http.json(
            url.absoluteString,
            headers: [
                "Accept": "application/json,text/plain,*/*",
                "User-Agent": Self.pcUA,
                "Content-Type": "application/json; charset=utf-8",
                "Cookie": value,
            ]
        )
        let code = Self.intValue(json["status_code"])
        guard code == 0 else {
            let message = (json["status_info"] as? [String: Any])?["status_msg"] as? String
            throw MusicError.authFailed(message ?? "登录状态校验失败（\(code)）")
        }
        let info = json["my_info"] as? [String: Any]
            ?? json["user"] as? [String: Any]
            ?? json
        return QishuiAccount(
            nickname: TextUtils.decodeHTMLEntities(Self.stringValue(info["nickname"]) ?? Self.stringValue(info["name"]) ?? ""),
            isVIP: Self.boolValue(info["is_vip"]),
            vipStage: Self.stringValue(info["vip_stage"]) ?? ""
        )
    }

    private func resolveFromSharePage(trackID: String, expectedSeconds: Double) async throws -> ResolvedAudio? {
        var components = URLComponents(string: Self.shareTrackEndpoint)!
        components.queryItems = [URLQueryItem(name: "track_id", value: trackID)]
        guard let url = components.url else { throw MusicError.badURL("汽水音乐分享页") }
        var headers = webHeaders(referer: "https://music.douyin.com/")
        headers["Accept"] = "text/html,application/xhtml+xml,*/*"
        let html = try await http.text(url.absoluteString, headers: headers)
        return Self.shareAudio(from: html, expectedSeconds: expectedSeconds)
    }

    static func shareAudio(from html: String, expectedSeconds: Double) -> ResolvedAudio? {
        guard let data = Self.extractRouterData(from: html),
              let page = data["loaderData"]?["track_page"],
              let option = page["audioWithLyricsOption"],
              let urlString = option["url"]?.stringValue,
              urlString.hasPrefix("http"),
              let audioURL = URL(string: urlString) else { return nil }
        let listedDuration = option["duration"]?.doubleValue ?? 0
        var stream = option["offsetDuration"]?.doubleValue ?? listedDuration
        let trackSeconds = (page["trackInfo"]?["duration"]?.doubleValue ?? 0) / 1000
        let expected = expectedSeconds > 0 ? expectedSeconds : trackSeconds
        if expected > 0, max(listedDuration, stream) > expected * 10 { stream /= 1000 }
        var audio = ResolvedAudio(
            url: audioURL,
            format: "M4A",
            isPreview: expected <= 0 || !Self.isFullLength(streamSeconds: stream, expectedSeconds: expected),
            headers: ["Referer": "https://music.douyin.com/"],
            isHLS: audioURL.pathExtension.lowercased() == "m3u8"
        )
        if expected.isFinite, expected >= 1, expected < Double(Int.max) {
            audio.expectedDurationSeconds = Int(expected.rounded(.down))
        }
        return audio
    }

    private static func modelCandidates(_ model: [String: Any]?, expectedSeconds: Double) -> [ResolvedAudio] {
        guard let model else { return [] }
        let streamSeconds = (model["video_duration"] as? NSNumber)?.doubleValue ?? 0
        let preview = !isFullLength(streamSeconds: streamSeconds, expectedSeconds: expectedSeconds)
        let videos = (model["video_list"] as? [[String: Any]] ?? [])
            .sorted { qualityScore($0) > qualityScore($1) }
        return videos.compactMap { video in
            guard let value = firstURLString(in: video, keys: ["main_url", "backup_url"]),
                  let url = URL(string: value) else { return nil }
            let meta = video["video_meta"] as? [String: Any]
            let size = int64Value(meta?["size"])
            let format = ((meta?["vtype"] as? String) ?? "m4a").uppercased()
            return ResolvedAudio(url: url, format: format, fileSizeBytes: size > 0 ? size : nil, isPreview: preview)
        }
    }

    private func vodCandidates(_ detail: TrackDetail) async -> [ResolvedAudio] {
        guard let vodURL = detail.vodURL,
              let json = try? await http.json(vodURL, headers: webHeaders(referer: "https://music.douyin.com/", includeSession: false)),
              let data = (json["Result"] as? [String: Any])?["Data"] as? [String: Any],
              let list = data["PlayInfoList"] as? [[String: Any]] else { return [] }
        let sorted = list.sorted { Self.intValue($0["Bitrate"]) > Self.intValue($1["Bitrate"]) }
        return sorted.compactMap { item in
            guard let value = Self.firstURLString(in: item, keys: ["MainPlayUrl", "BackupPlayUrl"]),
                  let url = URL(string: value) else { return nil }
            let duration = (item["Duration"] as? NSNumber)?.doubleValue ?? 0
            let preview = !Self.isFullLength(streamSeconds: duration, expectedSeconds: detail.expectedSeconds)
            let size = Self.int64Value(item["Size"])
            let format = ((item["Format"] as? String) ?? "m4a").uppercased()
            return ResolvedAudio(url: url, format: format, fileSizeBytes: size > 0 ? size : nil, isPreview: preview)
        }
    }

    private static func pickFullLength(_ candidates: [ResolvedAudio]) -> ResolvedAudio? {
        let full = candidates.filter { !$0.isPreview }
        guard let best = full.first else { return nil }
        guard !AppPreferences.preferLossless else { return best }
        return full.first { !isLosslessFormat($0.format) } ?? best
    }

    private static func isLosslessFormat(_ format: String) -> Bool {
        let upper = format.uppercased()
        return upper.contains("FLAC") || upper.contains("SQ") || upper.contains("LOSSLESS") || upper.contains("WAV")
    }

    private static func qualityScore(_ video: [String: Any]) -> Int {
        let meta = video["video_meta"] as? [String: Any] ?? [:]
        let bitrate = intValue(meta["bitrate"] ?? video["bit_rate"])
        return bitrate * 10 + qualityRank(meta["quality"] as? String)
    }

    private static func qualityRank(_ quality: String?) -> Int {
        switch quality?.lowercased() {
        case "highest", "lossless", "hi_res": return 4
        case "higher": return 3
        case "medium": return 2
        case "low": return 1
        default: return 0
        }
    }

    private static func firstURLString(in object: [String: Any], keys: [String]) -> String? {
        for key in keys {
            if let value = object[key] as? String, value.hasPrefix("http") { return value }
        }
        return nil
    }

    private static func isFullLength(streamSeconds: Double, expectedSeconds: Double) -> Bool {
        guard streamSeconds > 0 else { return false }
        guard expectedSeconds > 0 else { return true }
        return streamSeconds >= expectedSeconds * 0.9
    }

    private static func extractRouterData(from html: String) -> LooseValue? {
        guard let marker = html.range(of: #"\b_ROUTER_DATA\s*=\s*\{"#, options: .regularExpression) else { return nil }
        let brace = html.index(before: marker.upperBound)
        guard let object = balancedJSON(in: html, from: brace) else { return nil }
        return try? LooseJSONParser.parse(object)
    }

    private static func balancedJSON(in text: String, from start: String.Index) -> String? {
        var depth = 0
        var inString = false
        var escaped = false
        var index = start
        while index < text.endIndex {
            let character = text[index]
            if inString {
                if escaped {
                    escaped = false
                } else if character == "\\" {
                    escaped = true
                } else if character == "\"" {
                    inString = false
                }
            } else {
                switch character {
                case "\"": inString = true
                case "{": depth += 1
                case "}":
                    depth -= 1
                    if depth == 0 { return String(text[start...index]) }
                default: break
                }
            }
            index = text.index(after: index)
        }
        return nil
    }

    public func lyric(trackID: String) async throws -> String? {
        let json = try await fetchSeoTrack(trackID: trackID)
        guard let lyric = json["lyric"] as? [String: Any],
              let content = lyric["content"] as? String else { return nil }
        let converted = Self.convertKRC(content)
        return converted.isEmpty ? nil : converted
    }

    private func fetchSeoTrack(trackID: String) async throws -> [String: Any] {
        var components = URLComponents(string: Self.seoTrackEndpoint)!
        components.queryItems = [
            URLQueryItem(name: "track_id", value: trackID),
            URLQueryItem(name: "device_platform", value: "web"),
        ]
        guard let url = components.url else { throw MusicError.badURL("汽水音乐歌曲详情") }
        return try await http.json(url.absoluteString, headers: webHeaders(referer: "https://music.douyin.com/"))
    }

    private func webHeaders(referer: String, includeSession: Bool = true) -> [String: String] {
        var headers = [
            "Accept": "application/json,text/plain,*/*",
            "User-Agent": Self.browserUA,
            "Referer": referer,
        ]
        if includeSession, let cookie = QishuiAuth.cookie {
            headers["Cookie"] = cookie
        }
        return headers
    }

    static func convertKRC(_ content: String) -> String {
        var lines: [String] = []
        for rawLine in content.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            guard line.hasPrefix("["), let close = line.firstIndex(of: "]") else { continue }
            let header = line[line.index(after: line.startIndex)..<close]
            let parts = header.split(separator: ",")
            guard parts.count == 2, let startMs = Int(parts[0]) else { continue }
            var text = String(line[line.index(after: close)...])
            text = text.replacingOccurrences(of: "<[^>]*>", with: "", options: .regularExpression)
            text = text.trimmingCharacters(in: .whitespaces)
            guard !text.isEmpty else { continue }
            let minutes = startMs / 60_000
            let seconds = (startMs % 60_000) / 1000
            let centiseconds = (startMs % 1000) / 10
            lines.append(String(format: "[%02d:%02d.%02d]%@", minutes, seconds, centiseconds, text))
        }
        return lines.joined(separator: "\n")
    }

    private static func rank(_ songs: [Song], keyword: String, limit: Int) -> [Song] {
        let query = comparable(keyword)
        guard !query.isEmpty else { return Array(songs.prefix(limit)) }
        let tokens = keyword.split(whereSeparator: { $0.isWhitespace })
            .map { comparable(String($0)) }
            .filter { $0.count >= 2 }
        let scored = songs.enumerated().map { index, song -> (Song, Int, Int) in
            let name = comparable(song.songName)
            let artist = comparable(song.singers)
            let album = comparable(song.album)
            var score = 0
            if name == query { score += 180 }
            else if name.contains(query) { score += 120 }
            else if name.count >= 2 && query.contains(name) { score += 70 }
            if artist == query { score += 150 }
            else if artist.contains(query) { score += 105 }
            if album == query { score += 80 }
            else if !album.isEmpty && album.contains(query) { score += 45 }
            for token in tokens {
                if name.contains(token) { score += 28 }
                if artist.contains(token) { score += 22 }
                if album.contains(token) { score += 10 }
            }
            return (song, index, score)
        }
        let matched = scored.filter { $0.2 > 0 }
        let pool = matched.isEmpty ? scored : matched
        return pool
            .sorted { $0.2 != $1.2 ? $0.2 > $1.2 : $0.1 < $1.1 }
            .prefix(limit)
            .map { $0.0 }
    }

    private static func comparable(_ text: String) -> String {
        let folded = text.folding(
            options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive],
            locale: Locale(identifier: "zh_CN")
        )
        return String(folded.filter { $0.isLetter || $0.isNumber })
    }

    private static func stringValue(_ value: Any?) -> String? {
        if let string = value as? String { return string }
        if let number = value as? NSNumber { return number.stringValue }
        return nil
    }

    private static func intValue(_ value: Any?) -> Int {
        if let number = value as? NSNumber { return number.intValue }
        if let string = value as? String { return Int(string) ?? 0 }
        return 0
    }

    private static func int64Value(_ value: Any?) -> Int64 {
        if let number = value as? NSNumber { return number.int64Value }
        if let string = value as? String { return Int64(string) ?? 0 }
        return 0
    }

    private static func boolValue(_ value: Any?) -> Bool {
        if let bool = value as? Bool { return bool }
        if let number = value as? NSNumber { return number.boolValue }
        if let string = value as? String { return string == "true" || string == "1" }
        return false
    }
}
