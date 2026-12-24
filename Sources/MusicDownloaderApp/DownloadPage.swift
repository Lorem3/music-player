import SwiftUI
import AppKit
import MusicCore

struct DownloadPage: View {
    @EnvironmentObject private var vm: AppViewModel
    @EnvironmentObject private var downloads: DownloadManager
    var onGoSearch: () -> Void = {}

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header
            if downloads.tasks.isEmpty {
                emptyState
            } else {
                listCard
            }
        }
        .padding(.horizontal, 26)
        .padding(.top, 22)
        .padding(.bottom, 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var header: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 5) {
                Text("下载任务")
                    .font(.system(size: 30, weight: .bold, design: .rounded))
                    .foregroundStyle(VTheme.textPrimary)
                Text("下载在后台并发执行，切换页面或继续搜索都不会中断")
                    .font(.system(size: 12.5))
                    .foregroundStyle(VTheme.textSecondary)
            }
            Spacer()
            HStack(spacing: 7) {
                Image(systemName: "folder")
                    .font(.system(size: 10.5))
                Text(vm.saveDirectory.path)
                    .font(.system(size: 11))
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            .foregroundStyle(VTheme.textSecondary)
            .padding(.horizontal, 12)
            .frame(height: 28)
            .background(Capsule().fill(VTheme.surface.opacity(0.7)))
            .overlay(Capsule().stroke(VTheme.stroke, lineWidth: 1))
            .contentShape(Capsule())
            .onTapGesture { vm.revealSaveDirectory() }
            .help("新任务保存到此目录，点击在 Finder 中打开")
        }
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Image(systemName: "arrow.down.circle")
                .font(.system(size: 30, weight: .light))
                .foregroundStyle(VTheme.textTertiary)
            Text("还没有下载任务")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(VTheme.textSecondary)
            Text("在搜索、歌单或播放页下载歌曲后，任务会在这里后台排队执行，不会中断其他操作")
                .font(.system(size: 11.5))
                .foregroundStyle(VTheme.textTertiary)
            Button("去搜索") { onGoSearch() }
                .buttonStyle(AccentButtonStyle(prominent: false))
                .padding(.top, 4)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var listCard: some View {
        GlassCard(padding: 0) {
            VStack(spacing: 0) {
                summaryBar

                Rectangle().fill(VTheme.stroke).frame(height: 1)

                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(downloads.tasks) { task in
                            DownloadTaskRow(task: task)
                        }
                    }
                    .padding(8)
                }
            }
        }
        .frame(maxHeight: .infinity)
    }

    private var summaryBar: some View {
        HStack(spacing: 12) {
            statDot("进行中", count: downloads.downloadingCount, color: VTheme.accent)
            statDot("排队", count: downloads.queuedCount, color: VTheme.textTertiary)
            statDot("暂停", count: downloads.pausedCount, color: VTheme.warning)
            statDot("完成", count: downloads.finishedCount, color: VTheme.accent)
            statDot("失败", count: downloads.failedCount, color: VTheme.danger)

            Spacer(minLength: 8)

            HStack(spacing: 5) {
                Text("同时下载")
                    .font(.system(size: 11))
                    .foregroundStyle(VTheme.textSecondary)
                Stepper(
                    value: Binding(
                        get: { downloads.maxConcurrent },
                        set: { downloads.setMaxConcurrent($0) }
                    ),
                    in: 1...6
                ) {
                    Text("\(downloads.maxConcurrent)")
                        .font(.system(size: 11.5, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(VTheme.textPrimary)
                }
                .fixedSize()
                Image(systemName: "info.circle")
                    .font(.system(size: 10.5))
                    .foregroundStyle(VTheme.textTertiary)
                    .help("为避免触发会员账号的下载次数限制：汽水音乐同时只下载 1 首，每首间隔约 3–4 秒；其它音源每首间隔约 0.5–0.75 秒。")
            }

            if downloads.downloadingCount + downloads.queuedCount > 0 {
                iconAction("pause.fill", help: "全部暂停") { downloads.pauseAll() }
            }
            if downloads.pausedCount > 0 {
                iconAction("play.fill", help: "全部继续", tint: VTheme.accent) { downloads.resumeAll() }
            }
            if downloads.failedCount > 0 {
                iconAction("arrow.clockwise", help: "重试全部失败", tint: VTheme.accent) { downloads.retryAllFailed() }
            }
            if downloads.finishedCount + downloads.failedCount > 0 {
                iconAction("trash", help: "清除已结束任务") { downloads.clearFinished() }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    private func statDot(_ title: String, count: Int, color: Color) -> some View {
        HStack(spacing: 5) {
            Circle().fill(color).frame(width: 5, height: 5)
            Text(title)
                .font(.system(size: 11))
                .foregroundStyle(VTheme.textSecondary)
            Text("\(count)")
                .font(.system(size: 11, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(VTheme.textPrimary)
        }
    }

    private func iconAction(
        _ icon: String,
        help: String,
        tint: Color = VTheme.textSecondary,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 26, height: 26)
                .background(Circle().fill(VTheme.surfaceRaised))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
    }
}

private struct DownloadTaskRow: View {
    @EnvironmentObject private var vm: AppViewModel
    @EnvironmentObject private var player: PlayerService
    @EnvironmentObject private var music: MusicStore
    @EnvironmentObject private var downloads: DownloadManager

    let task: DownloadTask

    var body: some View {
        HStack(spacing: 12) {
            CoverArtView(url: task.song.coverURL, size: 44, radius: 9)

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(task.song.songName)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(VTheme.textPrimary)
                        .lineLimit(1)
                    if task.song.requiresVIP {
                        VIPBadge()
                    }
                }
                HStack(spacing: 8) {
                    Text(task.song.singers.isEmpty ? "未知歌手" : task.song.singers)
                        .font(.system(size: 11))
                        .foregroundStyle(VTheme.textSecondary)
                        .lineLimit(1)
                    Text(task.song.source.displayName)
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundStyle(VTheme.textTertiary)
                        .padding(.horizontal, 6)
                        .frame(height: 16)
                        .background(Capsule().fill(VTheme.surfaceRaised))
                    if task.state == .failed, let message = task.message {
                        Text(message)
                            .font(.system(size: 10.5))
                            .foregroundStyle(VTheme.danger)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    } else if task.state == .finished, let message = task.message {
                        Text(message)
                            .font(.system(size: 10.5))
                            .foregroundStyle(VTheme.accent)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    } else if task.state == .paused {
                        Text("已暂停")
                            .font(.system(size: 10.5))
                            .foregroundStyle(VTheme.warning)
                    }
                }
            }

            Spacer(minLength: 8)

            AddSongMenu(song: task.song, player: player, music: music, vm: vm, iconSize: 13)

            statusView

            actions
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(task.state == .downloading ? VTheme.accentSoft.opacity(0.38) : Color.clear)
        )
    }

    @ViewBuilder
    private var statusView: some View {
        switch task.state {
        case .downloading:
            HStack(spacing: 6) {
                ProgressView()
                    .controlSize(.small)
                    .tint(VTheme.accent)
                Text("下载中")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(VTheme.accent)
            }
        case .queued:
            Text("等待中")
                .font(.system(size: 10.5))
                .foregroundStyle(VTheme.textTertiary)
        case .paused:
            Text("已暂停")
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(VTheme.warning)
        case .finished:
            Label("已完成", systemImage: "checkmark.circle.fill")
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(VTheme.accent)
        case .failed:
            Label("失败", systemImage: "exclamationmark.circle")
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(VTheme.danger)
        }
    }

    @ViewBuilder
    private var actions: some View {
        HStack(spacing: 6) {
            switch task.state {
            case .downloading, .queued:
                actionButton("pause.fill", help: "暂停") { downloads.pause(task.id) }
                actionButton("xmark", help: "移除任务") { downloads.remove(task.id) }
            case .paused:
                actionButton("play.fill", help: "继续", tint: VTheme.accent) { downloads.resume(task.id) }
                actionButton("xmark", help: "移除任务") { downloads.remove(task.id) }
            case .failed:
                actionButton("arrow.clockwise", help: "重试", tint: VTheme.accent) { downloads.retry(task.id) }
                actionButton("trash", help: "移除任务") { downloads.remove(task.id) }
            case .finished:
                if let path = task.filePath {
                    actionButton("folder", help: "在 Finder 中显示") {
                        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
                    }
                }
                actionButton("trash", help: "移除记录") { downloads.remove(task.id) }
            }
        }
    }

    private func actionButton(
        _ icon: String,
        help: String,
        tint: Color = VTheme.textSecondary,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 24, height: 24)
                .background(Circle().fill(Color.white.opacity(0.07)))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
    }
}