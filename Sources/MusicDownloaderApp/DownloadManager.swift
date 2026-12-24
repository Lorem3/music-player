import SwiftUI
import MusicCore

enum DownloadTaskState {
    case queued
    case downloading
    case paused
    case finished
    case failed
}

struct DownloadTask: Identifiable {
    let id = UUID()
    let song: Song
    var directory: URL
    var state: DownloadTaskState = .queued
    var message: String?
    var filePath: String?
    var vipRequired = false
    var attempt = 0
    var addedAt = Date()
    var startedAt: Date?
    var finishedAt: Date?
}

struct DownloadEnqueueSummary {
    var added = 0
    var skippedExisting = 0
    var skippedDuplicate = 0
}

/// 以「歌名 + 歌手」判定是否同一首歌，跨音源也能命中同一个本地文件。
enum DownloadSongKey {
    static func content(_ song: Song) -> String {
        let title = identity(song.songName)
        guard !title.isEmpty else { return "id|\(song.source.rawValue)|\(song.identifier)" }
        return "\(title)|\(identity(song.singers))"
    }

    static func identity(_ text: String) -> String {
        var scalars = String.UnicodeScalarView()
        for scalar in text.lowercased().unicodeScalars where CharacterSet.alphanumerics.contains(scalar) {
            scalars.append(scalar)
        }
        return String(scalars)
    }
}

@MainActor
final class DownloadManager: ObservableObject {
    @Published private(set) var tasks: [DownloadTask] = []
    @Published private(set) var maxConcurrent = 3

    var onSucceeded: ((Song, URL) -> Void)?
    var onFailed: ((Song, Bool) -> Void)?
    var onDrained: ((Int, Int) -> Void)?
    /// 查询本地音乐库中是否已有同歌名 + 歌手的文件，命中则复用、不再下载。
    var findLocalTrack: ((Song) -> URL?)?

    private var runners: [UUID: Task<Void, Never>] = [:]
    private var hadActiveWork = false
    private var sessionStart: Date?
    private var nextStart: [MusicSource: Date] = [:]
    private var gateTask: Task<Void, Never>?

    var downloadingCount: Int { tasks.filter { $0.state == .downloading }.count }
    var queuedCount: Int { tasks.filter { $0.state == .queued }.count }
    var pausedCount: Int { tasks.filter { $0.state == .paused }.count }
    var finishedCount: Int { tasks.filter { $0.state == .finished }.count }
    var failedCount: Int { tasks.filter { $0.state == .failed }.count }
    var pendingBadge: Int { downloadingCount + queuedCount + pausedCount }
    var hasUnfinished: Bool {
        tasks.contains { $0.state == .queued || $0.state == .downloading || $0.state == .paused }
    }

    func setMaxConcurrent(_ value: Int) {
        let clamped = max(1, min(6, value))
        if maxConcurrent != clamped {
            maxConcurrent = clamped
        }
        pump()
    }

    @discardableResult
    func enqueue(_ songs: [Song], directory: URL) -> DownloadEnqueueSummary {
        var summary = DownloadEnqueueSummary()
        var batchKeys: Set<String> = []
        for song in songs {
            let key = DownloadSongKey.content(song)
            guard batchKeys.insert(key).inserted else {
                summary.skippedDuplicate += 1
                continue
            }
            if tasks.contains(where: {
                DownloadSongKey.content($0.song) == key
                    && ($0.state == .queued || $0.state == .downloading || $0.state == .paused)
            }) {
                summary.skippedDuplicate += 1
                continue
            }
            if let index = tasks.firstIndex(where: { DownloadSongKey.content($0.song) == key && $0.state == .failed }) {
                tasks[index].state = .queued
                tasks[index].directory = directory
                tasks[index].message = nil
                tasks[index].vipRequired = false
                tasks[index].filePath = nil
                tasks[index].startedAt = nil
                tasks[index].finishedAt = nil
                summary.added += 1
                continue
            }
            if let existing = findLocalTrack?(song),
               FileManager.default.fileExists(atPath: existing.path) {
                summary.skippedExisting += 1
                continue
            }
            if tasks.contains(where: {
                DownloadSongKey.content($0.song) == key
                    && $0.state == .finished
                    && ($0.filePath.map { FileManager.default.fileExists(atPath: $0) } ?? false)
            }) {
                summary.skippedExisting += 1
                continue
            }
            tasks.append(DownloadTask(song: song, directory: directory))
            summary.added += 1
        }
        if summary.added > 0 {
            markActive()
            pump()
        }
        return summary
    }

    func pause(_ id: UUID) {
        guard let index = tasks.firstIndex(where: { $0.id == id }) else { return }
        switch tasks[index].state {
        case .queued, .downloading:
            runners[id]?.cancel()
            runners[id] = nil
            tasks[index].state = .paused
            tasks[index].message = "已暂停"
            pump()
        default:
            break
        }
    }

    func resume(_ id: UUID) {
        guard let index = tasks.firstIndex(where: { $0.id == id }), tasks[index].state == .paused else { return }
        tasks[index].state = .queued
        tasks[index].message = nil
        markActive()
        pump()
    }

    func retry(_ id: UUID) {
        guard let index = tasks.firstIndex(where: { $0.id == id }), tasks[index].state == .failed else { return }
        tasks[index].state = .queued
        tasks[index].message = nil
        tasks[index].vipRequired = false
        tasks[index].filePath = nil
        tasks[index].startedAt = nil
        tasks[index].finishedAt = nil
        markActive()
        pump()
    }

    private func markActive() {
        if !hadActiveWork {
            sessionStart = Date()
        }
        hadActiveWork = true
    }

    func remove(_ id: UUID) {
        if let index = tasks.firstIndex(where: { $0.id == id }), tasks[index].state == .downloading {
            runners[id]?.cancel()
            runners[id] = nil
        }
        tasks.removeAll { $0.id == id }
        pump()
        if !hasUnfinished {
            hadActiveWork = false
            sessionStart = nil
        }
    }

    func pauseAll() {
        for task in tasks where task.state == .queued || task.state == .downloading {
            pause(task.id)
        }
    }

    func resumeAll() {
        for task in tasks where task.state == .paused {
            resume(task.id)
        }
    }

    func retryAllFailed() {
        for task in tasks where task.state == .failed {
            retry(task.id)
        }
    }

    func clearFinished() {
        tasks.removeAll { $0.state == .finished || $0.state == .failed }
    }

    private func pump() {
        gateTask?.cancel()
        gateTask = nil
        while downloadingCount < maxConcurrent {
            let now = Date()
            guard let index = tasks.firstIndex(where: { task in
                guard task.state == .queued else { return false }
                let source = task.song.source
                guard activeCount(for: source) < Self.sourceConcurrencyLimit(source) else { return false }
                return now >= (nextStart[source] ?? .distantPast)
            }) else { break }
            start(tasks[index].id)
        }
        scheduleGateIfNeeded()
    }

    private func scheduleGateIfNeeded() {
        guard downloadingCount < maxConcurrent,
              tasks.contains(where: { $0.state == .queued }) else { return }
        let now = Date()
        var waits: [TimeInterval] = []
        for source in Set(tasks.filter { $0.state == .queued }.map(\.song.source)) {
            guard activeCount(for: source) < Self.sourceConcurrencyLimit(source) else { continue }
            waits.append(max(0, (nextStart[source] ?? .distantPast).timeIntervalSince(now)))
        }
        guard let wait = waits.min(), wait > 0 else { return }
        gateTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000) + 15_000_000)
            guard !Task.isCancelled else { return }
            self?.pump()
        }
    }

    private func activeCount(for source: MusicSource) -> Int {
        tasks.reduce(0) { count, task in
            count + ((task.state == .downloading && task.song.source == source) ? 1 : 0)
        }
    }

    private static func sourceConcurrencyLimit(_ source: MusicSource) -> Int {
        source == .qishui ? 1 : Int.max
    }

    private static func startSpacing(for source: MusicSource) -> TimeInterval {
        source == .qishui ? 3.0 : 0.5
    }

    private static func startJitter(for source: MusicSource) -> TimeInterval {
        source == .qishui ? Double.random(in: 0...1.0) : Double.random(in: 0...0.25)
    }

    private func start(_ id: UUID) {
        guard let index = tasks.firstIndex(where: { $0.id == id }), tasks[index].state == .queued else { return }
        tasks[index].attempt += 1
        tasks[index].state = .downloading
        tasks[index].startedAt = Date()
        tasks[index].finishedAt = nil
        tasks[index].message = nil
        tasks[index].filePath = nil
        tasks[index].vipRequired = false
        let attempt = tasks[index].attempt
        let song = tasks[index].song
        let directory = tasks[index].directory
        nextStart[song.source] = Date().addingTimeInterval(
            Self.startSpacing(for: song.source) + Self.startJitter(for: song.source)
        )
        runners[id] = Task { [weak self] in
            let outcome = await DownloadService.download(song: song, to: directory)
            self?.handle(outcome, id: id, attempt: attempt)
        }
    }

    private func handle(_ outcome: DownloadOutcome, id: UUID, attempt: Int) {
        guard let index = tasks.firstIndex(where: { $0.id == id }),
              tasks[index].state == .downloading,
              tasks[index].attempt == attempt else {
            pump()
            return
        }
        runners[id] = nil
        if tasks[index].song.source == .qishui {
            let cooldown = Date().addingTimeInterval(1.5)
            if (nextStart[.qishui] ?? .distantPast) < cooldown {
                nextStart[.qishui] = cooldown
            }
        }
        if outcome.success, let path = outcome.filePath {
            tasks[index].state = .finished
            tasks[index].filePath = path
            tasks[index].message = [outcome.message, outcome.warning]
                .compactMap { $0 }
                .filter { !$0.isEmpty }
                .joined(separator: "\n")
            tasks[index].finishedAt = Date()
            onSucceeded?(outcome.song, URL(fileURLWithPath: path))
        } else {
            tasks[index].state = .failed
            tasks[index].message = outcome.message ?? "未知错误"
            tasks[index].vipRequired = outcome.vipRequired
            tasks[index].finishedAt = Date()
            onFailed?(outcome.song, outcome.vipRequired)
        }
        pump()
        notifyDrainedIfNeeded()
    }

    private func notifyDrainedIfNeeded() {
        guard hadActiveWork, !hasUnfinished else { return }
        hadActiveWork = false
        let start = sessionStart ?? .distantPast
        sessionStart = nil
        let finished = tasks.filter { $0.state == .finished && ($0.finishedAt ?? .distantPast) >= start }.count
        let failed = tasks.filter { $0.state == .failed && ($0.finishedAt ?? .distantPast) >= start }.count
        onDrained?(finished, failed)
    }
}
