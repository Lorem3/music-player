import Foundation
import MusicCore

enum PodcastDownloadState {
    case queued
    case downloading
    case finished
    case failed
}

struct PodcastDownloadTask: Identifiable {
    let id = UUID()
    let episode: PodcastEpisode
    let showTitle: String
    var directory: URL
    var state: PodcastDownloadState = .queued
    var message: String?
    var filePath: String?
    var addedAt = Date()
    var finishedAt: Date?
}

@MainActor
final class PodcastDownloadManager: ObservableObject {
    @Published private(set) var tasks: [PodcastDownloadTask] = []
    @Published private(set) var maxConcurrent = 2

    var onFinished: ((PodcastEpisode, URL) -> Void)?
    var onFailed: ((PodcastEpisode, String) -> Void)?

    private var runners: [UUID: Task<Void, Never>] = [:]
    private let client = PodcastClient.shared
    private let http = HTTPClient.shared

    var downloadingCount: Int { tasks.filter { $0.state == .downloading }.count }
    var pendingBadge: Int {
        tasks.filter { $0.state == .queued || $0.state == .downloading }.count
    }

    @discardableResult
    func enqueue(_ episode: PodcastEpisode, showTitle: String, directory: URL) -> Bool {
        guard episode.isFree else {
            onFailed?(episode, "该单集为付费/会员内容，已跳过")
            return false
        }
        if tasks.contains(where: {
            $0.episode.id == episode.id && $0.state != .failed
        }) {
            return false
        }
        if let index = tasks.firstIndex(where: { $0.episode.id == episode.id && $0.state == .failed }) {
            tasks[index].state = .queued
            tasks[index].message = nil
            tasks[index].filePath = nil
            tasks[index].directory = directory
            pump()
            return true
        }
        tasks.append(PodcastDownloadTask(episode: episode, showTitle: showTitle, directory: directory))
        pump()
        return true
    }

    func enqueue(_ episodes: [PodcastEpisode], showTitle: String, directory: URL) -> Int {
        var added = 0
        for episode in episodes where enqueue(episode, showTitle: showTitle, directory: directory) {
            added += 1
        }
        return added
    }

    func retry(_ id: UUID) {
        guard let index = tasks.firstIndex(where: { $0.id == id }), tasks[index].state == .failed else { return }
        tasks[index].state = .queued
        tasks[index].message = nil
        tasks[index].filePath = nil
        tasks[index].finishedAt = nil
        pump()
    }

    func cancel(_ id: UUID) {
        guard let index = tasks.firstIndex(where: { $0.id == id }) else { return }
        switch tasks[index].state {
        case .queued:
            tasks.remove(at: index)
        case .downloading:
            runners[id]?.cancel()
            runners[id] = nil
            tasks[index].state = .failed
            tasks[index].message = "已取消"
            tasks[index].finishedAt = Date()
        default:
            break
        }
        pump()
    }

    func remove(_ id: UUID) {
        if let index = tasks.firstIndex(where: { $0.id == id }), tasks[index].state == .downloading {
            runners[id]?.cancel()
            runners[id] = nil
        }
        tasks.removeAll { $0.id == id }
        pump()
    }

    func clearFinished() {
        tasks.removeAll { $0.state == .finished || $0.state == .failed }
    }

    func removeAll() {
        for task in tasks where task.state == .downloading {
            runners[task.id]?.cancel()
            runners[task.id] = nil
        }
        tasks = []
    }

    private func pump() {
        while downloadingCount < maxConcurrent {
            guard let index = tasks.firstIndex(where: { $0.state == .queued }) else { break }
            start(tasks[index].id)
        }
    }

    private func start(_ id: UUID) {
        guard let index = tasks.firstIndex(where: { $0.id == id }), tasks[index].state == .queued else { return }
        tasks[index].state = .downloading
        tasks[index].message = nil
        let episode = tasks[index].episode
        let showTitle = tasks[index].showTitle
        let directory = tasks[index].directory

        runners[id] = Task { [weak self] in
            guard let self else { return }
            do {
                let audio = try await self.client.resolve(episode: episode)
                guard audio.isHLS == false else {
                    throw MusicError.noDownloadURL("该单集为 HLS 流，暂不支持离线保存，可在应用内在线播放")
                }
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                let ext = Self.fileExtension(audio: audio)
                let name = PodcastFileNaming.fileName(
                    show: showTitle,
                    episode: episode.title,
                    date: episode.publishedAt,
                    ext: ext
                )
                let target = PodcastFileNaming.uniqueURL(in: directory, name: name)
                let expected = Double(audio.fileSizeBytes ?? 0)
                let timeout = max(60, min(300, expected / 200_000))
                let (tempURL, _) = try await self.http.download(
                    audio.url,
                    headers: audio.headers,
                    timeout: timeout
                )
                guard !Task.isCancelled else { throw CancellationError() }
                if FileManager.default.fileExists(atPath: target.path) {
                    try FileManager.default.removeItem(at: target)
                }
                try FileManager.default.moveItem(at: tempURL, to: target)
                let warning = await Self.writeMetadata(
                    fileURL: target,
                    episode: episode,
                    showTitle: showTitle,
                    fallbackAuthor: episode.author
                )
                self.finish(id: id, fileURL: target, warning: warning)
            } catch is CancellationError {
                self.fail(id: id, message: "已取消")
            } catch {
                self.fail(id: id, message: error.localizedDescription)
            }
        }
    }

    private func finish(id: UUID, fileURL: URL, warning: String?) {
        guard let index = tasks.firstIndex(where: { $0.id == id }) else { return }
        runners[id] = nil
        tasks[index].state = .finished
        tasks[index].filePath = fileURL.path
        tasks[index].message = warning
        tasks[index].finishedAt = Date()
        onFinished?(tasks[index].episode, fileURL)
        pump()
    }

    private func fail(id: UUID, message: String) {
        guard let index = tasks.firstIndex(where: { $0.id == id }) else { return }
        runners[id] = nil
        tasks[index].state = .failed
        tasks[index].message = message
        tasks[index].finishedAt = Date()
        onFailed?(tasks[index].episode, message)
        pump()
    }

    private static func fileExtension(audio: ResolvedAudio) -> String {
        let ext = audio.url.pathExtension.lowercased()
        if ["mp3", "m4a", "aac", "flac", "ogg", "opus", "wav"].contains(ext) { return ext }
        switch audio.format {
        case "MP3": return "mp3"
        case "FLAC": return "flac"
        case "OGG": return "ogg"
        case "AAC": return "aac"
        default: return "m4a"
        }
    }

    private static func writeMetadata(
        fileURL: URL,
        episode: PodcastEpisode,
        showTitle: String,
        fallbackAuthor: String
    ) async -> String? {
        guard AppPreferences.autoEmbedTags else { return nil }
        guard MetadataWriter.supportsWriting(fileURL) else { return nil }
        guard MetadataWriter.ffmpegPath() != nil else {
            return "已保存音频；未检测到 ffmpeg，节目/单集标签未写入"
        }
        let cover = await fetchCover(episode.coverURL)
        let author = episode.author.isEmpty ? fallbackAuthor : episode.author
        let edit = MetadataEdit(
            title: episode.title,
            artist: author.isEmpty ? showTitle : author,
            album: showTitle,
            comment: "播客 · \(showTitle)",
            copyright: episode.pageURL?.absoluteString
        )
        do {
            _ = try await MetadataWriter.write(fileURL: fileURL, edit: edit, coverData: cover)
            return nil
        } catch {
            return "已保存音频，但写入标签失败：\(error.localizedDescription)"
        }
    }

    private static func fetchCover(_ url: URL?) async -> Data? {
        guard let url,
              let (data, response) = try? await HTTPClient.shared.request(url, timeout: 10),
              let http = response as? HTTPURLResponse,
              (200..<400).contains(http.statusCode),
              !data.isEmpty,
              data.count <= 8 * 1024 * 1024 else { return nil }
        guard data.starts(with: [0xFF, 0xD8]) || data.starts(with: [0x89, 0x50, 0x4E, 0x47]) else { return nil }
        return data
    }
}