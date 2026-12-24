import Foundation

public struct MiguClient: Sendable {
    private let http: HTTPClient

    public init(http: HTTPClient = .shared) {
        self.http = http
    }

    private var headers: [String: String] {
        [
            "Accept": "application/json, text/plain, */*",
            "Origin": "https://h5.nf.migu.cn",
            "Referer": "https://h5.nf.migu.cn/",
            "ua": "Android_migu",
            "version": "6.8.8",
            "channel": "014021I",
            "subchannel": "014021I",
        ]
    }

    public func search(keyword: String, limit: Int) async throws -> [Song] {
        var components = URLComponents(string: "https://c.musicapp.migu.cn/v1.0/content/search_all.do")!
        components.queryItems = [
            URLQueryItem(name: "text", value: keyword),
            URLQueryItem(name: "pageNo", value: "1"),
            URLQueryItem(name: "pageSize", value: String(max(limit, 1))),
            URLQueryItem(name: "isCopyright", value: "1"),
            URLQueryItem(name: "sort", value: "1"),
            URLQueryItem(
                name: "searchSwitch",
                value: "{\"song\":1,\"album\":0,\"singer\":0,\"tagSong\":1,\"mvSong\":0,\"bestShow\":1}"
            ),
        ]
        guard let url = components.url else { throw MusicError.badURL("咪咕搜索") }
        let (data, response) = try await http.request(url, headers: headers)
        guard let json = MiguCrypto.json(data, signature: (response as? HTTPURLResponse)?.value(forHTTPHeaderField: "signature")),
              let songResult = json["songResultData"] as? [String: Any],
              let items = songResult["result"] as? [[String: Any]] else {
            throw MusicError.parseFailed("咪咕搜索返回无法解析")
        }
        return items.compactMap(Self.parseSearchItem).prefix(max(limit, 1)).map { $0 }
    }

    private static func parseSearchItem(_ item: [String: Any]) -> Song? {
        guard let contentID = string(item["contentId"]), let copyrightID = string(item["copyrightId"]) else {
            return nil
        }
        let name = TextUtils.decodeHTMLEntities(string(item["name"]) ?? string(item["songName"]) ?? "")
        guard !name.isEmpty else { return nil }
        let singers = (item["singers"] as? [[String: Any]] ?? item["singerList"] as? [[String: Any]] ?? [])
            .compactMap { string($0["name"]) }
            .joined(separator: "/")
        var album = string(item["album"]) ?? ""
        if album.isEmpty {
            album = (item["albums"] as? [[String: Any]] ?? [])
                .compactMap { string($0["name"]) }
                .joined(separator: "/")
        }
        var cover: URL?
        if let imgItems = item["imgItems"] as? [[String: Any]], let last = imgItems.last, let path = string(last["img"]) {
            cover = coverURL(path)
        }
        if cover == nil {
            cover = ["img3", "img2", "img1"].lazy.compactMap { string(item[$0]) }.first.flatMap(coverURL)
        }
        let formats = Self.formats(from: item)
        // 未登录时无损通常会被降级为 MP3，列表以实际可达的 MP3 档位展示，避免虚标无损。
        let best = formats.filter { $0.ext == "MP3" }.max { $0.formatRank < $1.formatRank }
            ?? formats.max { $0.size ?? 0 < $1.size ?? 0 }
        let encodedFormats = formats
            .map { "\($0.formatType):\($0.resourceType):\($0.size.map(String.init) ?? "")" }
            .joined(separator: "|")
        let duration = int(item["duration"]) ?? int(item["length"])
        return Song(
            source: .migu,
            songName: name,
            singers: TextUtils.decodeHTMLEntities(singers),
            album: TextUtils.decodeHTMLEntities(album),
            identifier: contentID,
            format: best?.ext ?? "MP3",
            fileSizeBytes: best?.size,
            durationSeconds: duration,
            coverURL: cover,
            payload: SongPayload(extra: [
                "copyrightId": copyrightID,
                "toneFlag": best?.formatType ?? "",
                "formats": encodedFormats,
            ]),
            quality: best?.quality,
            bitrateKbps: best?.bitrateKbps
        )
    }

    fileprivate struct AudioFormat {
        let formatType: String
        let resourceType: String
        let size: Int64?
        let ext: String
        let quality: AudioQuality
        let bitrateKbps: Int?
    }

    private static func formats(from item: [String: Any]) -> [AudioFormat] {
        let lists = (item["rateFormats"] as? [[String: Any]] ?? [])
            + (item["newRateFormats"] as? [[String: Any]] ?? [])
            + (item["audioFormats"] as? [[String: Any]] ?? [])
        return lists.compactMap { meta in
            guard let formatType = string(meta["formatType"]), formatType.uppercased() != "Z3D",
                  let resourceType = string(meta["resourceType"]) else { return nil }
            let sizeText = string(meta["size"]) ?? string(meta["androidSize"]) ?? string(meta["iosSize"])
            let size = sizeText.flatMap(parseSize)
            let (quality, ext) = qualityInfo(formatType)
            let explicitBitrate = int(meta["bitrate"]).flatMap { $0 > 0 ? $0 : nil }
            let bitrate = explicitBitrate
                ?? (formatType.uppercased() == "HQ" ? 320 : (formatType.uppercased() == "PQ" ? 128 : nil))
            return AudioFormat(
                formatType: formatType.uppercased(),
                resourceType: resourceType,
                size: size,
                ext: ext,
                quality: quality,
                bitrateKbps: bitrate
            )
        }
    }

    private static func qualityInfo(_ formatType: String) -> (AudioQuality, String) {
        switch formatType.uppercased() {
        case "ZQ24", "ZQ32": return (.hiRes, "FLAC")
        case "SQ", "ZQ": return (.lossless, "FLAC")
        case "HQ": return (.high, "MP3")
        case "PQ": return (.standard, "MP3")
        default: return (.low, "MP3")
        }
    }

    public func resolveDownload(
        contentID: String,
        copyrightID: String,
        formats encodedFormats: String? = nil,
        fallbackFormat: String? = nil
    ) async throws -> ResolvedAudio {
        var candidates = Self.decodeFormats(encodedFormats)
        if let fallbackFormat, !fallbackFormat.isEmpty,
           !candidates.contains(where: { $0.formatType == fallbackFormat.uppercased() }) {
            let (quality, ext) = Self.qualityInfo(fallbackFormat)
            candidates.append(AudioFormat(
                formatType: fallbackFormat.uppercased(),
                resourceType: "2",
                size: nil,
                ext: ext,
                quality: quality,
                bitrateKbps: nil
            ))
        }
        if candidates.isEmpty {
            candidates = ["ZQ24", "SQ", "HQ", "PQ"].map { toneFlag in
                let (quality, ext) = Self.qualityInfo(toneFlag)
                return AudioFormat(formatType: toneFlag, resourceType: "2", size: nil, ext: ext, quality: quality, bitrateKbps: nil)
            }
        }
        var lastError: Error?
        var downgraded: ResolvedAudio?
        for format in Self.ordered(candidates) {
            do {
                let audio = try await listenURL(contentID: contentID, copyrightID: copyrightID, format: format)
                let probe = try await DownloadPreflight.probe(audio, http: http)
                let resolved = Self.corrected(audio, probe: probe, requested: format)
                if resolved.format.caseInsensitiveCompare(format.ext) == .orderedSame {
                    return resolved
                }
                if downgraded == nil { downgraded = resolved }
            } catch {
                lastError = error
            }
        }
        if let downgraded { return downgraded }
        throw lastError ?? MusicError.noDownloadURL("咪咕暂无可用下载地址")
    }

    private static func corrected(_ audio: ResolvedAudio, probe: DownloadPreflight.Probe, requested: AudioFormat) -> ResolvedAudio {
        let type = probe.contentType?.lowercased() ?? ""
        let isMP3 = type.contains("mpeg") || type.contains("mp3")
        let isFLAC = type.contains("flac")
        let format = isMP3 ? "MP3" : (isFLAC ? "FLAC" : requested.ext)
        let quality: AudioQuality?
        if isMP3 {
            quality = requested.formatType == "PQ" ? .standard : .high
        } else {
            quality = requested.quality
        }
        return ResolvedAudio(
            url: audio.url,
            format: format,
            fileSizeBytes: probe.contentLength ?? audio.fileSizeBytes,
            headers: audio.headers,
            expiresAt: audio.expiresAt,
            quality: quality
        )
    }

    private static func decodeFormats(_ encoded: String?) -> [AudioFormat] {
        guard let encoded, !encoded.isEmpty else { return [] }
        return encoded.split(separator: "|").compactMap { entry in
            let parts = entry.split(separator: ":", omittingEmptySubsequences: false)
            guard parts.count >= 2 else { return nil }
            let formatType = String(parts[0]).uppercased()
            let resourceType = String(parts[1])
            guard !formatType.isEmpty, !resourceType.isEmpty, formatType != "Z3D" else { return nil }
            let size = parts.count >= 3 ? Int64(String(parts[2])) : nil
            let (quality, ext) = qualityInfo(formatType)
            return AudioFormat(
                formatType: formatType,
                resourceType: resourceType,
                size: size,
                ext: ext,
                quality: quality,
                bitrateKbps: nil
            )
        }
    }

    private static func ordered(_ formats: [AudioFormat]) -> [AudioFormat] {
        let unique = formats.reduce(into: [String: AudioFormat]()) { result, format in
            let key = "\(format.formatType)|\(format.resourceType)"
            if result[key] == nil { result[key] = format }
        }.values
        let lossless = unique.filter { $0.ext == "FLAC" }.sorted { $0.formatRank > $1.formatRank }
        let lossy = unique.filter { $0.ext != "FLAC" }.sorted { $0.formatRank > $1.formatRank }
        return AppPreferences.preferLossless ? lossless + lossy : lossy + lossless
    }

    private func listenURL(contentID: String, copyrightID: String, format: AudioFormat) async throws -> ResolvedAudio {
        var components = URLComponents(string: "https://c.musicapp.migu.cn/strategy/listen-url/h5/v2.4")!
        components.queryItems = [
            URLQueryItem(name: "contentId", value: contentID),
            URLQueryItem(name: "copyrightId", value: copyrightID),
            URLQueryItem(name: "resourceType", value: format.resourceType),
            URLQueryItem(name: "netType", value: "01"),
            URLQueryItem(name: "toneFlag", value: format.formatType),
            URLQueryItem(name: "scene", value: ""),
            URLQueryItem(name: "lowerQualityContentId", value: contentID),
        ]
        guard let url = components.url else { throw MusicError.badURL("咪咕取流") }
        var requestHeaders = headers
        requestHeaders["Content-Type"] = "application/json;charset=UTF-8"
        requestHeaders["birth"] = "h5page"
        requestHeaders["signature"] = "1"
        let (data, response) = try await http.request(url, headers: requestHeaders)
        let json = MiguCrypto.json(data, signature: (response as? HTTPURLResponse)?.value(forHTTPHeaderField: "signature")) ?? [:]
        let payload = json["data"] as? [String: Any] ?? [:]
        var urlString = Self.string(payload["url"]) ?? ""
        if urlString.isEmpty {
            urlString = "https://app.pd.nf.migu.cn/MIGUM3.0/v1.0/content/sub/listenSong.do?channel=mx&copyrightId=\(copyrightID)&contentId=\(contentID)&toneFlag=\(format.formatType)&resourceType=\(format.resourceType)&userId=15548614588710179085069&netType=00"
        }
        if let range = urlString.range(of: "MP3_128_16_Stero") {
            urlString.replaceSubrange(range, with: "MP3_320_16_Stero")
        }
        guard let audioURL = URL(string: urlString), urlString.hasPrefix("http") else {
            throw MusicError.noDownloadURL("咪咕未返回下载地址")
        }
        let expires = (payload["expire"] as? NSNumber)?.doubleValue ?? (payload["expires"] as? NSNumber)?.doubleValue
        return ResolvedAudio(
            url: audioURL,
            format: format.ext,
            fileSizeBytes: format.size,
            headers: ["User-Agent": HTTPClient.userAgent, "Referer": "https://h5.nf.migu.cn/"],
            expiresAt: expires.map { Date().addingTimeInterval($0) },
            quality: format.quality
        )
    }

    public func lyric(contentID: String, copyrightID: String, lyricURL: String? = nil) async throws -> String? {
        var urlString = lyricURL ?? ""
        if urlString.isEmpty {
            var components = URLComponents(string: "https://app.c.nf.migu.cn/MIGUM3.0/strategy/pc/listen/v1.0")!
            components.queryItems = [
                URLQueryItem(name: "scene", value: ""),
                URLQueryItem(name: "netType", value: "01"),
                URLQueryItem(name: "resourceType", value: "2"),
                URLQueryItem(name: "copyrightId", value: copyrightID),
                URLQueryItem(name: "contentId", value: contentID),
                URLQueryItem(name: "toneFlag", value: "PQ"),
            ]
            guard let url = components.url,
                  let (data, response) = try? await http.request(url, headers: headers),
                  let json = MiguCrypto.json(data, signature: (response as? HTTPURLResponse)?.value(forHTTPHeaderField: "signature")),
                  let lrc = (json["data"] as? [String: Any]).flatMap({ Self.string($0["lrcUrl"]) }) else {
                return nil
            }
            urlString = lrc
        }
        if !urlString.hasPrefix("http"), let url = URL(string: urlString, relativeTo: URL(string: "https://d.musicapp.migu.cn")) {
            urlString = url.absoluteString
        }
        let text = try await http.text(urlString, headers: ["Referer": "https://y.migu.cn/"])
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private static func coverURL(_ path: String) -> URL? {
        if path.hasPrefix("http") { return CoverArt.highRes(URL(string: path)) }
        return CoverArt.highRes(URL(string: path, relativeTo: URL(string: "https://d.musicapp.migu.cn")))
    }

    private static func parseSize(_ text: String) -> Int64? {
        let upper = text.trimmingCharacters(in: .whitespaces).uppercased()
        let multiplier: Double
        let numberText: String
        if upper.hasSuffix("KB") {
            multiplier = 1024
            numberText = String(upper.dropLast(2))
        } else if upper.hasSuffix("MB") {
            multiplier = 1024 * 1024
            numberText = String(upper.dropLast(2))
        } else if upper.hasSuffix("GB") {
            multiplier = 1024 * 1024 * 1024
            numberText = String(upper.dropLast(2))
        } else {
            multiplier = 1
            numberText = upper
        }
        guard let value = Double(numberText.trimmingCharacters(in: .whitespaces)), value > 0 else { return nil }
        return Int64(value * multiplier)
    }

    private static func string(_ value: Any?) -> String? {
        if let text = value as? String, !text.isEmpty { return text }
        if let number = value as? NSNumber { return number.stringValue }
        return nil
    }

    private static func int(_ value: Any?) -> Int? {
        if let number = value as? NSNumber { return number.intValue }
        if let text = value as? String { return Int(Double(text) ?? 0) }
        return nil
    }
}

fileprivate extension MiguClient.AudioFormat {
    var formatRank: Int {
        switch formatType {
        case "ZQ32": return 7
        case "ZQ24": return 6
        case "ZQ": return 5
        case "SQ": return 4
        case "HQ": return 3
        case "PQ": return 2
        default: return 1
        }
    }
}