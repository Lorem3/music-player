import Foundation

public struct ArtistProfile: Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let avatarURL: URL?

    public init(id: String, name: String, avatarURL: URL?) {
        self.id = id
        self.name = name
        self.avatarURL = avatarURL
    }
}

/// 本地歌曲只带歌手名，通过 QQ 音乐搜索补全歌手头像。
public enum ArtistDirectoryService {
    public static func profile(named name: String) async -> ArtistProfile? {
        let query = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return nil }

        var components = URLComponents(string: "https://c.y.qq.com/splcloud/fcgi-bin/smartbox_new.fcg")!
        components.queryItems = [
            URLQueryItem(name: "key", value: query),
            URLQueryItem(name: "format", value: "json"),
            URLQueryItem(name: "g_tk", value: "5381"),
            URLQueryItem(name: "inCharset", value: "utf-8"),
            URLQueryItem(name: "outCharset", value: "utf-8"),
            URLQueryItem(name: "platform", value: "yqq"),
        ]
        guard let url = components.url else { return nil }

        guard let json = try? await HTTPClient.shared.json(
            url.absoluteString,
            headers: ["Referer": "https://y.qq.com/"]
        ) else { return nil }

        let items = ((json["data"] as? [String: Any])?["singer"] as? [String: Any])?["itemlist"] as? [[String: Any]] ?? []
        let candidates = items.compactMap(parse)
        guard let profile = bestMatch(for: query, in: candidates) else { return nil }
        return profile
    }

    private static func parse(_ item: [String: Any]) -> ArtistProfile? {
        let name = (item["name"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return nil }
        let id = (item["id"] as? NSNumber)?.stringValue ?? (item["id"] as? String) ?? name
        return ArtistProfile(id: id, name: name, avatarURL: avatarURL(from: item["pic"] as? String))
    }

    private static func bestMatch(for query: String, in candidates: [ArtistProfile]) -> ArtistProfile? {
        let target = normalized(query)
        guard let target, !target.isEmpty else { return nil }

        if let exact = candidates.first(where: { normalized($0.name) == target }) {
            return exact
        }
        guard target.count >= 2 else { return nil }
        return candidates.first { profile in
            guard let name = normalized(profile.name) else { return false }
            return name.contains(target) || target.contains(name)
        }
    }

    private static func normalized(_ value: String) -> String? {
        let trimmed = value
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .replacingOccurrences(of: " ", with: "")
        return trimmed.isEmpty ? nil : trimmed
    }

    private static func avatarURL(from raw: String?) -> URL? {
        guard let raw, !raw.isEmpty else { return nil }
        let https = raw.replacingOccurrences(of: "http://", with: "https://")
        let large = https.replacingOccurrences(of: "R150x150", with: "R300x300")
        return URL(string: large)
    }
}