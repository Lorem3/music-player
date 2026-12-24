import Foundation

public struct KuwoClient: Sendable {
    private let http: HTTPClient

    public init(http: HTTPClient = .shared) {
        self.http = http
    }

    public func search(keyword: String, limit: Int) async throws -> [Song] {
        var components = URLComponents(string: "https://search.kuwo.cn/r.s")!
        components.queryItems = [
            URLQueryItem(name: "all", value: keyword),
            URLQueryItem(name: "ft", value: "music"),
            URLQueryItem(name: "itemset", value: "web_2013"),
            URLQueryItem(name: "client", value: "kt"),
            URLQueryItem(name: "pn", value: "0"),
            URLQueryItem(name: "rn", value: String(max(limit, 1))),
            URLQueryItem(name: "rformat", value: "json"),
            URLQueryItem(name: "encoding", value: "utf8"),
            URLQueryItem(name: "vipver", value: "1"),
            URLQueryItem(name: "mobi", value: "1"),
            URLQueryItem(name: "issubtitle", value: "1"),
            URLQueryItem(name: "show_copyright_off", value: "1"),
        ]
        guard let url = components.url else { throw MusicError.badURL("酷我搜索") }
        let text = try await http.text(url.absoluteString)
        let root = try LooseJSONParser.parse(text)
        let items = root["abslist"]?.arrayValue ?? []
        return items.compactMap(parseSearchItem)
    }

    private func parseSearchItem(_ item: LooseValue) -> Song? {
        let name = TextUtils.decodeHTMLEntities(item["SONGNAME"]?.stringValue ?? item["NAME"]?.stringValue ?? "")
        guard !name.isEmpty else { return nil }
        let singers = TextUtils.decodeHTMLEntities(item["ARTIST"]?.stringValue ?? "")
        let album = TextUtils.decodeHTMLEntities(item["ALBUM"]?.stringValue ?? "")
        let musicID = item["DC_TARGETID"]?.stringValue
            ?? (item["MUSICRID"]?.stringValue ?? "").replacingOccurrences(of: "MUSIC_", with: "")
        guard !musicID.isEmpty else { return nil }
        let duration = item["DURATION"]?.intValue
        let (format, size, bitrate) = Self.bestMP3Info(from: item["MINFO"]?.stringValue)
        let vipOnly = (item["payInfo"]?["paytype"]?.intValue ?? 0) == 3
        var cover: URL?
        if let short = item["web_albumpic_short"]?.stringValue, !short.isEmpty {
            if short.hasPrefix("http") {
                cover = URL(string: short)
            } else {
                cover = URL(string: "https://img1.kuwo.cn/star/albumcover/\(short)")
            }
            cover = CoverArt.highRes(cover)
        }
        return Song(
            source: .kuwo,
            songName: name,
            singers: singers,
            album: album,
            identifier: musicID,
            format: format,
            fileSizeBytes: size,
            durationSeconds: duration,
            coverURL: cover,
            vipOnly: vipOnly ? true : nil,
            payload: SongPayload(kuwoID: musicID),
            bitrateKbps: bitrate
        )
    }

    public func bang(id: Int, page: Int, limit: Int) async throws -> [Song] {
        var components = URLComponents(string: "https://m.kuwo.cn/newh5app/wapi/api/www/bang/bang/musicList")!
        components.queryItems = [
            URLQueryItem(name: "bangId", value: String(id)),
            URLQueryItem(name: "pn", value: String(max(1, page))),
            URLQueryItem(name: "rn", value: String(max(1, limit))),
        ]
        guard let url = components.url else { throw MusicError.badURL("酷我榜单") }
        let json = try await http.json(url.absoluteString)
        guard let data = json["data"] as? [String: Any],
              let list = data["musicList"] as? [[String: Any]] else {
            return []
        }
        return list.compactMap(Self.parseBangItem)
    }

    private static func parseBangItem(_ item: [String: Any]) -> Song? {
        let name = TextUtils.decodeHTMLEntities(stringValue(item["name"]))
        guard !name.isEmpty else { return nil }
        let musicID = stringValue(item["musicrid"]).replacingOccurrences(of: "MUSIC_", with: "")
        guard !musicID.isEmpty else { return nil }
        let coverString = stringValue(item["pic"])
        let vipOnly = intValue((item["payInfo"] as? [String: Any])?["paytype"]) == 3
        return Song(
            source: .kuwo,
            songName: name,
            singers: TextUtils.decodeHTMLEntities(stringValue(item["artist"])),
            album: TextUtils.decodeHTMLEntities(stringValue(item["album"])),
            identifier: musicID,
            format: "MP3",
            fileSizeBytes: nil,
            durationSeconds: intValue(item["duration"]),
            coverURL: CoverArt.highRes(coverString.hasPrefix("http") ? URL(string: coverString) : nil),
            vipOnly: vipOnly ? true : nil,
            payload: SongPayload(kuwoID: musicID)
        )
    }

    public func playlist(id: String, maxSongs: Int = 1000) async throws -> [Song] {
        var songs: [Song] = []
        var page = 1
        while songs.count < maxSongs {
            let url = "https://m.kuwo.cn/newh5app/wapi/api/www/playlist/playListInfo?pid=\(id)&pn=\(page)&rn=100"
            let json = try await http.json(url)
            guard let data = json["data"] as? [String: Any],
                  let list = data["musicList"] as? [[String: Any]], !list.isEmpty else { break }
            for item in list {
                guard let song = Self.parsePlaylistItem(item) else { continue }
                songs.append(song)
                if songs.count >= maxSongs { break }
            }
            let total = (data["total"] as? NSNumber)?.intValue ?? 0
            if songs.count >= total || list.count < 100 { break }
            page += 1
            if page > 20 { break }
        }
        return songs
    }

    private static func parsePlaylistItem(_ item: [String: Any]) -> Song? {
        let name = item["name"] as? String ?? ""
        guard !name.isEmpty else { return nil }
        let musicID = (item["musicrid"] as? String ?? "").replacingOccurrences(of: "MUSIC_", with: "")
        guard !musicID.isEmpty else { return nil }
        let singers = item["artist"] as? String ?? ""
        let album = item["album"] as? String ?? ""
        let duration = (item["duration"] as? NSNumber)?.intValue
        let coverString = item["pic"] as? String ?? item["pic120"] as? String ?? item["albumpic"] as? String ?? ""
        let payType = (item["payInfo"] as? [String: Any])?["paytype"]
        let vipOnly = intValue(payType) == 3
        return Song(
            source: .kuwo,
            songName: TextUtils.decodeHTMLEntities(name),
            singers: TextUtils.decodeHTMLEntities(singers),
            album: TextUtils.decodeHTMLEntities(album),
            identifier: musicID,
            format: "MP3",
            fileSizeBytes: nil,
            durationSeconds: duration,
            coverURL: CoverArt.highRes(coverString.hasPrefix("http") ? URL(string: coverString) : nil),
            vipOnly: vipOnly ? true : nil,
            payload: SongPayload(kuwoID: musicID)
        )
    }

    public func resolveDownload(kuwoID: String) async throws -> ResolvedAudio {
        // 第三方解析接口可拿到完整音轨（FLAC/高码率 MP3），官方 anti.s 对会员歌曲常只返回试听片段
        for level in ["lossless", "exhigh"] {
            if let audio = try? await haitangwResolve(kuwoID: kuwoID, level: level) {
                return audio
            }
            if let audio = try? await nxinxzResolve(kuwoID: kuwoID, level: level) {
                return audio
            }
        }
        let url = "https://antiserver.kuwo.cn/anti.s?type=convert_url&format=mp3&response=url&rid=MUSIC_\(kuwoID)"
        if let text = try? await http.text(url), text.hasPrefix("http"),
           let result = URL(string: text.trimmingCharacters(in: .whitespacesAndNewlines)) {
            return ResolvedAudio(url: result, format: "MP3", fileSizeBytes: nil)
        }
        throw MusicError.noDownloadURL("酷我 \(kuwoID) 可能需要会员或无版权")
    }

    private func haitangwResolve(kuwoID: String, level: String) async throws -> ResolvedAudio {
        let url = "https://musicapi.haitangw.net/music/kw.php?id=\(kuwoID)&level=\(level)&type=json"
        let json = try await http.json(url)
        guard Self.intValue(json["code"]) == 200,
              let data = json["data"] as? [String: Any],
              let urlString = data["url"] as? String,
              urlString.hasPrefix("http"),
              let audioURL = URL(string: urlString) else {
            throw MusicError.noDownloadURL("酷我第三方接口未返回地址")
        }
        return ResolvedAudio(url: audioURL, format: Self.formatFromURL(audioURL), fileSizeBytes: nil)
    }

    private func nxinxzResolve(kuwoID: String, level: String) async throws -> ResolvedAudio {
        let url = "https://music.nxinxz.com/kw.php?id=\(kuwoID)&level=\(level)&type=json"
        let json = try await http.json(url)
        guard Self.intValue(json["code"]) == 200,
              let data = json["data"] as? [String: Any],
              let urlString = data["url"] as? String,
              urlString.hasPrefix("http"),
              let audioURL = URL(string: urlString) else {
            throw MusicError.noDownloadURL("酷我第三方接口未返回地址")
        }
        return ResolvedAudio(url: audioURL, format: Self.formatFromURL(audioURL), fileSizeBytes: nil)
    }

    private static func formatFromURL(_ url: URL) -> String {
        let ext = url.pathExtension.lowercased()
        return ext.isEmpty ? "MP3" : ext.uppercased()
    }

    private static func stringValue(_ value: Any?) -> String {
        if let string = value as? String { return string }
        if let number = value as? NSNumber { return number.stringValue }
        return ""
    }

    private static func intValue(_ value: Any?) -> Int {
        if let number = value as? NSNumber { return number.intValue }
        if let string = value as? String { return Int(string) ?? 0 }
        return 0
    }

    public func lyric(kuwoID: String) async throws -> String? {
        let params = "user=12345,web,web,web&requester=localhost&req=1&rid=MUSIC_\(kuwoID)&lrcx=1"
        let encoded = TextUtils.xor(Data(params.utf8), key: Data("yeelion".utf8)).base64EncodedString()
        let url = "https://newlyric.kuwo.cn/newlyric.lrc?\(encoded.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? encoded)"
        guard let raw = try? await http.data(url), raw.starts(with: Data("tp=content".utf8)) else { return nil }
        guard let separator = raw.range(of: Data("\r\n\r\n".utf8)) else { return nil }
        let payload = raw.subdata(in: separator.upperBound..<raw.count)
        guard let decompressed = TextUtils.zlibDecompress(payload),
              let base64 = String(data: decompressed, encoding: .utf8),
              let wrapped = Data(base64Encoded: base64.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            return nil
        }
        let decrypted = TextUtils.xor(wrapped, key: Data("yeelion".utf8))
        guard let text = TextUtils.decodeGB18030(decrypted) ?? String(data: decrypted, encoding: .utf8) else {
            return nil
        }
        let cleaned = TextUtils.stripLRCWordTags(text)
        return cleaned.isEmpty ? nil : cleaned
    }

    private static func bestMP3Info(from minfo: String?) -> (String, Int64?, Int?) {
        guard let minfo, !minfo.isEmpty else { return ("未知", nil, nil) }
        var bestBitrate = -1
        var bestSize: Int64?
        for entry in minfo.split(separator: ";") {
            var format = ""
            var bitrate = 0
            var size: Int64?
            for pair in entry.split(separator: ",") {
                let parts = pair.split(separator: ":", maxSplits: 1)
                guard parts.count == 2 else { continue }
                let key = parts[0].trimmingCharacters(in: .whitespaces)
                let value = parts[1].trimmingCharacters(in: .whitespaces)
                switch key {
                case "format": format = value.lowercased()
                case "bitrate": bitrate = Int(Double(value) ?? 0)
                case "size": size = parseSize(value)
                default: break
                }
            }
            if format == "mp3" && bitrate > bestBitrate {
                bestBitrate = bitrate
                bestSize = size
            }
        }
        if bestBitrate >= 0 { return ("MP3", bestSize, bestBitrate > 0 ? bestBitrate : nil) }
        return ("未知", nil, nil)
    }

    private static func parseSize(_ text: String) -> Int64? {
        let lower = text.lowercased().replacingOccurrences(of: " ", with: "")
        let multipliers: [(String, Double)] = [("gb", 1024 * 1024 * 1024), ("mb", 1024 * 1024), ("kb", 1024), ("b", 1)]
        for (suffix, multiplier) in multipliers {
            if lower.hasSuffix(suffix) {
                let numberText = String(lower.dropLast(suffix.count))
                if let value = Double(numberText) {
                    return Int64(value * multiplier)
                }
            }
        }
        return Int64(Double(lower) ?? 0)
    }
}
