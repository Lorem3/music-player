import Foundation

public enum CoverArt {
    private static let qishuiSizeRegex = try! NSRegularExpression(pattern: ":0:\\d+\\.image$")

    public static func highRes(_ url: URL?) -> URL? {
        guard let url, var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            return url
        }
        let host = components.host ?? ""
        let path = components.path

        if host.hasSuffix("music.126.net") {
            var items = (components.queryItems ?? []).filter { $0.name.lowercased() != "param" }
            items.append(URLQueryItem(name: "param", value: "1024y1024"))
            components.queryItems = items
            return components.url ?? url
        }

        if host.hasSuffix("kuwo.cn") {
            var parts = path.split(separator: "/", omittingEmptySubsequences: false)
            if parts.count > 3, parts[1] == "star", parts[2] == "albumcover", Int(parts[3]) != nil {
                parts[3] = "1000"
                components.path = parts.joined(separator: "/")
                return components.url ?? url
            }
            return url
        }

        if host.hasSuffix("kugou.com") {
            if url.absoluteString.contains("{size}") {
                return URL(string: url.absoluteString.replacingOccurrences(of: "{size}", with: "1080"))
            }
            var parts = path.split(separator: "/", omittingEmptySubsequences: false)
            if parts.count > 2, parts[1] == "stdmusic", Int(parts[2]) != nil {
                parts[2] = "1080"
                components.path = parts.joined(separator: "/")
                return components.url ?? url
            }
            return url
        }

        if host.hasSuffix("douyinpic.com") {
            let fullRange = NSRange(url.absoluteString.startIndex..<url.absoluteString.endIndex, in: url.absoluteString)
            if qishuiSizeRegex.firstMatch(in: url.absoluteString, range: fullRange) != nil {
                return URL(string: qishuiSizeRegex.stringByReplacingMatches(
                    in: url.absoluteString,
                    range: fullRange,
                    withTemplate: ":0:1080.image"
                ))
            }
            return url
        }

        return url
    }

    public static func highRes(_ raw: String?) -> String? {
        guard let raw, !raw.isEmpty else { return raw }
        return highRes(URL(string: raw)).map { $0.absoluteString } ?? raw
    }
}
