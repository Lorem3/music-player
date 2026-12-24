import Foundation

public struct AudiusClient: Sendable {
    private static let appName = "MusicDownloader"
    private static let baseURL = "https://api.audius.co/v1"

    private let http: HTTPClient

    public init(http: HTTPClient = .shared) {
        self.http = http
    }

    public func search(keyword: String, limit: Int) async throws -> [Song] {
        let requested = min(100, max(4, limit * 2))
        let url = try makeURL(
            path: "/tracks/search",
            query: [("query", keyword), ("limit", String(requested))]
        )
        let data = try await http.data(url.absoluteString)
        return try decodeSongs(from: data).prefix(limit).map { $0 }
    }

    public func trending(genre: String?, offset: Int, limit: Int) async throws -> [Song] {
        var query: [(String, String)] = [
            ("time", "week"),
            ("limit", String(min(100, max(1, limit)))),
            ("offset", String(max(0, offset))),
        ]
        if let genre, !genre.isEmpty {
            query.append(("genre", genre))
        }
        let url = try makeURL(path: "/tracks/trending", query: query)
        let data = try await http.data(url.absoluteString)
        return try decodeSongs(from: data).prefix(limit).map { $0 }
    }

    public func resolveDownload(audiusID: String) async throws -> ResolvedAudio {
        guard let url = URL(string: "\(Self.baseURL)/tracks/\(audiusID)/stream?app_name=\(Self.appName)") else {
            throw MusicError.badURL(audiusID)
        }
        return ResolvedAudio(url: url, format: "MP3", fileSizeBytes: nil)
    }

    private func makeURL(path: String, query: [(String, String)]) throws -> URL {
        var components = URLComponents(string: Self.baseURL + path)
        var items = query.map { URLQueryItem(name: $0.0, value: $0.1) }
        items.append(URLQueryItem(name: "app_name", value: Self.appName))
        components?.queryItems = items
        guard let url = components?.url else { throw MusicError.badURL(path) }
        return url
    }

    private func decodeSongs(from data: Data) throws -> [Song] {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let items = object["data"] as? [[String: Any]] else {
            let snippet = String(data: data.prefix(200), encoding: .utf8) ?? ""
            throw MusicError.parseFailed("Audius 响应异常：\(snippet)")
        }
        return items.compactMap { makeSong(from: $0) }
    }

    private func makeSong(from json: [String: Any]) -> Song? {
        guard let trackID = json["id"] as? String, !trackID.isEmpty else { return nil }
        if let deleted = json["is_delete"] as? Bool, deleted { return nil }
        if let available = json["is_available"] as? Bool, !available { return nil }

        let duration = intValue(json["duration"])
        guard let duration, duration >= 45 else { return nil }

        guard let title = (json["title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !title.isEmpty else { return nil }
        let user = json["user"] as? [String: Any]
        let artist = ((user?["name"] as? String) ?? (user?["handle"] as? String) ?? "Audius")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        let genre = (json["genre"] as? String) ?? ""
        if genre.lowercased() == "podcasts" { return nil }

        let backlink = json["album_backlink"] as? [String: Any]
        let album = (backlink?["playlist_name"] as? String) ?? ""

        var cover: URL?
        if let artwork = json["artwork"] as? [String: Any] {
            for key in ["480x480", "150x150", "1000x1000"] {
                if let raw = artwork[key] as? String, let url = URL(string: raw) {
                    cover = url
                    break
                }
            }
        }

        return Song(
            id: "audius-\(trackID)",
            source: .audius,
            songName: title,
            singers: artist,
            album: album,
            identifier: trackID,
            format: "MP3",
            fileSizeBytes: nil,
            durationSeconds: duration,
            coverURL: cover,
            vipOnly: false,
            payload: SongPayload(audiusID: trackID)
        )
    }

    private func intValue(_ value: Any?) -> Int? {
        if let value = value as? Int { return value }
        if let value = value as? Double { return Int(value) }
        if let value = value as? NSNumber { return value.intValue }
        return nil
    }
}
