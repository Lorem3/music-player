import Foundation

public struct QishuiAccount: Sendable {
    public let nickname: String
    public let isVIP: Bool
    public let vipStage: String

    public init(nickname: String, isVIP: Bool, vipStage: String = "") {
        self.nickname = nickname
        self.isVIP = isVIP
        self.vipStage = vipStage
    }
}

public enum QishuiAuth {
    private static let defaultsKey = "qishui.session.cookie"

    public static var cookie: String? {
        normalize(UserDefaults.standard.string(forKey: defaultsKey))
    }

    public static var isConfigured: Bool {
        cookie != nil
    }

    public static func normalize(_ raw: String?) -> String? {
        guard var text = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
        if text.lowercased().hasPrefix("cookie:") {
            text = String(text.dropFirst("cookie:".count))
        }
        text = text
            .split(whereSeparator: { $0 == "\n" || $0 == "\r" })
            .joined(separator: "; ")
            .trimmingCharacters(in: .whitespaces)
        guard text.contains("sessionid=") else { return nil }
        return text
    }

    @discardableResult
    public static func save(_ raw: String) -> Bool {
        guard let value = normalize(raw) else { return false }
        UserDefaults.standard.set(value, forKey: defaultsKey)
        return true
    }

    public static func clear() {
        UserDefaults.standard.removeObject(forKey: defaultsKey)
    }
}