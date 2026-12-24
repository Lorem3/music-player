import Foundation

public enum DownloadPreflight {
    public struct Probe: Sendable {
        public let contentType: String?
        public let contentLength: Int64?
        public let finalURL: URL
    }

    public static func probe(_ audio: ResolvedAudio, http: HTTPClient = .shared) async throws -> Probe {
        if audio.isHLS {
            return Probe(contentType: "application/vnd.apple.mpegurl", contentLength: nil, finalURL: audio.url)
        }

        if let probe = try? await head(audio: audio, http: http) {
            return try validate(probe, audio: audio)
        }
        let probe = try await rangeProbe(audio: audio, http: http)
        return try validate(probe, audio: audio)
    }

    private static func head(audio: ResolvedAudio, http: HTTPClient) async throws -> Probe {
        var request = URLRequest(url: audio.url)
        request.httpMethod = "HEAD"
        request.timeoutInterval = 15
        request.setValue(HTTPClient.userAgent, forHTTPHeaderField: "User-Agent")
        for (key, value) in audio.headers {
            request.setValue(value, forHTTPHeaderField: key)
        }
        let (_, response) = try await http.session.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw MusicError.invalidResponse("预检响应无效")
        }
        guard (200..<400).contains(httpResponse.statusCode) else {
            throw MusicError.httpStatus(httpResponse.statusCode, audio.url.absoluteString)
        }
        return Probe(
            contentType: httpResponse.value(forHTTPHeaderField: "Content-Type"),
            contentLength: length(from: httpResponse),
            finalURL: httpResponse.url ?? audio.url
        )
    }

    private static func rangeProbe(audio: ResolvedAudio, http: HTTPClient) async throws -> Probe {
        var request = URLRequest(url: audio.url)
        request.httpMethod = "GET"
        request.timeoutInterval = 15
        request.setValue("bytes=0-1", forHTTPHeaderField: "Range")
        request.setValue(HTTPClient.userAgent, forHTTPHeaderField: "User-Agent")
        for (key, value) in audio.headers {
            request.setValue(value, forHTTPHeaderField: key)
        }
        let (bytes, response) = try await http.session.bytes(for: request)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw MusicError.invalidResponse("预检响应无效")
        }
        guard (200..<400).contains(httpResponse.statusCode) else {
            throw MusicError.httpStatus(httpResponse.statusCode, audio.url.absoluteString)
        }
        var iterator = bytes.makeAsyncIterator()
        _ = try await iterator.next()
        return Probe(
            contentType: httpResponse.value(forHTTPHeaderField: "Content-Type"),
            contentLength: length(from: httpResponse),
            finalURL: httpResponse.url ?? audio.url
        )
    }

    private static func validate(_ probe: Probe, audio: ResolvedAudio) throws -> Probe {
        let type = probe.contentType?.lowercased() ?? ""
        let finalPath = probe.finalURL.absoluteString.lowercased()
        if type.contains("text/html") || type.contains("application/json") || finalPath.contains("/404") {
            throw MusicError.noDownloadURL("音源返回的不是音频文件，可能已失效或需要会员")
        }
        let allowed = type.isEmpty
            || type.hasPrefix("audio/")
            || type.hasPrefix("video/")
            || type.contains("octet-stream")
            || type.contains("ogg")
            || type.contains("mpegurl")
            || type.contains("mpeg")
        guard allowed else {
            throw MusicError.noDownloadURL("音源返回了不支持的文件类型：\(type)")
        }
        if let expected = audio.fileSizeBytes, expected > 0,
           let actual = probe.contentLength, actual > 0,
           actual < expected / 4 {
            throw MusicError.noDownloadURL("音源返回的文件明显小于预期，可能是试听片段")
        }
        return probe
    }

    private static func length(from response: HTTPURLResponse) -> Int64? {
        if let range = response.value(forHTTPHeaderField: "Content-Range"),
           let slash = range.lastIndex(of: "/"),
           let length = Int64(range[range.index(after: slash)...]), length > 0 {
            return length
        }
        if let value = response.value(forHTTPHeaderField: "Content-Length"),
           let length = Int64(value), length > 0 {
            return length
        }
        return nil
    }
}
