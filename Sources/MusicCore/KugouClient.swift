import Foundation
import CryptoKit

public struct KugouClient: Sendable {
    private let http: HTTPClient

    public init(http: HTTPClient = .shared) {
        self.http = http
    }

    public func search(keyword: String, limit: Int) async throws -> [Song] {
        var components = URLComponents(string: "https://songsearch.kugou.com/song_search_v2")!
        components.queryItems = [
            URLQueryItem(name: "keyword", value: keyword),
            URLQueryItem(name: "page", value: "1"),
            URLQueryItem(name: "pagesize", value: String(max(limit, 1))),
            URLQueryItem(name: "platform", value: "WebFilter"),
            URLQueryItem(name: "userid", value: "0"),
            URLQueryItem(name: "clientver", value: "2000"),
            URLQueryItem(name: "format", value: "json"),
        ]
        guard let url = components.url else { throw MusicError.badURL("酷狗搜索") }
        let json = try await http.json(url.absoluteString)
        guard let data = json["data"] as? [String: Any],
              let lists = data["lists"] as? [[String: Any]] else {
            return []
        }
        return lists.compactMap(Self.parseSearchItem)
    }

    public func rank(id: Int, page: Int, limit: Int) async throws -> [Song] {
        var components = URLComponents(string: "https://mobiles.kugou.com/api/v3/rank/song")!
        components.queryItems = [
            URLQueryItem(name: "rankid", value: String(id)),
            URLQueryItem(name: "page", value: String(max(1, page))),
            URLQueryItem(name: "pagesize", value: String(max(1, limit))),
            URLQueryItem(name: "version", value: "8000"),
        ]
        guard let url = components.url else { throw MusicError.badURL("酷狗榜单") }
        let json = try await http.json(url.absoluteString)
        guard let data = json["data"] as? [String: Any],
              let list = data["info"] as? [[String: Any]] else {
            return []
        }
        return list.compactMap(Self.parseRankItem)
    }

    private static func parseRankItem(_ item: [String: Any]) -> Song? {
        let filename = stringValue(item["filename"])
        guard !filename.isEmpty else { return nil }
        let hash = stringValue(item["hash"])
        guard !hash.isEmpty else { return nil }
        var singers = ""
        var name = filename
        if let range = filename.range(of: " - ") {
            singers = String(filename[..<range.lowerBound])
            name = String(filename[range.upperBound...])
        }
        let sqHash = stringValue(item["sqhash"])
        let hash320 = stringValue(item["320hash"])
        let freeSQ = intValue(item["sqprivilege"]) == 0 && !sqHash.isEmpty
        let free320 = intValue(item["320privilege"]) == 0 && !hash320.isEmpty
        var format = "MP3"
        var size = int64Value(item["filesize"])
        if freeSQ {
            format = "FLAC"
            size = int64Value(item["sqfilesize"])
        } else if free320 {
            size = int64Value(item["320filesize"])
        }
        var cover: URL?
        if let trans = item["trans_param"] as? [String: Any],
           let coverString = trans["union_cover"] as? String, !coverString.isEmpty {
            cover = CoverArt.highRes(URL(string: coverString
                .replacingOccurrences(of: "{size}", with: "1080")
                .replacingOccurrences(of: "http://", with: "https://")))
        }
        return Song(
            source: .kugou,
            songName: TextUtils.decodeHTMLEntities(name),
            singers: TextUtils.decodeHTMLEntities(singers.replacingOccurrences(of: "、", with: "/")),
            album: TextUtils.decodeHTMLEntities(stringValue(item["remark"])),
            identifier: hash,
            format: format,
            fileSizeBytes: size,
            durationSeconds: intValue(item["duration"]),
            coverURL: cover,
            payload: SongPayload(
                kugouHash: hash,
                kugouSQHash: freeSQ ? sqHash : nil,
                kugouHQHash: free320 ? hash320 : nil,
                kugouAlbumID: stringValue(item["album_id"])
            ),
            bitrateKbps: freeSQ ? nil : (free320 ? 320 : nil)
        )
    }

    public func playlist(id: String, maxSongs: Int = 1000) async throws -> [Song] {
        var songs: [Song] = []
        var page = 1
        while songs.count < maxSongs {
            let url = "https://mobiles.kugou.com/api/v3/special/song?specialid=\(id)&page=\(page)&pagesize=100&version=8000"
            let json = try await http.json(url)
            guard let data = json["data"] as? [String: Any],
                  let list = data["info"] as? [[String: Any]], !list.isEmpty else { break }
            for item in list {
                guard let song = Self.parsePlaylistItem(item) else { continue }
                songs.append(song)
                if songs.count >= maxSongs { break }
            }
            let total = Self.intValue(data["total"])
            if songs.count >= total || list.count < 100 { break }
            page += 1
            if page > 30 { break }
        }
        return songs
    }

    private static func parseSearchItem(_ item: [String: Any]) -> Song? {
        let name = stringValue(item["SongName"])
        guard !name.isEmpty else { return nil }
        let hash = stringValue(item["FileHash"])
        guard !hash.isEmpty else { return nil }
        let singers = stringValue(item["SingerName"]).replacingOccurrences(of: "、", with: "/")
        let album = stringValue(item["AlbumName"])
        let duration = intValue(item["Duration"])
        let albumID = stringValue(item["AlbumID"])
        let sqHash = stringValue(item["SQFileHash"])
        let hqHash = stringValue(item["HQFileHash"])
        let sqPrivilege = intValue(item["SQPrivilege"])
        let hqPrivilege = intValue(item["HQPrivilege"])
        let freeSQ = sqPrivilege == 0 && !sqHash.isEmpty
        let freeHQ = hqPrivilege == 0 && !hqHash.isEmpty
        var format = "MP3"
        var size = int64Value(item["FileSize"])
        if freeSQ {
            format = "FLAC"
            size = int64Value(item["SQFileSize"])
        }
        var cover: URL?
        let image = stringValue(item["Image"])
        if !image.isEmpty {
            let urlString = image.replacingOccurrences(of: "{size}", with: "1080").replacingOccurrences(of: "http://", with: "https://")
            cover = CoverArt.highRes(URL(string: urlString))
        }
        return Song(
            source: .kugou,
            songName: TextUtils.decodeHTMLEntities(name),
            singers: TextUtils.decodeHTMLEntities(singers),
            album: TextUtils.decodeHTMLEntities(album),
            identifier: hash,
            format: format,
            fileSizeBytes: size,
            durationSeconds: duration,
            coverURL: cover,
            payload: SongPayload(
                kugouHash: hash,
                kugouSQHash: freeSQ ? sqHash : nil,
                kugouHQHash: freeHQ ? hqHash : nil,
                kugouAlbumID: albumID.isEmpty ? nil : albumID
            ),
            bitrateKbps: freeSQ ? nil : (freeHQ ? 320 : nil)
        )
    }

    private static func parsePlaylistItem(_ item: [String: Any]) -> Song? {
        let filename = stringValue(item["filename"])
        guard !filename.isEmpty else { return nil }
        let hash = stringValue(item["hash"])
        guard !hash.isEmpty else { return nil }
        var singers = ""
        var name = filename
        if let range = filename.range(of: " - ") {
            singers = String(filename[..<range.lowerBound])
            name = String(filename[range.upperBound...])
        }
        let duration = intValue(item["duration"])
        let sqHash = stringValue(item["sqhash"])
        let hash320 = stringValue(item["320hash"])
        let sqPrivilege = intValue(item["sqprivilege"])
        let privilege320 = intValue(item["320privilege"])
        let freeSQ = sqPrivilege == 0 && !sqHash.isEmpty
        let free320 = privilege320 == 0 && !hash320.isEmpty
        var format = "MP3"
        var size = int64Value(item["filesize"])
        if freeSQ {
            format = "FLAC"
            size = int64Value(item["sqfilesize"])
        } else if free320 {
            size = int64Value(item["320filesize"])
        }
        var cover: URL?
        if let trans = item["trans_param"] as? [String: Any],
           let coverString = trans["union_cover"] as? String, !coverString.isEmpty {
            cover = CoverArt.highRes(URL(string: coverString.replacingOccurrences(of: "http://", with: "https://")))
        }
        return Song(
            source: .kugou,
            songName: TextUtils.decodeHTMLEntities(name),
            singers: TextUtils.decodeHTMLEntities(singers),
            album: "",
            identifier: hash,
            format: format,
            fileSizeBytes: size,
            durationSeconds: duration,
            coverURL: cover,
            payload: SongPayload(
                kugouHash: hash,
                kugouSQHash: freeSQ ? sqHash : nil,
                kugouHQHash: free320 ? hash320 : nil,
                kugouAlbumID: stringValue(item["album_id"])
            ),
            bitrateKbps: freeSQ ? nil : (free320 ? 320 : nil)
        )
    }

    public func resolveDownload(payload: SongPayload) async throws -> ResolvedAudio {
        var candidates: [String] = []
        if AppPreferences.preferLossless {
            if let sq = payload.kugouSQHash { candidates.append(sq) }
            if let hq = payload.kugouHQHash { candidates.append(hq) }
        } else {
            if let hq = payload.kugouHQHash { candidates.append(hq) }
            if let sq = payload.kugouSQHash { candidates.append(sq) }
        }
        if let hash = payload.kugouHash { candidates.append(hash) }
        var tried = Set<String>()
        for hash in candidates where !tried.contains(hash) {
            tried.insert(hash)
            if let audio = try? await trackerResolve(hash: hash) {
                return audio
            }
        }
        if let hash = payload.kugouHash, let audio = try? await playInfoResolve(hash: hash) {
            return audio
        }
        throw MusicError.noDownloadURL("酷狗歌曲可能需要会员或无版权")
    }

    private func trackerResolve(hash: String) async throws -> ResolvedAudio {
        let key = Self.md5(hash + "kgcloudv2")
        let url = "https://trackercdn.kugou.com/i/v2/?key=\(key)&hash=\(hash)&appid=1005&pid=2&cmd=25&behavior=play"
        let json = try await http.json(url)
        guard Self.intValue(json["status"]) == 1,
              let list = json["url"] as? [String], let first = list.first,
              let audioURL = URL(string: first) else {
            throw MusicError.noDownloadURL("酷狗未返回播放地址")
        }
        let ext = Self.stringValue(json["extName"])
        return ResolvedAudio(
            url: audioURL,
            format: (ext.isEmpty ? "mp3" : ext).uppercased(),
            fileSizeBytes: Self.int64Value(json["fileSize"])
        )
    }

    private func playInfoResolve(hash: String) async throws -> ResolvedAudio {
        let url = "https://m.kugou.com/app/i/getSongInfo.php?cmd=playInfo&hash=\(hash)"
        let json = try await http.json(url)
        let urlString = Self.stringValue(json["url"])
        guard urlString.hasPrefix("http"), let audioURL = URL(string: urlString) else {
            throw MusicError.noDownloadURL("酷狗未返回播放地址")
        }
        let ext = Self.stringValue(json["extName"])
        return ResolvedAudio(
            url: audioURL,
            format: (ext.isEmpty ? "mp3" : ext).uppercased(),
            fileSizeBytes: Self.int64Value(json["fileSize"])
        )
    }

    public func lyric(songName: String, duration: Int?, hash: String) async throws -> String? {
        var components = URLComponents(string: "https://krcs.kugou.com/search")!
        components.queryItems = [
            URLQueryItem(name: "ver", value: "1"),
            URLQueryItem(name: "man", value: "yes"),
            URLQueryItem(name: "client", value: "mobi"),
            URLQueryItem(name: "keyword", value: TextUtils.coreTitle(songName)),
            URLQueryItem(name: "duration", value: String(duration ?? 0)),
            URLQueryItem(name: "hash", value: hash),
        ]
        guard let searchURL = components.url else { return nil }
        let json = try await http.json(searchURL.absoluteString)
        guard let candidates = json["candidates"] as? [[String: Any]],
              let first = candidates.first,
              let identifier = first["id"] as? String,
              let accessKey = first["accesskey"] as? String else {
            return nil
        }
        var downloadComponents = URLComponents(string: "https://lyrics.kugou.com/download")!
        downloadComponents.queryItems = [
            URLQueryItem(name: "ver", value: "1"),
            URLQueryItem(name: "client", value: "pc"),
            URLQueryItem(name: "id", value: identifier),
            URLQueryItem(name: "accesskey", value: accessKey),
            URLQueryItem(name: "fmt", value: "lrc"),
            URLQueryItem(name: "charset", value: "utf8"),
        ]
        guard let downloadURL = downloadComponents.url else { return nil }
        let result = try await http.json(downloadURL.absoluteString)
        guard let content = result["content"] as? String, !content.isEmpty,
              let data = Data(base64Encoded: content),
              let text = String(data: data, encoding: .utf8) else {
            return nil
        }
        return text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : text
    }

    private static func md5(_ input: String) -> String {
        let digest = Insecure.MD5.hash(data: Data(input.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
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

    private static func int64Value(_ value: Any?) -> Int64? {
        if let number = value as? NSNumber { return number.int64Value }
        if let string = value as? String, let parsed = Int64(string) { return parsed }
        return nil
    }
}
