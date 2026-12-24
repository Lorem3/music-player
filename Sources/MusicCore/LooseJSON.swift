import Foundation

/// 解析酷我搜索接口返回的类 JSON 文本（单引号、未加引号的键名、Python 风格字面量）。
public indirect enum LooseValue: Sendable {
    case object([String: LooseValue])
    case array([LooseValue])
    case string(String)
    case number(Double)
    case bool(Bool)
    case null

    public subscript(key: String) -> LooseValue? {
        if case .object(let dict) = self { return dict[key] }
        return nil
    }

    public var arrayValue: [LooseValue] {
        if case .array(let items) = self { return items }
        return []
    }

    public var stringValue: String? {
        switch self {
        case .string(let value): return value
        case .number(let value):
            if value == value.rounded() { return String(Int64(value)) }
            return String(value)
        case .bool(let value): return value ? "true" : "false"
        default: return nil
        }
    }

    public var intValue: Int? {
        switch self {
        case .number(let value): return Int(value)
        case .string(let value): return Int(Double(value) ?? 0)
        case .bool(let value): return value ? 1 : 0
        default: return nil
        }
    }

    public var doubleValue: Double? {
        switch self {
        case .number(let value): return value
        case .string(let value): return Double(value)
        default: return nil
        }
    }

    public var boolValue: Bool? {
        switch self {
        case .bool(let value): return value
        case .number(let value): return value != 0
        case .string(let value):
            let lower = value.lowercased()
            if ["true", "1", "yes"].contains(lower) { return true }
            if ["false", "0", "no"].contains(lower) { return false }
            return nil
        default: return nil
        }
    }
}

public struct LooseJSONParser {
    private let scalars: [Unicode.Scalar]
    private var index: Int = 0

    public init(_ text: String) {
        self.scalars = Array(text.unicodeScalars)
    }

    public static func parse(_ text: String) throws -> LooseValue {
        var parser = LooseJSONParser(text)
        return try parser.parseDocument()
    }

    private var isAtEnd: Bool { index >= scalars.count }
    private var current: Unicode.Scalar? { isAtEnd ? nil : scalars[index] }

    private mutating func skipWhitespace() {
        while let scalar = current {
            if scalar == " " || scalar == "\n" || scalar == "\r" || scalar == "\t" {
                index += 1
            } else {
                break
            }
        }
    }

    private mutating func parseDocument() throws -> LooseValue {
        skipWhitespace()
        let value = try parseValue()
        skipWhitespace()
        return value
    }

    private mutating func parseValue() throws -> LooseValue {
        skipWhitespace()
        guard let scalar = current else { throw MusicError.parseFailed("JSON 意外结束") }
        switch scalar {
        case "{":
            return try parseObject()
        case "[":
            return try parseArray()
        case "'", "\"":
            return .string(try parseQuotedString())
        default:
            return try parseBareValue()
        }
    }

    private mutating func parseObject() throws -> LooseValue {
        index += 1
        var result: [String: LooseValue] = [:]
        while true {
            skipWhitespace()
            guard let scalar = current else { throw MusicError.parseFailed("对象未闭合") }
            if scalar == "}" {
                index += 1
                break
            }
            let key: String
            if scalar == "'" || scalar == "\"" {
                key = try parseQuotedString()
            } else {
                key = try parseBareToken()
            }
            skipWhitespace()
            guard current == ":" else { throw MusicError.parseFailed("对象缺少冒号") }
            index += 1
            let value = try parseValue()
            result[key] = value
            skipWhitespace()
            if current == "," {
                index += 1
                continue
            }
            if current == "}" {
                index += 1
                break
            }
            throw MusicError.parseFailed("对象分隔符异常")
        }
        return .object(result)
    }

    private mutating func parseArray() throws -> LooseValue {
        index += 1
        var result: [LooseValue] = []
        while true {
            skipWhitespace()
            guard let scalar = current else { throw MusicError.parseFailed("数组未闭合") }
            if scalar == "]" {
                index += 1
                break
            }
            result.append(try parseValue())
            skipWhitespace()
            if current == "," {
                index += 1
                continue
            }
            if current == "]" {
                index += 1
                break
            }
            throw MusicError.parseFailed("数组分隔符异常")
        }
        return .array(result)
    }

    private mutating func parseQuotedString() throws -> String {
        guard let quote = current, quote == "'" || quote == "\"" else {
            throw MusicError.parseFailed("字符串缺少引号")
        }
        index += 1
        var output = String.UnicodeScalarView()
        while let scalar = current {
            index += 1
            if scalar == quote {
                return String(output)
            }
            if scalar == "\\" {
                guard let escaped = current else { throw MusicError.parseFailed("转义符未闭合") }
                index += 1
                switch escaped {
                case "n": output.append("\n")
                case "r": output.append("\r")
                case "t": output.append("\t")
                case "b": output.append("\u{08}")
                case "f": output.append("\u{0C}")
                case "\\": output.append("\\")
                case "/": output.append("/")
                case "'": output.append("'")
                case "\"": output.append("\"")
                case "u":
                    var hex = ""
                    for _ in 0..<4 {
                        guard let digit = current else { break }
                        hex.unicodeScalars.append(digit)
                        index += 1
                    }
                    if let code = UInt32(hex, radix: 16), let scalar = Unicode.Scalar(code) {
                        output.append(scalar)
                    }
                case "x":
                    var hex = ""
                    for _ in 0..<2 {
                        guard let digit = current else { break }
                        hex.unicodeScalars.append(digit)
                        index += 1
                    }
                    if let code = UInt32(hex, radix: 16), let scalar = Unicode.Scalar(code) {
                        output.append(scalar)
                    }
                default:
                    output.append(escaped)
                }
            } else {
                output.append(scalar)
            }
        }
        throw MusicError.parseFailed("字符串未闭合")
    }

    private mutating func parseBareToken() throws -> String {
        var token = String.UnicodeScalarView()
        while let scalar = current {
            if scalar == ":" || scalar == "," || scalar == "}" || scalar == "]" || scalar == " " || scalar == "\n" || scalar == "\r" || scalar == "\t" {
                break
            }
            token.append(scalar)
            index += 1
        }
        guard !token.isEmpty else { throw MusicError.parseFailed("缺少键名") }
        return String(token)
    }

    private mutating func parseBareValue() throws -> LooseValue {
        let token = try parseBareToken()
        let lower = token.lowercased()
        if lower == "true" { return .bool(true) }
        if lower == "false" { return .bool(false) }
        if lower == "null" || lower == "none" || lower == "nil" { return .null }
        if let number = Double(token) { return .number(number) }
        return .string(token)
    }
}
