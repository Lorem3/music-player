import Foundation

public struct InternetRadioTrack: Equatable, Sendable {
    public let title: String
    public let artist: String?

    public init?(title: String, artist: String? = nil, stationName: String) {
        let cleaned = Self.clean(title)
        guard !cleaned.isEmpty, cleaned.count <= 240,
              cleaned.localizedCaseInsensitiveCompare(Self.clean(stationName)) != .orderedSame,
              !["unknown", "unknown title", "unknown artist", "untitled", "n/a", "-"].contains(cleaned.lowercased()),
              !cleaned.lowercased().hasPrefix("https://"),
              !cleaned.lowercased().hasPrefix("http://") else { return nil }

        self.title = cleaned
        let cleanedArtist = artist.map(Self.clean) ?? ""
        self.artist = cleanedArtist.isEmpty || cleanedArtist.localizedCaseInsensitiveCompare(cleaned) == .orderedSame
            ? nil : String(cleanedArtist.prefix(120))
    }

    public var displayTitle: String {
        if let artist { return "\(artist) · \(title)" }
        return title
    }

    public var searchQuery: String {
        if let artist { return "\(artist) \(title)" }
        return Self.clean(title.replacingOccurrences(of: " [-–—·] ", with: " ", options: .regularExpression))
    }

    public static func icyTitle(from block: Data) -> String? {
        let text = String(data: block.prefix(while: { $0 != 0 }), encoding: .utf8)
            ?? String(data: block.prefix(while: { $0 != 0 }), encoding: .isoLatin1)
        guard let text, let start = text.range(of: "StreamTitle=", options: .caseInsensitive) else { return nil }
        let value = text[start.upperBound...].trimmingCharacters(in: .whitespacesAndNewlines)
        guard let quote = value.first, quote == "'" || quote == "\"",
              let end = value.range(of: "\(quote);") else { return nil }
        let title = String(value[value.index(after: value.startIndex)..<end.lowerBound])
        return title.isEmpty ? nil : title
    }

    private static func clean(_ value: String) -> String {
        TextUtils.decodeHTMLEntities(value)
            .split(whereSeparator: { $0.isWhitespace || $0.isNewline })
            .joined(separator: " ")
    }
}

public enum RadioICYMetadata {
    public enum Sample: Sendable {
        case unavailable
        case waiting
        case title(String)
    }

    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 8
        config.timeoutIntervalForResource = 14
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.httpShouldSetCookies = false
        return URLSession(configuration: config)
    }()

    public static func sample(_ url: URL) async throws -> Sample {
        guard ["http", "https"].contains(url.scheme?.lowercased() ?? "") else { return .unavailable }
        var request = URLRequest(url: url)
        request.setValue("1", forHTTPHeaderField: "Icy-MetaData")
        let (bytes, response) = try await session.bytes(for: request)
        defer { bytes.task.cancel() }

        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else { return .waiting }
        guard let rawInterval = http.value(forHTTPHeaderField: "icy-metaint"),
              let interval = Int(rawInterval), (1...128_000).contains(interval) else { return .unavailable }

        var iterator = bytes.makeAsyncIterator()
        for _ in 0..<3 {
            try Task.checkCancellation()
            for _ in 0..<interval {
                guard try await iterator.next() != nil else { return .waiting }
            }
            guard let size = try await iterator.next() else { return .waiting }
            let count = Int(size) * 16
            var block = Data(capacity: count)
            for _ in 0..<count {
                guard let byte = try await iterator.next() else { return .waiting }
                block.append(byte)
            }
            if let title = InternetRadioTrack.icyTitle(from: block) { return .title(title) }
        }
        return .waiting
    }
}
