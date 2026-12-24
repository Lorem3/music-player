import Foundation
import SQLite3

public struct QishuiCookieSyncOutcome: Sendable {
    public let account: QishuiAccount
    public let changed: Bool

    public init(account: QishuiAccount, changed: Bool) {
        self.account = account
        self.changed = changed
    }
}

public enum QishuiCookieSync {
    public enum SyncError: LocalizedError {
        case databaseMissing
        case databaseUnreadable(String)
        case permissionDenied
        case sessionMissing
        case invalid(String)

        public var errorDescription: String? {
            switch self {
            case .databaseMissing:
                return "未找到本机汽水音乐登录数据，请先打开汽水音乐 App 并确认已登录"
            case .databaseUnreadable(let stage):
                return "无法读取本机汽水音乐登录数据（\(stage)），请确认应用有读取权限后重试"
            case .permissionDenied:
                return "系统未授予「完全磁盘访问权限」，无法读取本机汽水音乐登录数据。请在 系统设置 → 隐私与安全性 → 完全磁盘访问权限 中启用本应用后再试"
            case .sessionMissing:
                return "本机汽水音乐 Cookie 中没有有效登录会话，请在本机 App 内重新登录"
            case .invalid(let message):
                return "本机汽水音乐登录状态校验失败：\(message)"
            }
        }
    }

    private static let autoSyncKey = "qishui.autosync.local"
    private static let chromeEpochOffset: TimeInterval = 11_644_473_600

    public static var isAutoSyncEnabled: Bool {
        if UserDefaults.standard.object(forKey: autoSyncKey) == nil { return false }
        return UserDefaults.standard.bool(forKey: autoSyncKey)
    }

    public static func setAutoSyncEnabled(_ enabled: Bool) {
        UserDefaults.standard.set(enabled, forKey: autoSyncKey)
    }

    public static var localDatabaseURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Containers/com.soda.music/Data/Library/Application Support/SodaMusic/Cookies")
    }

    public static var hasLocalDatabase: Bool {
        FileManager.default.fileExists(atPath: localDatabaseURL.path)
    }

    @discardableResult
    public static func refreshFromLocalApp() async throws -> QishuiCookieSyncOutcome {
        let header = try readSessionCookie()
        let previous = QishuiAuth.cookie
        do {
            let account = try await QishuiClient().account(cookie: header)
            let changed = previous != header
            if changed {
                QishuiAuth.save(header)
            }
            return QishuiCookieSyncOutcome(account: account, changed: changed)
        } catch {
            throw SyncError.invalid(error.localizedDescription)
        }
    }

    private static func readSessionCookie() throws -> String {
        guard hasLocalDatabase else { throw SyncError.databaseMissing }
        let cookies = try loadCookies()
        var seen = Set<String>()
        var pairs: [String] = []
        for cookie in cookies where seen.insert(cookie.name).inserted {
            pairs.append("\(cookie.name)=\(cookie.value)")
        }
        let header = pairs.joined(separator: "; ")
        guard let normalized = QishuiAuth.normalize(header) else {
            throw SyncError.sessionMissing
        }
        return normalized
    }

    private static func loadCookies() throws -> [(name: String, value: String)] {
        var lastError: Error?
        for attempt in 0..<3 {
            do {
                return try loadCookiesOnce()
            } catch SyncError.permissionDenied {
                throw SyncError.permissionDenied
            } catch {
                lastError = error
                if attempt < 2 { Thread.sleep(forTimeInterval: 0.15) }
            }
        }
        throw lastError ?? SyncError.databaseUnreadable("open")
    }

    private static func loadCookiesOnce() throws -> [(name: String, value: String)] {
        var handle: OpaquePointer?
        let openCode = sqlite3_open_v2(localDatabaseURL.path, &handle, SQLITE_OPEN_READONLY, nil)
        guard openCode == SQLITE_OK else {
            let message = handle.map { String(cString: sqlite3_errmsg($0)) } ?? "code \(openCode)"
            if let handle { sqlite3_close(handle) }
            if message.lowercased().contains("authorization denied") {
                throw SyncError.permissionDenied
            }
            throw SyncError.databaseUnreadable("open: \(message)")
        }
        defer { sqlite3_close(handle) }
        sqlite3_busy_timeout(handle, 800)

        let sql = """
            SELECT name, value, expires_utc
            FROM cookies
            WHERE host_key LIKE '%qishui.com' AND value IS NOT NULL AND length(value) > 0
            ORDER BY last_update_utc DESC
            """
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(handle, sql, -1, &statement, nil) == SQLITE_OK else {
            throw SyncError.databaseUnreadable("prepare: \(String(cString: sqlite3_errmsg(handle)))")
        }
        defer { sqlite3_finalize(statement) }

        let nowChrome = (Date().timeIntervalSince1970 + chromeEpochOffset) * 1_000_000
        var cookies: [(name: String, value: String)] = []
        var stepCode = sqlite3_step(statement)
        while stepCode == SQLITE_ROW {
            if let nameText = sqlite3_column_text(statement, 0),
               let valueText = sqlite3_column_text(statement, 1) {
                let expires = sqlite3_column_int64(statement, 2)
                if expires == 0 || Double(expires) >= nowChrome {
                    cookies.append((String(cString: nameText), String(cString: valueText)))
                }
            }
            stepCode = sqlite3_step(statement)
        }
        guard stepCode == SQLITE_DONE else { throw SyncError.databaseUnreadable("step: \(String(cString: sqlite3_errmsg(handle)))") }
        return cookies
    }
}