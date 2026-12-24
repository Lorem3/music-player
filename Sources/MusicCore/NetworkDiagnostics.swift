import Foundation
import SystemConfiguration

public struct ProxyStatus: Sendable {
    public let http: String?
    public let https: String?
    public let socks: String?
    public let pac: String?

    public init(http: String?, https: String?, socks: String?, pac: String?) {
        self.http = http
        self.https = https
        self.socks = socks
        self.pac = pac
    }

    public var isEnabled: Bool {
        http != nil || https != nil || socks != nil || pac != nil
    }

    public var summary: String {
        var parts: [String] = []
        if let http { parts.append("HTTP \(http)") }
        if let https { parts.append("HTTPS \(https)") }
        if let socks { parts.append("SOCKS \(socks)") }
        if let pac { parts.append("PAC \(pac)") }
        return parts.isEmpty ? "未检测到系统代理" : parts.joined(separator: " · ")
    }
}

public enum NetworkDiagnostics {
    public static func proxyStatus() -> ProxyStatus {
        guard let raw = SCDynamicStoreCopyProxies(nil) as? [String: Any] else {
            return ProxyStatus(http: nil, https: nil, socks: nil, pac: nil)
        }
        return ProxyStatus(
            http: endpoint(raw, enabledKey: "HTTPEnable", hostKey: "HTTPProxy", portKey: "HTTPPort"),
            https: endpoint(raw, enabledKey: "HTTPSEnable", hostKey: "HTTPSProxy", portKey: "HTTPSPort"),
            socks: endpoint(raw, enabledKey: "SOCKSEnable", hostKey: "SOCKSProxy", portKey: "SOCKSPort"),
            pac: {
                guard intValue(raw["ProxyAutoConfigEnable"]) != 0,
                      let url = raw["ProxyAutoConfigURLString"] as? String,
                      !url.isEmpty else { return nil }
                return url
            }()
        )
    }

    public static func summary() -> String {
        "跟随系统代理：\(proxyStatus().summary)"
    }

    private static func endpoint(_ raw: [String: Any], enabledKey: String, hostKey: String, portKey: String) -> String? {
        guard intValue(raw[enabledKey]) != 0,
              let host = raw[hostKey] as? String,
              !host.isEmpty else { return nil }
        let port = intValue(raw[portKey])
        return port > 0 ? "\(host):\(port)" : host
    }

    private static func intValue(_ value: Any?) -> Int {
        if let number = value as? NSNumber { return number.intValue }
        if let string = value as? String { return Int(string) ?? 0 }
        return 0
    }
}