import Foundation

public enum PostDownloadPipeline {
    public struct Result: Sendable {
        public let warning: String?
        public let fields: [String]

        public init(warning: String? = nil, fields: [String] = []) {
            self.warning = warning
            self.fields = fields
        }
    }

    public static func enrich(fileURL: URL, song: Song, lyrics: String?) async -> Result {
        guard AppPreferences.autoEmbedTags else { return Result() }
        guard MetadataWriter.supportsWriting(fileURL) else {
            return Result(warning: "已下载音频，但 .\(fileURL.pathExtension) 暂不支持自动写入标签")
        }
        guard MetadataWriter.ffmpegPath() != nil else {
            AppPreferences.hasShownFFmpegHint = true
            return Result(warning: "已下载音频，但未检测到 ffmpeg，标签/封面/歌词未写入。安装 ffmpeg 后可在设置中重新整理")
        }

        var commentParts: [String] = []
        if let license = song.license, !license.isEmpty { commentParts.append("License: \(license)") }
        if let attribution = song.attribution, !attribution.isEmpty { commentParts.append("Credit: \(attribution)") }
        let comment = commentParts.isEmpty ? nil : commentParts.joined(separator: " | ")

        let edit = MetadataEdit(
            title: song.songName.isEmpty ? nil : song.songName,
            artist: song.singers.isEmpty ? nil : song.singers,
            album: song.album.isEmpty ? nil : song.album,
            lyrics: AppPreferences.embedLyrics ? lyrics : nil,
            comment: comment,
            copyright: song.attribution ?? song.license
        )

        var coverData: Data?
        if let coverURL = song.coverURL, fileURL.pathExtension.lowercased() != "wav" {
            coverData = await fetchCover(coverURL)
        }

        do {
            let result = try await MetadataWriter.write(fileURL: fileURL, edit: edit, coverData: coverData)
            return Result(fields: result.fields)
        } catch {
            return Result(warning: "已下载音频，但自动写入标签失败：\(error.localizedDescription)")
        }
    }

    private static func fetchCover(_ url: URL) async -> Data? {
        guard let (data, response) = try? await HTTPClient.shared.request(url, timeout: 10),
              let http = response as? HTTPURLResponse,
              (200..<400).contains(http.statusCode),
              !data.isEmpty,
              data.count <= 8 * 1024 * 1024 else {
            return nil
        }
        guard data.starts(with: [0xFF, 0xD8]) || data.starts(with: [0x89, 0x50, 0x4E, 0x47]) else {
            return nil
        }
        return data
    }
}