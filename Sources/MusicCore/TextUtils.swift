import Foundation
import Compression
import CoreFoundation

public enum TextUtils {
    public static func decodeHTMLEntities(_ text: String) -> String {
        guard text.contains("&") else { return text }
        var result = text
        let named: [(String, String)] = [
            ("&nbsp;", " "), ("&amp;", "&"), ("&lt;", "<"), ("&gt;", ">"),
            ("&quot;", "\""), ("&apos;", "'"), ("&middot;", "·"), ("&hellip;", "…"),
            ("&mdash;", "—"), ("&ndash;", "–"), ("&lsquo;", "‘"), ("&rsquo;", "’"),
            ("&ldquo;", "“"), ("&rdquo;", "”"),
        ]
        for (entity, value) in named {
            result = result.replacingOccurrences(of: entity, with: value)
        }
        result = replaceNumericEntities(in: result, pattern: "&#([0-9]{1,7});", radix: 10)
        result = replaceNumericEntities(in: result, pattern: "&#[xX]([0-9a-fA-F]{1,6});", radix: 16)
        return result
    }

    private static func replaceNumericEntities(in text: String, pattern: String, radix: Int) -> String {
        guard text.contains("&#"), let regex = try? NSRegularExpression(pattern: pattern) else { return text }
        let nsText = text as NSString
        var result = text
        let matches = regex.matches(in: text, range: NSRange(location: 0, length: nsText.length))
        for match in matches.reversed() {
            guard match.numberOfRanges > 1 else { continue }
            let hex = nsText.substring(with: match.range(at: 1))
            guard let code = UInt32(hex, radix: radix), let scalar = Unicode.Scalar(code) else { continue }
            if let range = Range(match.range, in: result) {
                result.replaceSubrange(range, with: String(scalar))
            }
        }
        return result
    }

    public static func stripHTML(_ input: String) -> String {
        var text = input.replacingOccurrences(of: "<script[^>]*>[\\s\\S]*?</script>", with: " ", options: .regularExpression)
        text = text.replacingOccurrences(of: "<style[^>]*>[\\s\\S]*?</style>", with: " ", options: .regularExpression)
        text = text.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
        text = decodeHTMLEntities(text)
        text = text.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public static func sanitizeFilename(_ input: String) -> String {        let invalid = CharacterSet(charactersIn: "\\/*?:\"<>|").union(.controlCharacters).union(.newlines)
        let cleaned = input.unicodeScalars.map { invalid.contains($0) ? "_" : String($0) }.joined()
        let trimmed = cleaned.trimmingCharacters(in: .whitespacesAndNewlines)
        let collapsed = trimmed.replacingOccurrences(of: "  +", with: " ", options: .regularExpression)
        if collapsed.count <= 150 { return collapsed }
        return String(collapsed.prefix(150)).trimmingCharacters(in: .whitespaces)
    }

    public static func xor(_ data: Data, key: Data) -> Data {
        guard !key.isEmpty else { return data }
        var output = Data(count: data.count)
        let keyBytes = [UInt8](key)
        let dataBytes = [UInt8](data)
        for i in 0..<dataBytes.count {
            output[i] = dataBytes[i] ^ keyBytes[i % keyBytes.count]
        }
        return output
    }

    public static func zlibDecompress(_ data: Data) -> Data? {
        guard data.count > 6 else { return nil }
        // zlib 包装：2 字节头 + DEFLATE 数据 + 4 字节 Adler32 校验
        let raw = data.subdata(in: 2..<(data.count - 4))
        if let output = inflate(raw) { return output }
        if let output = inflate(data) { return output }
        return nil
    }

    private static func inflate(_ data: Data) -> Data? {
        guard !data.isEmpty else { return nil }
        var capacity = max(data.count * 6, 65_536)
        for _ in 0..<5 {
            var output = Data(count: capacity)
            let decoded: Int = output.withUnsafeMutableBytes { destination in
                guard let destinationPtr = destination.bindMemory(to: UInt8.self).baseAddress else { return 0 }
                return data.withUnsafeBytes { source in
                    guard let sourcePtr = source.bindMemory(to: UInt8.self).baseAddress else { return 0 }
                    return compression_decode_buffer(destinationPtr, capacity, sourcePtr, data.count, nil, COMPRESSION_ZLIB)
                }
            }
            if decoded > 0 && decoded < capacity {
                output.removeSubrange(decoded..<output.count)
                return output
            }
            if decoded == capacity {
                capacity *= 2
                continue
            }
            return nil
        }
        return nil
    }

    public static func decodeGB18030(_ data: Data) -> String? {
        let cfEncoding = CFStringEncodings.GB_18030_2000
        let nsEncoding = CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(cfEncoding.rawValue))
        return String(data: data, encoding: String.Encoding(rawValue: nsEncoding))
    }

    public static func stripLRCWordTags(_ text: String) -> String {
        // 酷我逐字歌词形如 [00:00.000]<27,-27>花<47,-7>海
        var lines: [String] = []
        for rawLine in text.replacingOccurrences(of: "\r\n", with: "\n").split(separator: "\n", omittingEmptySubsequences: false) {
            var line = String(rawLine)
            line = line.replacingOccurrences(of: "<-?\\d+,-?\\d+>", with: "", options: .regularExpression)
            if line.trimmingCharacters(in: .whitespaces).isEmpty { continue }
            if line.hasPrefix("[kuwo:") { continue }
            lines.append(line)
        }
        return lines.joined(separator: "\n")
    }

    public static func coreTitle(_ name: String) -> String {
        // 去掉常见的 (Live)/(伴奏) 等后缀，用于歌词检索
        let patterns = ["\\s*[（(][^）)]*[）)]\\s*$"]
        var result = name
        for pattern in patterns {
            result = result.replacingOccurrences(of: pattern, with: "", options: .regularExpression)
        }
        return result.trimmingCharacters(in: .whitespaces)
    }
}
