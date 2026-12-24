import Foundation

enum AggregatorSupport {
    static let browserUA = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/151.0.0.0 Safari/537.36"

    static func clean(_ text: String) -> String {
        TextUtils.stripHTML(text)
            .replacingOccurrences(of: "\\/", with: "/")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func intValue(_ raw: Any?) -> Int? {
        switch raw {
        case let value as Int: return value
        case let value as Double: return Int(value)
        case let value as String: return Int(Double(value) ?? 0)
        case let value as NSNumber: return value.intValue
        default: return nil
        }
    }

    static func stringValue(_ raw: Any?) -> String? {
        switch raw {
        case let value as String: return value
        case let value as NSNumber: return value.stringValue
        default: return nil
        }
    }

    static func joinArtists(_ raw: Any?) -> String {
        switch raw {
        case let list as [Any]:
            let names = list.compactMap { item -> String? in
                if let dict = item as? [String: Any] { return stringValue(dict["name"]) }
                return stringValue(item)
            }
            return clean(names.joined(separator: ", "))
        case let dict as [String: Any]:
            return clean(stringValue(dict["name"]) ?? "")
        default:
            return clean(stringValue(raw) ?? "")
        }
    }

    static func resolveRelative(_ base: String, _ path: String?) -> URL? {
        guard let path, !path.isEmpty else { return nil }
        if path.hasPrefix("http://") || path.hasPrefix("https://") {
            return URL(string: path)
        }
        return URL(string: path, relativeTo: URL(string: base))?.absoluteURL
    }

    static func normalizedExtension(format: String?, fallback: String = "mp3") -> String {
        let lowered = (format ?? "").lowercased()
        let known: Set<String> = ["mp3", "flac", "m4a", "aac", "wav", "ogg", "ape"]
        return known.contains(lowered) ? lowered : fallback
    }

    static func quality(forFormat format: String?, bitrate: Int?) -> AudioQuality {
        if let bitrate, bitrate > 0 {
            if bitrate >= 900 { return .lossless }
            if bitrate >= 256 { return .high }
            if bitrate >= 160 { return .standard }
            return .low
        }
        let lowered = (format ?? "").lowercased()
        if ["flac", "wav", "ape"].contains(lowered) { return .lossless }
        if ["m4a", "aac", "ogg"].contains(lowered) { return .high }
        return .unknown
    }

    /// 把“FLAC”“320K”等展示文本转成格式与码率。
    static func parseQualityLabel(_ label: String) -> (format: String?, bitrate: Int?) {
        let lowered = label.lowercased()
        for format in ["flac", "wav", "ape", "m4a", "aac", "ogg", "mp3"] where lowered.contains(format) {
            return (format, nil)
        }
        if let regex = try? NSRegularExpression(pattern: "(\\d{2,4})\\s*k"),
           let match = regex.firstMatch(in: lowered, range: NSRange(lowered.startIndex..., in: lowered)),
           let range = Range(match.range(at: 1), in: lowered) {
            return ("mp3", Int(lowered[range]))
        }
        return (nil, nil)
    }

    static func decodeJSON(_ data: Data) -> Any? {
        try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
    }

    /// 从 HTML 中按行切分并抽出指定 class 的文本，供无 DOM 解析器的轻量站点使用。
    static func text(in html: String, class name: String) -> [String] {
        guard let regex = try? NSRegularExpression(
            pattern: "class=\"[^\"]*\\b\(name)\\b[^\"]*\"[^>]*>([\\s\\S]*?)<",
            options: [.caseInsensitive]
        ) else { return [] }
        let ns = html as NSString
        return regex.matches(in: html, range: NSRange(location: 0, length: ns.length)).compactMap { match in
            guard match.numberOfRanges > 1 else { return nil }
            let value = clean(ns.substring(with: match.range(at: 1)))
            return value.isEmpty ? nil : value
        }
    }
}
