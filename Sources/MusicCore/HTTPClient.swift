import Foundation

public struct HTTPClient: @unchecked Sendable {
    public static let userAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/122.0.0.0 Safari/537.36"

    public let session: URLSession

    public init() {
        let configuration = URLSessionConfiguration.default
        configuration.timeoutIntervalForRequest = 15
        configuration.timeoutIntervalForResource = 3_600
        configuration.waitsForConnectivity = true
        configuration.httpMaximumConnectionsPerHost = 8
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.urlCache = URLCache(memoryCapacity: 64 * 1024 * 1024, diskCapacity: 256 * 1024 * 1024)
        configuration.httpCookieStorage = HTTPCookieStorage.shared
        configuration.httpCookieAcceptPolicy = .always
        self.session = URLSession(configuration: configuration)
    }

    public static let shared = HTTPClient()

    public func request(
        _ url: URL,
        method: String = "GET",
        headers: [String: String] = [:],
        body: Data? = nil,
        timeout: TimeInterval? = nil
    ) async throws -> (Data, URLResponse) {
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.httpBody = body
        request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("zh-CN,zh;q=0.9,en;q=0.8", forHTTPHeaderField: "Accept-Language")
        for (key, value) in headers {
            request.setValue(value, forHTTPHeaderField: key)
        }
        if let timeout {
            request.timeoutInterval = timeout
        }
        do {
            let (data, response) = try await session.data(for: request)
            if let http = response as? HTTPURLResponse, !(200..<400).contains(http.statusCode) {
                let snippet = String(data: data.prefix(200), encoding: .utf8) ?? ""
                throw MusicError.httpStatus(http.statusCode, "\(url.absoluteString) \(snippet)")
            }
            return (data, response)
        } catch let error as MusicError {
            throw error
        } catch {
            throw MusicError.invalidResponse("\(url.absoluteString)：\(error.localizedDescription)")
        }
    }

    public func data(
        _ urlString: String,
        method: String = "GET",
        headers: [String: String] = [:],
        body: Data? = nil,
        timeout: TimeInterval? = nil
    ) async throws -> Data {
        guard let url = URL(string: urlString) else { throw MusicError.badURL(urlString) }
        let (data, _) = try await request(url, method: method, headers: headers, body: body, timeout: timeout)
        return data
    }

    public func text(
        _ urlString: String,
        headers: [String: String] = [:],
        timeout: TimeInterval? = nil
    ) async throws -> String {
        let data = try await data(urlString, headers: headers, timeout: timeout)
        if let text = String(data: data, encoding: .utf8) {
            return text
        }
        if let text = TextUtils.decodeGB18030(data) {
            return text
        }
        return String(decoding: data, as: UTF8.self)
    }

    public func json(
        _ urlString: String,
        method: String = "GET",
        headers: [String: String] = [:],
        form: [String: String]? = nil,
        json: Any? = nil
    ) async throws -> [String: Any] {
        var body: Data?
        var allHeaders = headers
        if let form {
            var components = URLComponents()
            components.queryItems = form.map { URLQueryItem(name: $0.key, value: $0.value) }
            body = (components.percentEncodedQuery ?? "").data(using: .utf8)
            allHeaders["Content-Type"] = "application/x-www-form-urlencoded"
        } else if let json {
            body = try JSONSerialization.data(withJSONObject: json)
            allHeaders["Content-Type"] = "application/json"
        }
        let data = try await data(urlString, method: method, headers: allHeaders, body: body)
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            let snippet = String(data: data.prefix(300), encoding: .utf8) ?? ""
            throw MusicError.parseFailed("JSON 无法解析：\(snippet)")
        }
        return object
    }

    public func download(
        _ url: URL,
        headers: [String: String] = [:],
        timeout: TimeInterval? = nil
    ) async throws -> (URL, URLResponse) {
        var request = URLRequest(url: url)
        request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        for (key, value) in headers {
            request.setValue(value, forHTTPHeaderField: key)
        }
        if let timeout {
            request.timeoutInterval = timeout
        }
        do {
            let (tempURL, response) = try await session.download(for: request)
            if let http = response as? HTTPURLResponse, !(200..<400).contains(http.statusCode) {
                throw MusicError.httpStatus(http.statusCode, url.absoluteString)
            }
            return (tempURL, response)
        } catch let error as MusicError {
            throw error
        } catch {
            throw MusicError.invalidResponse("下载失败：\(url.absoluteString)：\(error.localizedDescription)")
        }
    }
}
