import Foundation

public struct FiveSingClient: Sendable {
    private let http: HTTPClient

    public init(http: HTTPClient = .shared) {
        self.http = http
    }

    private var headers: [String: String] {
        [
            "Referer": "http://5sing.kugou.com/",
            "Accept": "application/json, text/plain, */*",
        ]
    }

    public func search(keyword: String, limit: Int) async throws -> [Song] {
        let target = max(limit, 1)
        var songs: [Song] = []
        var page = 1
        while songs.count < target, page <= 4 {
            var components = URLComponents(string: "http://search.5sing.kugou.com/home/json")!
            components.queryItems = [
                URLQueryItem(name: "keyword", value: keyword),
                URLQueryItem(name: "sort", value: "1"),
                URLQueryItem(name: "page", value: String(page)),
                URLQueryItem(name: "filter", value: "1"),
                URLQueryItem(name: "type", value: "0"),
            ]
            guard let url = components.url else { throw MusicError.badURL("5sing 搜索") }
            let (data, _) = try await http.request(url, headers: headers)
            guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let items = json["list"] as? [[String: Any]], !items.isEmpty else { break }
            for item in items {
                if let song = Self.parseSearchItem(item) { songs.append(song) }
                if songs.count >= target { break }
            }
            if items.count < 10 { break }
            page += 1
        }
        return songs
    }

    private static func parseSearchItem(_ item: [String: Any]) -> Song? {
        guard let songID = string(item["songId"]), !songID.isEmpty else { return nil }
        if let status = int(item["status"]), status != 1 { return nil }
        let name = decodeMarkup(string(item["songName"]) ?? "")
        guard !name.isEmpty else { return nil }
        let songType = string(item["typeEname"]) ?? (int(item["type"]) == 2 ? "fc" : "yc")
        let singer = decodeMarkup(string(item["singer"]) ?? "")
        let size = int64(item["songSize"]).flatMap { $0 > 0 ? $0 : nil }
        let ext = (string(item["ext"]) ?? "mp3").uppercased()
        return Song(
            source: .fiveSing,
            songName: name,
            singers: singer,
            album: "",
            identifier: songID,
            format: ext,
            fileSizeBytes: size,
            durationSeconds: nil,
            coverURL: nil,
            payload: SongPayload(extra: ["songType": songType]),
            quality: nil,
            bitrateKbps: nil
        )
    }

    public func resolveDownload(songID: String, songType: String) async throws -> ResolvedAudio {
        var components = URLComponents(string: "http://mobileapi.5sing.kugou.com/song/getSongUrl")!
        components.queryItems = [
            URLQueryItem(name: "songid", value: songID),
            URLQueryItem(name: "songtype", value: songType.isEmpty ? "yc" : songType),
        ]
        guard let url = components.url else { throw MusicError.badURL("5sing 取流") }
        let (data, _) = try await http.request(url, headers: headers)
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let payload = json["data"] as? [String: Any] else {
            throw MusicError.noDownloadURL("5sing 未返回下载地址")
        }
        struct Candidate {
            let url: String
            let ext: String
            let size: Int64?
            let isLossless: Bool
        }
        let candidates = [
            Candidate(url: Self.string(payload["squrl"]) ?? "", ext: (Self.string(payload["sqext"]) ?? "flac").uppercased(), size: Self.int64(payload["sqsize"]), isLossless: true),
            Candidate(url: Self.string(payload["hqurl"]) ?? "", ext: (Self.string(payload["hqext"]) ?? "mp3").uppercased(), size: Self.int64(payload["hqsize"]), isLossless: false),
            Candidate(url: Self.string(payload["lqurl"]) ?? "", ext: (Self.string(payload["lqext"]) ?? "mp3").uppercased(), size: Self.int64(payload["lqsize"]), isLossless: false),
        ].filter { $0.url.hasPrefix("http") }
        guard !candidates.isEmpty else {
            throw MusicError.noDownloadURL("5sing 暂无可用音质")
        }
        let ordered = AppPreferences.preferLossless
            ? candidates
            : candidates.filter { !$0.isLossless } + candidates.filter { $0.isLossless }
        var lastError: Error?
        for candidate in ordered {
            guard let audioURL = URL(string: candidate.url) else { continue }
            var audio = ResolvedAudio(
                url: audioURL,
                format: candidate.ext,
                fileSizeBytes: candidate.size,
                headers: ["Referer": "http://5sing.kugou.com/", "User-Agent": HTTPClient.userAgent],
                quality: candidate.isLossless ? .lossless : .high
            )
            do {
                let probe = try await DownloadPreflight.probe(audio, http: http)
                let type = probe.contentType?.lowercased() ?? ""
                if type.contains("mpeg") || type.contains("mp3") { audio = withFormat(audio, "MP3", .high) }
                if type.contains("flac") { audio = withFormat(audio, "FLAC", .lossless) }
                if type.hasPrefix("audio/") || type.isEmpty {
                    return ResolvedAudio(
                        url: audio.url,
                        format: audio.format,
                        fileSizeBytes: probe.contentLength ?? audio.fileSizeBytes,
                        headers: audio.headers,
                        quality: audio.quality
                    )
                }
            } catch {
                lastError = error
            }
        }
        throw lastError ?? MusicError.noDownloadURL("5sing 下载地址不可用")
    }

    private func withFormat(_ audio: ResolvedAudio, _ format: String, _ quality: AudioQuality) -> ResolvedAudio {
        ResolvedAudio(
            url: audio.url,
            format: format,
            fileSizeBytes: audio.fileSizeBytes,
            headers: audio.headers,
            expiresAt: audio.expiresAt,
            quality: quality
        )
    }

    private static func decodeMarkup(_ text: String) -> String {
        let stripped = text.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        return TextUtils.decodeHTMLEntities(stripped).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func string(_ value: Any?) -> String? {
        if let text = value as? String, !text.isEmpty { return text }
        if let number = value as? NSNumber { return number.stringValue }
        return nil
    }

    private static func int(_ value: Any?) -> Int? {
        if let number = value as? NSNumber { return number.intValue }
        if let text = value as? String { return Int(text) }
        return nil
    }

    private static func int64(_ value: Any?) -> Int64? {
        if let number = value as? NSNumber { return number.int64Value }
        if let text = value as? String { return Int64(text) }
        return nil
    }
}