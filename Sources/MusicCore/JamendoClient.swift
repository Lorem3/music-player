import Foundation
import CryptoKit

public struct JamendoClient: Sendable {
    private let http: HTTPClient

    public init(http: HTTPClient = .shared) {
        self.http = http
    }

    private static let base = "https://www.jamendo.com"
    private static let version = "4rkl5f"

    public func search(keyword: String, limit: Int) async throws -> [Song] {
        let count = max(limit, 1)
        var components = URLComponents(string: "\(Self.base)/api/search")!
        components.queryItems = [
            URLQueryItem(name: "query", value: keyword),
            URLQueryItem(name: "type", value: "track"),
            URLQueryItem(name: "limit", value: String(count)),
            URLQueryItem(name: "identities", value: "www"),
            URLQueryItem(name: "offset", value: "0"),
        ]
        guard let url = components.url else { throw MusicError.badURL("Jamendo 搜索") }
        let data = try await http.data(url.absoluteString, headers: Self.headers(path: "/api/search", referer: "https://www.jamendo.com/search?q=\(keyword)"))
        guard let items = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
            throw MusicError.parseFailed("Jamendo 搜索返回无法解析")
        }
        let detailMap = await details(for: items.compactMap { Self.int($0["id"]) }, http: http)
        return items.compactMap { Self.makeSong($0, detail: detailMap[Self.int($0["id"]) ?? -1]) }
            .prefix(count)
            .map { $0 }
    }

    private func details(for ids: [Int], http: HTTPClient) async -> [Int: [String: Any]] {
        guard !ids.isEmpty else { return [:] }
        var components = URLComponents(string: "\(Self.base)/api/tracks")!
        components.queryItems = ids.map { URLQueryItem(name: "id[]", value: String($0)) }
        guard let url = components.url else { return [:] }
        guard let data = try? await http.data(url.absoluteString, headers: Self.headers(path: "/api/tracks", referer: "https://www.jamendo.com/")),
              let items = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
            return [:]
        }
        var result: [Int: [String: Any]] = [:]
        for item in items {
            if let id = Self.int(item["id"]) { result[id] = item }
        }
        return result
    }

    private static func makeSong(_ item: [String: Any], detail: [String: Any]?) -> Song? {
        guard let id = int(item["id"]), let name = item["name"] as? String, !name.isEmpty else { return nil }
        let artist = (item["artist"] as? [String: Any])?["name"] as? String
            ?? (detail?["artist"] as? [String: Any])?["name"] as? String
            ?? "Jamendo"
        let album = (item["album"] as? [String: Any])?["name"] as? String
            ?? (detail?["album"] as? [String: Any])?["name"] as? String
            ?? ""
        let albumID = item["albumId"] as? Int ?? detail?["albumId"] as? Int
        let coverString = ((item["cover"] as? [String: Any])?["small"] as? [String: Any])?["size300"] as? String
        var cover: URL?
        if let coverString {
            cover = URL(string: coverString)
        } else if let albumID {
            cover = URL(string: "https://usercontent.jamendo.com?type=album&id=\(albumID)&width=300&trackid=\(id)")
        }
        let duration = (item["duration"] as? NSNumber)?.intValue
            ?? (detail?["duration"] as? NSNumber)?.intValue
        let licenseNames = (detail?["licenseCC"] as? [String])?.map { $0.uppercased() }
        let license = licenseNames.flatMap { names -> String? in
            names.isEmpty ? nil : "CC " + names.joined(separator: "-")
        }
        let licenseURL = detail?["licenseCCUrl"] as? String
        var attribution = artist
        if let licenseURL, !licenseURL.isEmpty {
            attribution = "\(artist) · \(licenseURL)"
        }
        return Song(
            source: .jamendo,
            songName: name,
            singers: artist,
            album: album,
            identifier: String(id),
            format: "MP3",
            durationSeconds: duration,
            coverURL: cover,
            payload: SongPayload(extra: ["trackID": String(id)]),
            quality: .high,
            bitrateKbps: 320,
            license: license,
            attribution: attribution
        )
    }

    public func resolveDownload(trackID: String) async throws -> ResolvedAudio {
        guard let id = Int(trackID) else {
            throw MusicError.noDownloadURL("Jamendo 歌曲 ID 无效")
        }
        let map = await details(for: [id], http: http)
        guard let details = map[id] else {
            throw MusicError.noDownloadURL("Jamendo 未找到该歌曲")
        }
        let stream = details["stream"] as? [String: Any] ?? [:]
        let download = details["download"] as? [String: Any] ?? [:]
        var candidates: [(url: URL, format: String, quality: AudioQuality)] = []
        if let mp32 = stream["mp32"] as? String, let url = URL(string: mp32) {
            candidates.append((url, "MP3", .high))
        }
        if let mp31 = (stream["mp32"] as? String) ?? (stream["mp3"] as? String) ?? (stream["mp31"] as? String),
           let url = URL(string: mp31) {
            candidates.append((url, "MP3", .standard))
        }
        if let flacSource = candidates.first?.url,
           let flac = Self.replacingFormat(in: flacSource, with: "flac") {
            candidates.insert((flac, "FLAC", .lossless), at: AppPreferences.preferLossless ? 0 : 1)
        }
        if let ogg = stream["ogg"] as? String, let url = URL(string: ogg) {
            candidates.append((url, "OGG", .standard))
        }
        if candidates.isEmpty,
           let mp3 = download["mp3"] as? String, let url = URL(string: mp3) {
            candidates.append((url, "MP3", .high))
        }

        var lastError: Error?
        for candidate in candidates {
            do {
                var audio = ResolvedAudio(
                    url: candidate.url,
                    format: candidate.format,
                    headers: ["User-Agent": HTTPClient.userAgent],
                    quality: candidate.quality
                )
                let probe = try await DownloadPreflight.probe(audio, http: http)
                let type = probe.contentType?.lowercased() ?? ""
                if type.contains("flac") {
                    audio = Self.rebuild(audio, format: "FLAC", quality: .lossless, size: probe.contentLength)
                } else if type.contains("ogg") {
                    audio = Self.rebuild(audio, format: "OGG", quality: .standard, size: probe.contentLength)
                } else if type.contains("mpeg") || type.contains("mp3") {
                    audio = Self.rebuild(audio, format: "MP3", quality: candidate.quality, size: probe.contentLength)
                } else {
                    audio = Self.rebuild(audio, format: candidate.format, quality: candidate.quality, size: probe.contentLength)
                }
                return audio
            } catch {
                lastError = error
            }
        }
        throw lastError ?? MusicError.noDownloadURL("Jamendo 暂无可用下载地址")
    }

    private static func replacingFormat(in url: URL, with format: String) -> URL? {
        guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        var items = components.queryItems ?? []
        if let index = items.firstIndex(where: { $0.name == "format" }) {
            items[index] = URLQueryItem(name: "format", value: format)
        } else {
            items.append(URLQueryItem(name: "format", value: format))
        }
        components.queryItems = items
        return components.url
    }

    private static func rebuild(_ audio: ResolvedAudio, format: String, quality: AudioQuality, size: Int64?) -> ResolvedAudio {
        ResolvedAudio(
            url: audio.url,
            format: format,
            fileSizeBytes: size ?? audio.fileSizeBytes,
            headers: audio.headers,
            expiresAt: audio.expiresAt,
            quality: quality
        )
    }

    private static func headers(path: String, referer: String) -> [String: String] {
        let random = String(Double.random(in: 0..<1))
        let digest = Insecure.SHA1.hash(data: Data((path + random).utf8))
            .map { String(format: "%02x", $0) }
            .joined()
        return [
            "Accept": "application/json",
            "Referer": referer,
            "x-jam-version": version,
            "x-jam-call": "$\(digest)*\(random)~",
            "x-requested-with": "XMLHttpRequest",
            "User-Agent": HTTPClient.userAgent,
        ]
    }

    private static func int(_ value: Any?) -> Int? {
        if let number = value as? NSNumber { return number.intValue }
        if let text = value as? String { return Int(text) }
        return nil
    }
}