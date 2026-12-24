import Foundation
import AVFoundation

public struct MetadataEdit: Sendable {
    public var title: String?
    public var artist: String?
    public var album: String?
    public var year: Int?
    public var coverData: Data?
    public var lyrics: String?
    public var comment: String?
    public var copyright: String?

    public init(
        title: String? = nil,
        artist: String? = nil,
        album: String? = nil,
        year: Int? = nil,
        coverData: Data? = nil,
        lyrics: String? = nil,
        comment: String? = nil,
        copyright: String? = nil
    ) {
        self.title = title
        self.artist = artist
        self.album = album
        self.year = year
        self.coverData = coverData
        self.lyrics = lyrics
        self.comment = comment
        self.copyright = copyright
    }

    public var isEmpty: Bool {
        title == nil && artist == nil && album == nil && year == nil
            && coverData == nil && lyrics == nil && comment == nil && copyright == nil
    }
}

public struct MetadataWriteResult: Sendable {
    public let fields: [String]
    public let coverEmbedded: Bool
}

public enum MetadataWriteError: LocalizedError {
    case ffmpegMissing
    case unsupportedFormat(String)
    case failed(String)
    case verifyFailed

    public var errorDescription: String? {
        switch self {
        case .ffmpegMissing: return "未找到 ffmpeg，请先安装（brew install ffmpeg）"
        case .unsupportedFormat(let ext): return "暂不支持写入 .\(ext) 格式"
        case .failed(let message): return "写入失败：\(message)"
        case .verifyFailed: return "写入后校验失败，已保留原文件"
        }
    }
}

public enum MetadataWriter {
    private static let supportedExtensions: Set<String> = ["mp3", "flac", "m4a", "aac", "wav", "ogg"]

    public static func ffmpegPath() -> String? {
        if let override = ProcessInfo.processInfo.environment["MDL_FFMPEG_PATH"],
           FileManager.default.isExecutableFile(atPath: override) {
            return override
        }
        let candidates = [
            "/opt/homebrew/bin/ffmpeg",
            "/usr/local/bin/ffmpeg",
            "/usr/bin/ffmpeg",
        ]
        if let found = candidates.first(where: { FileManager.default.isExecutableFile(atPath: $0) }) {
            return found
        }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/which")
        process.arguments = ["ffmpeg"]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return nil }
        process.waitUntilExit()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        let path = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        return FileManager.default.isExecutableFile(atPath: path) ? path : nil
    }

    public static func supportsWriting(_ url: URL) -> Bool {
        supportedExtensions.contains(url.pathExtension.lowercased())
    }

    public static func write(fileURL: URL, edit: MetadataEdit, coverData: Data? = nil) async throws -> MetadataWriteResult {
        guard !edit.isEmpty else { return MetadataWriteResult(fields: [], coverEmbedded: false) }
        guard let ffmpeg = ffmpegPath() else { throw MetadataWriteError.ffmpegMissing }
        let ext = fileURL.pathExtension.lowercased()
        guard supportedExtensions.contains(ext) else { throw MetadataWriteError.unsupportedFormat(ext) }

        let cover = coverData ?? edit.coverData
        let supportsCover = ext != "wav"
        let useCover = supportsCover ? cover : nil

        let fm = FileManager.default
        let originalDate = (try? fm.attributesOfItem(atPath: fileURL.path)[.modificationDate]) as? Date
        let tempURL = fileURL.deletingLastPathComponent()
            .appendingPathComponent(".mdl-\(UUID().uuidString).\(ext)")

        var coverTempURL: URL?
        defer {
            try? fm.removeItem(at: tempURL)
            if let coverTempURL { try? fm.removeItem(at: coverTempURL) }
        }

        if let useCover, !useCover.isEmpty {
            let coverExt = Self.imageExtension(for: useCover)
            let url = fm.temporaryDirectory.appendingPathComponent("mdl-cover-\(UUID().uuidString).\(coverExt)")
            try useCover.write(to: url)
            coverTempURL = url
        }

        var args = ["-y", "-hide_banner", "-loglevel", "error", "-i", fileURL.path]
        if let coverTempURL {
            args += ["-i", coverTempURL.path]
        }
        args += ["-map", "0:a", "-map_metadata", "0", "-c:a", "copy"]
        if coverTempURL != nil {
            args += ["-map", "1:0", "-c:v", ext == "mp3" ? "mjpeg" : "copy"]
        }

        var fields: [String] = []
        if let title = edit.title {
            args += ["-metadata", "title=\(title)"]
            fields.append("标题")
        }
        if let artist = edit.artist {
            args += ["-metadata", "artist=\(artist)"]
            fields.append("歌手")
        }
        if let album = edit.album {
            args += ["-metadata", "album=\(album)"]
            fields.append("专辑")
        }
        if let year = edit.year {
            args += ["-metadata", "date=\(year)"]
            fields.append("年份")
        }
        if let lyrics = edit.lyrics?.trimmingCharacters(in: .whitespacesAndNewlines), !lyrics.isEmpty {
            args += ["-metadata", "lyrics=\(lyrics.prefix(60_000))"]
            fields.append("歌词")
        }
        if let comment = edit.comment?.trimmingCharacters(in: .whitespacesAndNewlines), !comment.isEmpty {
            args += ["-metadata", "comment=\(comment.prefix(2_000))"]
            fields.append("备注")
        }
        if let copyright = edit.copyright?.trimmingCharacters(in: .whitespacesAndNewlines), !copyright.isEmpty {
            args += ["-metadata", "copyright=\(copyright.prefix(2_000))"]
            fields.append("版权")
        }
        if coverTempURL != nil {
            args += ["-metadata:s:v", "title=Cover", "-metadata:s:v", "comment=Front Cover"]
            if ext == "flac" || ext == "m4a" || ext == "aac" || ext == "ogg" {
                args += ["-disposition:v", "attached_pic"]
            }
            fields.append("封面")
        }
        if ext == "mp3" {
            args += ["-id3v2_version", "3"]
        }
        args.append(tempURL.path)

        do {
            try await run(ffmpeg, args)
        } catch {
            guard coverTempURL != nil else {
                throw MetadataWriteError.failed(Self.describe(error, ffmpeg: ffmpeg, args: args))
            }
            let retry = try await write(fileURL: fileURL, edit: MetadataEdit(
                title: edit.title,
                artist: edit.artist,
                album: edit.album,
                year: edit.year,
                lyrics: edit.lyrics,
                comment: edit.comment,
                copyright: edit.copyright
            ))
            var names = retry.fields
            names.append("封面（写入失败，已跳过）")
            return MetadataWriteResult(fields: names, coverEmbedded: false)
        }

        let size = (try? fm.attributesOfItem(atPath: tempURL.path)[.size] as? NSNumber)?.int64Value ?? 0
        guard size > 1024 else { throw MetadataWriteError.verifyFailed }
        let asset = AVURLAsset(url: tempURL)
        guard let duration = try? await asset.load(.duration), duration.seconds.isFinite, duration.seconds > 0 else {
            throw MetadataWriteError.verifyFailed
        }

        do {
            _ = try fm.replaceItemAt(fileURL, withItemAt: tempURL, backupItemName: nil, options: [])
        } catch {
            throw MetadataWriteError.failed("替换原文件失败：\(error.localizedDescription)")
        }
        if let originalDate {
            try? fm.setAttributes([.modificationDate: originalDate], ofItemAtPath: fileURL.path)
        }
        return MetadataWriteResult(fields: fields, coverEmbedded: coverTempURL != nil)
    }

    private static func run(_ executable: String, _ args: [String]) async throws {
        try await Task.detached(priority: .userInitiated) {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: executable)
            process.arguments = args
            let errorPipe = Pipe()
            process.standardOutput = FileHandle.nullDevice
            process.standardError = errorPipe
            try process.run()
            let errorData = errorPipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            guard process.terminationStatus == 0 else {
                let message = String(decoding: errorData.prefix(600), as: UTF8.self)
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                throw MetadataWriteError.failed(message.isEmpty ? "ffmpeg 退出码 \(process.terminationStatus)" : message)
            }
        }.value
    }

    private static func describe(_ error: Error, ffmpeg: String, args: [String]) -> String {
        if let localized = error as? LocalizedError, let description = localized.errorDescription {
            return description
        }
        return error.localizedDescription
    }

    private static func imageExtension(for data: Data) -> String {
        if data.starts(with: [0x89, 0x50, 0x4E, 0x47]) { return "png" }
        return "jpg"
    }
}
