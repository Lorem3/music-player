import Foundation
import AVFoundation

public struct DownloadOutcome: Sendable {
    public let song: Song
    public let success: Bool
    public let filePath: String?
    public let message: String?
    public let vipRequired: Bool
    public let warning: String?

    public init(
        song: Song,
        success: Bool,
        filePath: String? = nil,
        message: String? = nil,
        vipRequired: Bool = false,
        warning: String? = nil
    ) {
        self.song = song
        self.success = success
        self.filePath = filePath
        self.message = message
        self.vipRequired = vipRequired
        self.warning = warning
    }
}

public enum DownloadService {
    private static let audioExtensions: Set<String> = ["mp3", "flac", "m4a", "aac", "wav", "ogg", "ape"]

    public static func download(song: Song, to directory: URL) async -> DownloadOutcome {
        do {
            return try await attemptDownload(song: song, to: directory, fullTrack: song.source == .qishui ? song : nil)
        } catch {
            guard !Task.isCancelled, AppPreferences.crossSourceFallback,
                  isAvailabilityIssue(error, source: song.source) else {
                return failureOutcome(song: song, error: error)
            }
            if let fallback = await downloadFromAlternateSource(song: song, to: directory) {
                return fallback
            }
            let original = failureOutcome(song: song, error: error)
            return DownloadOutcome(
                song: song,
                success: false,
                message: (original.message ?? "下载失败") + "（未找到可下载的跨平台版本）",
                vipRequired: original.vipRequired
            )
        }
    }

    private static func attemptDownload(song: Song, to directory: URL, fullTrack: Song? = nil) async throws -> DownloadOutcome {
        do {
            return try await performDownload(song: song, to: directory, fullTrack: fullTrack)
        } catch {
            if !Task.isCancelled, song.source == .qishui,
               QishuiCookieSync.isAutoSyncEnabled,
               isQishuiAuthIssue(error),
               let refreshed = try? await QishuiCookieSync.refreshFromLocalApp(),
               refreshed.changed {
                return try await performDownload(song: song, to: directory, fullTrack: fullTrack)
            }
            throw error
        }
    }

    private static func downloadFromAlternateSource(song: Song, to directory: URL, reason: String = "暂不可下载") async -> DownloadOutcome? {
        if song.source == .qishui {
            var reference = song
            if (reference.durationSeconds ?? 0) <= 0, let id = song.payload.qishuiID {
                reference.durationSeconds = (try? await QishuiClient().track(trackID: id))?.durationSeconds
            }
            return await QishuiAudioFallback.firstMatch(for: reference, attempt: { match, _ in
                let outcome = try await attemptDownload(song: match, to: directory, fullTrack: reference)
                return alternateOutcome(outcome, original: song, reason: reason)
            })
        }
        let query = TrackQuery(song: song)
        for source in QishuiAudioFallback.standardSources where source != song.source {
            let candidates = await TrackMatcher.rankedCandidates(query, sources: [source], limit: 8)
            for match in candidates.prefix(4) {
                guard let outcome = try? await attemptDownload(song: match, to: directory),
                      outcome.success else { continue }
                return alternateOutcome(outcome, original: song, reason: reason)
            }
        }
        return nil
    }

    private static func alternateOutcome(_ outcome: DownloadOutcome, original: Song, reason: String) -> DownloadOutcome {
        DownloadOutcome(
            song: outcome.song,
            success: true,
            filePath: outcome.filePath,
            message: "\(original.source.displayName)\(reason)，已自动改用\(outcome.song.source.displayName)版本",
            warning: outcome.warning
        )
    }

    private static func isAvailabilityIssue(_ error: Error, source: MusicSource) -> Bool {
        if let musicError = error as? MusicError {
            switch musicError {
            case .noDownloadURL: return true
            case .httpStatus, .invalidResponse, .parseFailed:
                if source == .qishui { return true }
            default: break
            }
        }
        let message = error.localizedDescription
        return ["版权", "试听", "会员", "不可用", "下架", "无法播放"].contains { message.contains($0) }
    }

    private static func performDownload(song: Song, to directory: URL, fullTrack: Song?) async throws -> DownloadOutcome {
        let http = HTTPClient.shared
        let audio = try await StreamService.resolveAudio(song: song, http: http)
        if fullTrack != nil, audio.isPreview {
            throw MusicError.noDownloadURL("\(song.source.displayName)仅提供试听片段")
        }
        // Apple / Spotify 只给试听片段：优先换到能下整曲的平台
        if audio.isPreview, AppPreferences.crossSourceFallback,
           let full = await downloadFromAlternateSource(song: song, to: directory, reason: "只提供试听片段") {
            return full
        }
        if audio.isHLS {
            guard let ffmpeg = MetadataWriter.ffmpegPath() else {
                throw MusicError.noDownloadURL("\(song.source.displayName) 仅提供 HLS 流，安装 ffmpeg 后可下载为普通音频文件")
            }
            return try await downloadHLS(song: song, audio: audio, directory: directory, ffmpeg: ffmpeg, fullTrack: fullTrack)
        }
        _ = try await DownloadPreflight.probe(audio, http: http)
        let resolved = Resolved(url: audio.url, suggestedExtension: audio.format.lowercased())
        let expectedBytes = Double(audio.fileSizeBytes ?? 0)
        let transferTimeout = max(120, min(900, expectedBytes / 100_000))
        let (tempURL, response) = try await http.download(
            resolved.url,
            headers: audio.headers,
            timeout: transferTimeout
        )
        defer { try? FileManager.default.removeItem(at: tempURL) }
        guard let httpResponse = response as? HTTPURLResponse else {
            throw MusicError.invalidResponse("下载响应无效")
        }
        let contentType = httpResponse.value(forHTTPHeaderField: "Content-Type")?.lowercased() ?? ""
        let finalURL = httpResponse.url?.absoluteString.lowercased() ?? ""
        if contentType.contains("text/html") || finalURL.contains("/404") {
            throw MusicError.noDownloadURL("\(song.source.displayName) 未提供可下载音频（可能是会员专享或无版权）")
        }

        let attributes = try? FileManager.default.attributesOfItem(atPath: tempURL.path)
        let size = (attributes?[.size] as? NSNumber)?.int64Value ?? 0
        guard size > 1024 else {
            throw MusicError.noDownloadURL("下载内容为空或过小")
        }

        Self.stripLeadingID3BeforFTYP(at: tempURL)
        var ext = chooseExtension(resolved: resolved, fallback: song.format)
        if Self.sniffContainer(at: tempURL) == .mp4 { ext = "m4a" }
        let localURL = fullTrack == nil
            ? tempURL
            : tempURL.deletingLastPathComponent().appendingPathComponent("mdl-\(UUID().uuidString).\(ext)")
        defer { if localURL != tempURL { try? FileManager.default.removeItem(at: localURL) } }
        var previewWarning: String?
        if let fullTrack {
            try FileManager.default.moveItem(at: tempURL, to: localURL)
            try await validateFullTrack(at: localURL, audio: audio, reference: fullTrack)
        } else if let expected = song.durationSeconds, expected > 60,
           let actual = await audioDurationSeconds(at: tempURL),
           actual < Double(expected) * 0.6 {
            if audio.isPreview {
                previewWarning = "\(song.source.displayName)仅提供约 \(Int(actual)) 秒试听片段"
            } else {
                throw MusicError.noDownloadURL("获取到的是试听片段（\(Int(actual)) 秒 / 共 \(expected) 秒），该歌曲可能需要会员")
            }
        }

        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let baseName = fileBaseName(for: song)
        let destination = directory.appendingPathComponent("\(baseName).\(ext)")
        if FileManager.default.fileExists(atPath: destination.path) {
            try? FileManager.default.removeItem(at: destination)
        }
        try FileManager.default.moveItem(at: localURL, to: destination)

        let lyric = (try? await lyric(for: song)) ?? nil
        if let lyric, !lyric.isEmpty {
            let lyricURL = directory.appendingPathComponent("\(baseName).lrc")
            try? lyric.write(to: lyricURL, atomically: true, encoding: .utf8)
        }

        let enrichment = await PostDownloadPipeline.enrich(
            fileURL: destination,
            song: song,
            lyrics: lyric
        )
        let warning = [previewWarning, enrichment.warning].compactMap { $0 }.joined(separator: "；")
        return DownloadOutcome(
            song: song,
            success: true,
            filePath: destination.path,
            warning: warning.isEmpty ? nil : warning
        )
    }

    private static func downloadHLS(song: Song, audio: ResolvedAudio, directory: URL, ffmpeg: String, fullTrack: Song?) async throws -> DownloadOutcome {
        let fm = FileManager.default
        let tempDir = fm.temporaryDirectory.appendingPathComponent("mdl-hls-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tempDir) }
        let headerArgument = audio.headers.map { "\($0.key): \($0.value)\r\n" }.joined()
        let urlText = audio.url.absoluteString
        var attempts: [(ext: String, codec: [String])] = []
        if urlText.lowercased().contains("mp3") {
            attempts.append(("mp3", []))
        }
        attempts.append(("m4a", ["-c:a", "aac", "-b:a", "192k"]))
        var produced: URL?
        var lastError = ""
        for attempt in attempts {
            let output = tempDir.appendingPathComponent("audio.\(attempt.ext)")
            var arguments = ["-hide_banner", "-loglevel", "error", "-y"]
            if !headerArgument.isEmpty {
                arguments += ["-headers", headerArgument]
            }
            arguments += ["-i", urlText, "-vn"]
            arguments += attempt.codec.isEmpty ? ["-c", "copy"] : attempt.codec
            arguments.append(output.path)
            let result = try await runProcess(ffmpeg, arguments)
            let size = (try? output.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            if result.status == 0, size > 1024 {
                produced = output
                break
            }
            lastError = result.message
        }
        guard let tempURL = produced else {
            throw MusicError.noDownloadURL("HLS 音频转换失败：\(lastError)")
        }

        if let fullTrack {
            try await validateFullTrack(at: tempURL, audio: audio, reference: fullTrack)
        } else if let expected = song.durationSeconds, expected > 60,
           let actual = await audioDurationSeconds(at: tempURL),
           actual < Double(expected) * 0.6 {
            throw MusicError.noDownloadURL("获取到的是试听片段（\(Int(actual)) 秒 / 共 \(expected) 秒）")
        }

        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        let baseName = fileBaseName(for: song)
        let destination = directory.appendingPathComponent("\(baseName).\(tempURL.pathExtension)")
        if fm.fileExists(atPath: destination.path) {
            try? fm.removeItem(at: destination)
        }
        try fm.moveItem(at: tempURL, to: destination)

        let lyric = (try? await lyric(for: song)) ?? nil
        if let lyric, !lyric.isEmpty {
            let lyricURL = directory.appendingPathComponent("\(baseName).lrc")
            try? lyric.write(to: lyricURL, atomically: true, encoding: .utf8)
        }
        let enrichment = await PostDownloadPipeline.enrich(fileURL: destination, song: song, lyrics: lyric)
        return DownloadOutcome(song: song, success: true, filePath: destination.path, warning: enrichment.warning)
    }

    private static func runProcess(_ executable: String, _ arguments: [String]) async throws -> (status: Int32, message: String) {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let process = Process()
                process.executableURL = URL(fileURLWithPath: executable)
                process.arguments = arguments
                let errorPipe = Pipe()
                process.standardError = errorPipe
                process.standardOutput = Pipe()
                do {
                    try process.run()
                    let data = errorPipe.fileHandleForReading.readDataToEndOfFile()
                    process.waitUntilExit()
                    continuation.resume(returning: (process.terminationStatus, String(data: data, encoding: .utf8) ?? ""))
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    private static func failureOutcome(song: Song, error: Error) -> DownloadOutcome {
        let message = error.localizedDescription
        return DownloadOutcome(
            song: song,
            success: false,
            message: message,
            vipRequired: message.contains("会员")
        )
    }

    private static func isQishuiAuthIssue(_ error: Error) -> Bool {
        let message = error.localizedDescription
        return message.contains("试听")
            || message.contains("Cookie")
            || message.contains("未获取到完整音频")
            || message.contains("会员专享")
            || message.contains("登录")
    }

    private struct Resolved {
        let url: URL
        let suggestedExtension: String?
    }

    private enum Container { case mp4, other }

    private static func sniffContainer(at url: URL) -> Container {
        guard let handle = try? FileHandle(forReadingFrom: url), let head = try? handle.read(upToCount: 12) else { return .other }
        defer { try? handle.close() }
        if head.count >= 12, head[4..<8] == Data("ftyp".utf8) { return .mp4 }
        return .other
    }

    /// 部分解析站会在 MP4 前拼接 ID3 头，播放器会判定为损坏；检测到后剥掉。
    private static func stripLeadingID3BeforFTYP(at url: URL) {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return }
        defer { try? handle.close() }
        guard let head = try? handle.read(upToCount: 10), head.count == 10, head.prefix(3) == Data("ID3".utf8) else { return }
        let tagSize = (Int(head[6] & 0x7F) << 21) | (Int(head[7] & 0x7F) << 14) | (Int(head[8] & 0x7F) << 7) | Int(head[9] & 0x7F)
        let footer = (head[3] == 4 && head[5] & 0x10 != 0) ? 10 : 0
        let offset = 10 + tagSize + footer
        guard (try? handle.seek(toOffset: UInt64(offset))) != nil else { return }
        guard let probe = try? handle.read(upToCount: 8), probe.count >= 8,
              probe[4..<8] == Data("ftyp".utf8) else { return }
        guard let data = try? Data(contentsOf: url), data.count > offset else { return }
        try? data.subdata(in: offset..<data.count).write(to: url, options: .atomic)
    }

    private static func chooseExtension(resolved: Resolved, fallback: String) -> String {
        var candidates: [String] = []
        let pathExtension = resolved.url.pathExtension.lowercased()
        if !pathExtension.isEmpty {
            candidates.append(pathExtension)
        }
        if let suggested = resolved.suggestedExtension?.lowercased(), !suggested.isEmpty {
            candidates.append(suggested)
        }
        if !fallback.isEmpty {
            candidates.append(fallback.lowercased())
        }
        for candidate in candidates where audioExtensions.contains(candidate) {
            return candidate
        }
        return "mp3"
    }

    public static func fileBaseName(for song: Song) -> String {
        var parts: [String] = [song.songName, song.singers]
        if !song.album.isEmpty { parts.append(song.album) }
        if !song.identifier.isEmpty { parts.append(song.identifier) }
        let joined = parts.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }.joined(separator: "-")
        let sanitized = TextUtils.sanitizeFilename(joined)
        return sanitized.isEmpty ? "未命名歌曲" : sanitized
    }

    private static func audioDurationSeconds(at url: URL) async -> Double? {
        let asset = AVURLAsset(url: url)
        guard let duration = try? await asset.load(.duration) else { return nil }
        let seconds = duration.seconds
        return seconds.isFinite && seconds > 0 ? seconds : nil
    }

    private static func validateFullTrack(at url: URL, audio: ResolvedAudio, reference: Song) async throws {
        let expected = reference.durationSeconds.flatMap { $0 > 0 ? $0 : nil } ?? audio.expectedDurationSeconds
        try await QishuiAudioFallback.validateAudio(AVURLAsset(url: url), expected: expected)
        try Task.checkCancellation()
    }

    public static func lyric(for song: Song) async throws -> String? {
        if let native = try? await MusicProviderRegistry.lyric(for: song),
           !native.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return native
        }
        return await LyricsMatcher.lyric(for: song)
    }
}
