import Foundation
import AVFoundation

public struct AudioTags: Sendable {
    public var title: String?
    public var artist: String?
    public var album: String?
    public var year: Int?
    public var genre: String?
    public var duration: Double?
    public var artworkData: Data?

    public init() {}

    public var hasArtwork: Bool { artworkData != nil }
}

public enum AudioTagReader {
    public static func read(url: URL) async -> AudioTags {
        var tags = AudioTags()
        let asset = AVURLAsset(url: url)

        if let duration = try? await asset.load(.duration) {
            let seconds = duration.seconds
            if seconds.isFinite, seconds > 0 {
                tags.duration = seconds
            }
        }

        if let common = try? await asset.load(.commonMetadata) {
            for item in common {
                switch item.commonKey {
                case .commonKeyTitle:
                    tags.title = clean(try? await item.load(.stringValue))
                case .commonKeyArtist:
                    tags.artist = clean(try? await item.load(.stringValue))
                case .commonKeyAlbumName:
                    tags.album = clean(try? await item.load(.stringValue))
                case .commonKeyArtwork:
                    tags.artworkData = try? await item.load(.dataValue)
                case .commonKeyCreationDate:
                    if tags.year == nil, let date = try? await item.load(.dateValue) {
                        tags.year = Calendar(identifier: .gregorian).component(.year, from: date)
                    }
                default:
                    break
                }
            }
        }

        if let items = try? await asset.load(.metadata) {
            for item in items {
                let identifier = item.identifier?.rawValue.uppercased() ?? ""
                let keyText = (item.key.map { String(describing: $0) } ?? "").uppercased()
                let haystack = identifier + "|" + keyText

                if tags.title == nil, contains(haystack, ["TITLE", "TIT2", "©NAM", "A9NAM"]) {
                    tags.title = clean(try? await item.load(.stringValue))
                }
                if tags.artist == nil, contains(haystack, ["ARTIST", "TPE1", "©ART", "A9ART"]) {
                    tags.artist = clean(try? await item.load(.stringValue))
                }
                if tags.album == nil, contains(haystack, ["ALBUM", "TALB", "©ALB", "A9ALB"]) {
                    tags.album = clean(try? await item.load(.stringValue))
                }
                if tags.genre == nil, contains(haystack, ["GENRE", "TCON"]) {
                    if let raw = try? await item.load(.stringValue) {
                        tags.genre = normalizedGenre(raw)
                    }
                }
                if tags.year == nil, contains(haystack, ["DATE", "YEAR", "TYER", "TDRC", "©DAY", "A9DAY"]) {
                    if let raw = try? await item.load(.stringValue) {
                        tags.year = parseYear(raw)
                    }
                }
                if tags.artworkData == nil, contains(haystack, ["APIC", "PICTURE"]) {
                    tags.artworkData = try? await item.load(.dataValue)
                }
            }
        }

        if tags.artworkData == nil {
            tags.artworkData = flacPictureData(url: url)
        }

        return tags
    }

    private static func flacPictureData(url: URL) -> Data? {
        guard url.pathExtension.lowercased() == "flac",
              let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        guard let marker = try? handle.read(upToCount: 4),
              marker == Data("fLaC".utf8) else { return nil }
        while true {
            guard let raw = try? handle.read(upToCount: 4), raw.count == 4 else { return nil }
            let bytes = [UInt8](raw)
            let isLast = bytes[0] & 0x80 != 0
            let blockType = bytes[0] & 0x7F
            let length = (Int(bytes[1]) << 16) | (Int(bytes[2]) << 8) | Int(bytes[3])
            if blockType == 6 {
                guard let payload = try? handle.read(upToCount: length), payload.count == length else { return nil }
                return pictureData(from: payload)
            }
            guard (try? handle.seek(toOffset: handle.offsetInFile + UInt64(length))) != nil else { return nil }
            if isLast { return nil }
        }
    }

    /// FLAC 的 METADATA_BLOCK_PICTURE 布局：
    /// type(4) mimeLen(4) mime descLen(4) desc width(4) height(4) depth(4) colors(4) dataLen(4) data
    private static func pictureData(from payload: Data) -> Data? {
        let bytes = [UInt8](payload)
        func be32(_ index: Int) -> Int? {
            guard index >= 0, index + 4 <= bytes.count else { return nil }
            return (Int(bytes[index]) << 24) | (Int(bytes[index + 1]) << 16)
                | (Int(bytes[index + 2]) << 8) | Int(bytes[index + 3])
        }
        var index = 4
        guard let mimeLength = be32(index) else { return nil }
        index += 4 + mimeLength
        guard let descriptionLength = be32(index) else { return nil }
        index += 4 + descriptionLength + 16
        guard let dataLength = be32(index) else { return nil }
        index += 4
        guard dataLength > 0, index + dataLength <= bytes.count else { return nil }
        return Data(bytes[index..<(index + dataLength)])
    }

    public static func parseYear(_ raw: String) -> Int? {
        let chars = Array(raw)
        guard chars.count >= 4 else { return nil }
        for start in 0...(chars.count - 4) {
            let slice = chars[start...(start + 3)]
            guard slice.allSatisfy(\.isNumber), let year = Int(String(slice)) else { continue }
            if (1900...2100).contains(year) { return year }
        }
        return nil
    }

    static func normalizedGenre(_ raw: String) -> String? {
        guard let value = clean(raw) else { return nil }
        let lowered = value.lowercased()
        if ["kuwo", "kugou", "netease", "qishui", "audius", "unknown"].contains(lowered) { return nil }
        return value
    }

    private static func contains(_ haystack: String, _ needles: [String]) -> Bool {
        needles.contains { haystack.contains($0) }
    }

    private static func clean(_ value: String?) -> String? {
        guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
            return nil
        }
        return trimmed
    }
}
