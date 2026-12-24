import Foundation

actor BilibiliSession {
    static let shared = BilibiliSession()

    private var buvid3: String?

    func cookie(http: HTTPClient = .shared) async -> String {
        if let buvid3 { return "buvid3=\(buvid3)" }
        var value: String?
        if let url = URL(string: "https://api.bilibili.com/x/frontend/finger/spi") {
            let headers = ["Referer": "https://www.bilibili.com/", "User-Agent": HTTPClient.userAgent]
            if let (data, _) = try? await http.request(url, headers: headers),
               let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let payload = json["data"] as? [String: Any],
               let b3 = payload["b_3"] as? String, !b3.isEmpty {
                value = b3
            }
        }
        let cookie = value ?? "\(UUID().uuidString)infoc"
        buvid3 = cookie
        return "buvid3=\(cookie)"
    }

    func invalidate() {
        buvid3 = nil
    }
}