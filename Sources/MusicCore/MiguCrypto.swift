import Foundation

/// 咪咕 h5 接口在 `signature: 1` 时返回魔数开头的加密 JSON。
public enum MiguCrypto {
    static let magic: [UInt8] = [0xAB, 0xCD, 0x01]

    public static func decrypt(_ data: Data, signature: String?) -> Data {
        let bytes = [UInt8](data)
        guard signature == "1" || bytes.starts(with: magic), bytes.count > 4 else { return data }
        guard let value = ProcessInfo.processInfo.environment["MDL_MIGU_RESPONSE_KEY"], !value.isEmpty else { return Data() }
        let key = Array(value.utf8)
        let seed = bytes[3]
        var plain = [UInt8]()
        plain.reserveCapacity(bytes.count - 4)
        for (index, byte) in bytes[4...].enumerated() {
            plain.append(byte &+ seed &- key[index % key.count])
        }
        return Data(plain)
    }

    public static func json(_ data: Data, signature: String?) -> [String: Any]? {
        let plain = decrypt(data, signature: signature)
        return try? JSONSerialization.jsonObject(with: plain) as? [String: Any]
    }
}
