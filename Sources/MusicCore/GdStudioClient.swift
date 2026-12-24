import Foundation

/// GD 音乐台（第三方聚合）：单一接口聚合多个平台，签名使用 crc32(urlEncode(id))。
public struct GdStudioClient: Sendable {
    private static let api = "https://music-api.gdstudio.xyz/api.php"
    private static let referer = "https://music.gdstudio.xyz/"

    private let http: HTTPClient

    public init(http: HTTPClient = .shared) {
        self.http = http
    }

    public func search(keyword: String, limit: Int) async throws -> [Song] {
        let encoded = Self.encode(keyword)
        let signature = Self.signature(encoded)
        var songs: [Song] = []
        for origin in ["netease", "joox", "bilibili"] {
            let url = "\(Self.api)?types=search&count=\(max(limit, 5))&pages=1&source=\(origin)&name=\(encoded)&s=\(signature)"
            let data = try await http.data(url, headers: ["Referer": Self.referer])
            guard let items = AggregatorSupport.decodeJSON(data) as? [[String: Any]] else { continue }
            for item in items {
                if let song = makeSong(item, origin: origin) {
                    songs.append(song)
                }
                if songs.count >= limit { return songs }
            }
        }
        return songs
    }

    public func resolveAudio(id: String, origin: String, preferredLossless: Bool) async throws -> ResolvedAudio {
        let encoded = Self.encode(id)
        let signature = Self.signature(encoded)
        let bitrates = preferredLossless ? [999, 320, 192, 128] : [320, 192, 128]
        var lastError: Error = MusicError.noDownloadURL("GD 音乐台未返回地址")
        for bitrate in bitrates {
            let url = "\(Self.api)?types=url&id=\(encoded)&source=\(origin)&br=\(bitrate)&s=\(signature)"
            do {
                let data = try await http.data(url, headers: ["Referer": Self.referer])
                guard let json = AggregatorSupport.decodeJSON(data) as? [String: Any],
                      let raw = json["url"] as? String else { continue }
                let final = raw.hasPrefix("http") ? raw : "https://music.gdstudio.xyz/\(raw.trimmingCharacters(in: CharacterSet(charactersIn: "/")))"
                guard let resolved = URL(string: final) else { continue }
                let format = AggregatorSupport.normalizedExtension(format: URL(string: final)?.pathExtension, fallback: "mp3")
                let bitrateValue = AggregatorSupport.intValue(json["br"])
                let size = Int64(AggregatorSupport.intValue(json["size"]) ?? 0)
                return ResolvedAudio(
                    url: resolved,
                    format: format.uppercased(),
                    fileSizeBytes: size > 0 ? size : nil,
                    headers: ["Referer": Self.referer],
                    quality: AggregatorSupport.quality(forFormat: format, bitrate: bitrateValue)
                )
            } catch {
                lastError = error
            }
        }
        throw lastError
    }

    public func lyric(id: String, origin: String) async throws -> String? {
        let encoded = Self.encode(id)
        let url = "\(Self.api)?types=lyric&id=\(encoded)&source=\(origin)&s=\(Self.signature(encoded))"
        let data = try await http.data(url, headers: ["Referer": Self.referer])
        guard let json = AggregatorSupport.decodeJSON(data) as? [String: Any],
              let lyric = json["lyric"] as? String,
              !lyric.isEmpty else { return nil }
        return lyric
    }

    private func makeSong(_ item: [String: Any], origin: String) -> Song? {
        guard let id = AggregatorSupport.stringValue(item["id"]), !id.isEmpty else { return nil }
        let title = AggregatorSupport.clean(AggregatorSupport.stringValue(item["name"]) ?? "")
        guard !title.isEmpty else { return nil }
        let artist = AggregatorSupport.joinArtists(item["artist"])
        let duration = AggregatorSupport.intValue(item["extra_data"].flatMap { ($0 as? [String: Any])?["duration"] })
        let cover = AggregatorSupport.stringValue(item["pic_id"])
        return Song(
            id: "gd-\(origin)-\(id)",
            source: .gdstudio,
            songName: title,
            singers: artist.isEmpty ? "未知歌手" : artist,
            album: AggregatorSupport.clean(AggregatorSupport.stringValue(item["album"]) ?? ""),
            identifier: id,
            format: "MP3",
            durationSeconds: duration,
            coverURL: cover.flatMap { URL(string: $0) },
            payload: SongPayload(extra: ["origin": origin, "urlID": AggregatorSupport.stringValue(item["url_id"]) ?? id])
        )
    }

    private static func encode(_ value: String) -> String {
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "()*'!")
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
    }

    private static func signature(_ payload: String) -> String {
        String(UInt32(bitPattern: crc32(payload)), radix: 16).uppercased()
    }

    private static func crc32(_ value: String) -> Int32 {
        var crc: UInt32 = 0xFFFF_FFFF
        for byte in value.utf8 {
            crc ^= UInt32(byte)
            for _ in 0..<8 {
                crc = (crc & 1) == 1 ? (crc >> 1) ^ 0xEDB8_8320 : crc >> 1
            }
        }
        return Int32(bitPattern: ~crc)
    }
}
