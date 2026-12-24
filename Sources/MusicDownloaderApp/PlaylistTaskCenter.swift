import SwiftUI
import MusicCore

@MainActor
final class PlaylistTaskCenter: ObservableObject {
    enum Phase {
        case running
        case succeeded
        case failed
    }

    struct Job: Identifiable {
        let id: UUID
        var title: String
        var detail: String
        var progress: Double?
        var phase: Phase
        var errorMessage: String?
        let startedAt = Date()
    }

    struct Outcome {
        var detail: String
        var completion: @MainActor () -> Void

        init(detail: String, completion: @escaping @MainActor () -> Void = {}) {
            self.detail = detail
            self.completion = completion
        }
    }

    typealias ProgressHandler = @MainActor (String, Double?) -> Void

    @Published private(set) var jobs: [Job] = []
    @Published private(set) var isHidden = false

    var hasJobs: Bool { !jobs.isEmpty }
    var runningCount: Int { jobs.filter { $0.phase == .running }.count }
    var finishedCount: Int { jobs.filter { $0.phase != .running }.count }

    @discardableResult
    func start(
        title: String,
        detail: String = "正在解析歌单…",
        operation: @escaping @MainActor (@escaping ProgressHandler) async throws -> Outcome
    ) -> UUID {
        let id = UUID()
        jobs.append(Job(id: id, title: title, detail: detail, progress: nil, phase: .running))
        isHidden = false
        Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let outcome = try await operation { [weak self] detail, progress in
                    self?.update(id, detail: detail, progress: progress)
                }
                self.finish(id, detail: outcome.detail)
                outcome.completion()
            } catch {
                self.fail(id, error: error.localizedDescription)
            }
        }
        return id
    }

    func hide() {
        guard hasJobs else { return }
        isHidden = true
    }

    func show() {
        isHidden = false
    }

    func remove(_ id: UUID) {
        jobs.removeAll { $0.id == id }
    }

    func clearFinished() {
        jobs.removeAll { $0.phase != .running }
    }

    private func update(_ id: UUID, detail: String, progress: Double?) {
        guard let index = jobs.firstIndex(where: { $0.id == id }) else { return }
        jobs[index].detail = detail
        jobs[index].progress = progress
    }

    private func finish(_ id: UUID, detail: String) {
        guard let index = jobs.firstIndex(where: { $0.id == id }) else { return }
        jobs[index].detail = detail
        jobs[index].progress = 1
        jobs[index].phase = .succeeded
        jobs[index].errorMessage = nil
    }

    private func fail(_ id: UUID, error: String) {
        guard let index = jobs.firstIndex(where: { $0.id == id }) else { return }
        jobs[index].phase = .failed
        jobs[index].progress = nil
        jobs[index].errorMessage = error
    }

    // MARK: - Link imports

    func importLink(link: String, preferredName: String, sources: [MusicSource], music: MusicStore) {
        let trimmed = link.trimmingCharacters(in: .whitespacesAndNewlines)
        start(title: "解析歌单", detail: "正在读取歌单…") { progress in
            let outcome = try await PlaylistImportService.load(
                link: trimmed,
                sources: sources,
                nameHint: preferredName
            ) { done, total in
                await progress(
                    total > 0 ? "正在匹配 \(done)/\(total)" : "正在解析歌单…",
                    total > 0 ? Double(done) / Double(total) : nil
                )
            }
            var detail = "已导入《\(outcome.title)》· \(outcome.songs.count) 首"
            if outcome.unmatchedCount > 0 {
                detail += "，\(outcome.unmatchedCount) 首未匹配"
            }
            return Outcome(detail: detail) {
                _ = music.createPlaylist(name: outcome.title, songs: outcome.songs)
            }
        }
    }

    // MARK: - Online playlists

    func importOnlinePlaylist(_ playlist: OnlinePlaylist, sources: [MusicSource], music: MusicStore) {
        start(title: "导入《\(playlist.name)》", detail: "正在读取歌单…") { [weak self] progress in
            guard let self else { throw MusicError.parseFailed("任务已取消") }
            let result = try await self.prepareOnlinePlaylist(playlist, sources: sources, progress: progress)
            return Outcome(detail: "已导入 \(result.detail)") {
                _ = music.createPlaylist(name: playlist.name, songs: result.songs)
            }
        }
    }

    /// 在当前页解析在线歌单曲目（QQ 会在所选音乐源中逐首匹配），只返回结果，不跳转页面。
    @discardableResult
    func parseOnlinePlaylistForPreview(
        _ playlist: OnlinePlaylist,
        sources: [MusicSource],
        completion: @escaping @MainActor ([Song]) -> Void
    ) -> UUID {
        start(title: "解析《\(playlist.name)》", detail: "正在读取歌单…") { [weak self] progress in
            guard let self else { throw MusicError.parseFailed("任务已取消") }
            let result = try await self.prepareOnlinePlaylist(
                playlist,
                sources: sources,
                maxSongs: 200,
                progress: progress
            )
            return Outcome(detail: "已解析 \(result.detail)") {
                completion(result.songs)
            }
        }
    }

    func isRunning(_ id: UUID) -> Bool {
        jobs.first(where: { $0.id == id })?.phase == .running
    }

    private func prepareOnlinePlaylist(
        _ playlist: OnlinePlaylist,
        sources: [MusicSource],
        maxSongs: Int? = nil,
        progress: @escaping ProgressHandler
    ) async throws -> (songs: [Song], detail: String) {
        if playlist.platform == .qq {
            progress("正在读取 QQ 歌单…", nil)
            let info = try await OnlinePlaylistService.qqPlaylistInfo(playlist, maxSongs: maxSongs ?? 1000)
            guard !sources.isEmpty else {
                throw MusicError.parseFailed("QQ 歌单需要先勾选至少一个音乐源，用于逐首匹配可播放的版本")
            }
            progress("正在匹配 \(info.tracks.count) 首歌曲…", 0)
            let result = await QQPlaylistService.match(tracks: info.tracks, sources: SourceCatalog.fullAudioSources(sources)) { done, total in
                await progress(
                    "正在匹配 \(done)/\(total)",
                    total > 0 ? Double(done) / Double(total) : nil
                )
            }
            guard !result.songs.isEmpty else {
                throw MusicError.parseFailed("未能在所选音乐源中匹配到《\(playlist.name)》中的歌曲，请勾选更多音乐源后重试")
            }
            var detail = "《\(playlist.name)》匹配到 \(result.songs.count)/\(info.tracks.count) 首"
            if !result.unmatched.isEmpty {
                detail += "，\(result.unmatched.count) 首未找到"
            }
            return (result.songs, detail)
        }

        progress("正在读取《\(playlist.name)》…", nil)
        let songs = try await OnlinePlaylistService.songs(for: playlist, maxSongs: 1000)
        guard !songs.isEmpty else {
            throw MusicError.parseFailed("《\(playlist.name)》中没有可播放的歌曲")
        }
        return (songs, "《\(playlist.name)》共 \(songs.count) 首")
    }
}

struct PlaylistTaskDockHost: View {
    @EnvironmentObject private var tasks: PlaylistTaskCenter
    @EnvironmentObject private var player: PlayerService

    var body: some View {
        Group {
            if tasks.hasJobs {
                dock
                    .padding(.trailing, 22)
                    .padding(.bottom, player.currentItem != nil && !player.isExpanded ? 96 : 22)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
            }
        }
        .animation(.spring(response: 0.32, dampingFraction: 0.86), value: tasks.hasJobs)
        .animation(.easeInOut(duration: 0.18), value: tasks.isHidden)
        .zIndex(26)
    }

    @ViewBuilder
    private var dock: some View {
        if tasks.isHidden {
            Button {
                tasks.show()
            } label: {
                HStack(spacing: 8) {
                    if tasks.runningCount > 0 {
                        ProgressView()
                            .controlSize(.mini)
                            .tint(VTheme.accent)
                    } else {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(VTheme.accent)
                    }
                    Text(tasks.runningCount > 0 ? "歌单任务 · \(tasks.runningCount) 进行中" : "歌单任务已完成")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(VTheme.textPrimary)
                    Image(systemName: "chevron.up")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(VTheme.textTertiary)
                }
                .padding(.horizontal, 13)
                .frame(height: 34)
                .background(Capsule().fill(VTheme.surface.opacity(0.97)))
                .overlay(Capsule().stroke(VTheme.strokeStrong, lineWidth: 1))
                .shadow(color: .black.opacity(0.4), radius: 14, y: 6)
            }
            .buttonStyle(.plain)
            .help("展开歌单任务")
        } else {
            PlaylistTaskPanel()
        }
    }
}

private struct PlaylistTaskPanel: View {
    @EnvironmentObject private var tasks: PlaylistTaskCenter

    var body: some View {
        VStack(spacing: 0) {
            header
            Rectangle().fill(VTheme.stroke).frame(height: 1)
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(tasks.jobs) { job in
                        row(job)
                        if job.id != tasks.jobs.last?.id {
                            Rectangle()
                                .fill(VTheme.stroke.opacity(0.6))
                                .frame(height: 1)
                                .padding(.leading, 40)
                        }
                    }
                }
                .padding(.vertical, 4)
            }
            .frame(maxHeight: 252)

            if tasks.finishedCount > 0 {
                Rectangle().fill(VTheme.stroke).frame(height: 1)
                Button {
                    tasks.clearFinished()
                } label: {
                    Text("清除已完成")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(VTheme.textSecondary)
                        .frame(maxWidth: .infinity)
                        .frame(height: 30)
                }
                .buttonStyle(.plain)
            }
        }
        .frame(width: 348)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(VTheme.surface.opacity(0.98))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(VTheme.strokeStrong, lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.46), radius: 22, y: 9)
    }

    private var header: some View {
        HStack(spacing: 8) {
            Image(systemName: "music.note.list")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(VTheme.accent)
            Text("歌单任务")
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(VTheme.textPrimary)
            if tasks.runningCount > 0 {
                Text("\(tasks.runningCount) 进行中")
                    .font(.system(size: 9.5, weight: .medium))
                    .foregroundStyle(VTheme.accent)
                    .padding(.horizontal, 6)
                    .frame(height: 17)
                    .background(Capsule().fill(VTheme.accentSoft))
            }
            Spacer()
            Button {
                tasks.hide()
            } label: {
                Image(systemName: "chevron.down")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(VTheme.textSecondary)
                    .frame(width: 24, height: 24)
                    .background(Circle().fill(Color.white.opacity(0.06)))
            }
            .buttonStyle(.plain)
            .help("收起为小窗，任务继续在后台进行")
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 10)
    }

    private func row(_ job: PlaylistTaskCenter.Job) -> some View {
        HStack(alignment: .top, spacing: 9) {
            statusIcon(job)
                .frame(width: 18, height: 18)
                .padding(.top, 1)

            VStack(alignment: .leading, spacing: 3) {
                Text(job.title)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(VTheme.textPrimary)
                    .lineLimit(1)
                Text(job.phase == .failed ? (job.errorMessage ?? "解析失败") : job.detail)
                    .font(.system(size: 10))
                    .foregroundStyle(job.phase == .failed ? VTheme.warning : VTheme.textSecondary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                if job.phase == .running, let progress = job.progress {
                    ProgressView(value: max(0, min(progress, 1)))
                        .progressViewStyle(.linear)
                        .tint(VTheme.accent)
                        .controlSize(.mini)
                        .padding(.top, 2)
                }
            }

            Spacer(minLength: 4)

            if job.phase != .running {
                Button {
                    tasks.remove(job.id)
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(VTheme.textTertiary)
                        .frame(width: 20, height: 20)
                }
                .buttonStyle(.plain)
                .help("移除这条任务")
            }
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 9)
    }

    @ViewBuilder
    private func statusIcon(_ job: PlaylistTaskCenter.Job) -> some View {
        switch job.phase {
        case .running:
            ProgressView()
                .controlSize(.mini)
                .tint(VTheme.accent)
        case .succeeded:
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(VTheme.accent)
        case .failed:
            Image(systemName: "exclamationmark.circle.fill")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(VTheme.warning)
        }
    }
}

struct PlaylistTaskBadge: View {
    @ObservedObject var center: PlaylistTaskCenter

    var body: some View {
        let count = center.runningCount
        if count > 0 {
            Text(count > 9 ? "9+" : "\(count)")
                .font(.system(size: 8.5, weight: .bold, design: .rounded))
                .foregroundStyle(Color(hex: 0x04211E))
                .padding(.horizontal, 4)
                .frame(minWidth: 15, minHeight: 15)
                .background(Capsule().fill(VTheme.accent))
                .offset(x: 5, y: -4)
        }
    }
}