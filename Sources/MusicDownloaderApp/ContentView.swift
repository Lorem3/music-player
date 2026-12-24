import SwiftUI
import AppKit
import MusicCore

enum AppSection: String, CaseIterable, Identifiable {
    case scenes
    case charts
    case radio
    case liked
    case recent
    case playlists
    case podcasts
    case library
    case downloads
    case search
    case repair

    var id: String { rawValue }

    var title: String {
        switch self {
        case .search: return "搜索"
        case .radio: return "电台"
        case .scenes: return "情景"
        case .charts: return "排行榜"
        case .repair: return "整理"
        case .downloads: return "下载"
        case .liked: return "喜欢"
        case .recent: return "最近"
        case .playlists: return "歌单"
        case .podcasts: return "播客"
        case .library: return "音乐库"
        }
    }

    var icon: String {
        switch self {
        case .search: return "magnifyingglass"
        case .radio: return "dot.radiowaves.left.and.right"
        case .scenes: return "sparkles"
        case .charts: return "chart.bar.fill"
        case .repair: return "wand.and.stars"
        case .downloads: return "arrow.down.circle"
        case .liked: return "heart"
        case .recent: return "clock.arrow.circlepath"
        case .playlists: return "music.note.list"
        case .podcasts: return "mic.fill"
        case .library: return "square.stack"
        }
    }

    /// 下载、搜索、整理固定在侧栏底部，与设置同组。
    var isUtility: Bool {
        switch self {
        case .downloads, .search, .repair: return true
        default: return false
        }
    }
}

struct ContentView: View {
    @EnvironmentObject private var vm: AppViewModel
    @EnvironmentObject private var player: PlayerService

    @StateObject private var library: LibraryStore
    @StateObject private var repair: MetadataRepairModel
    @StateObject private var radio = RadioStore()
    @StateObject private var music = MusicStore()
    @StateObject private var onlinePlaylists = OnlinePlaylistStore()
    @StateObject private var playlistTasks = PlaylistTaskCenter()
    @StateObject private var podcasts = PodcastStore()
    @StateObject private var podcastDownloads = PodcastDownloadManager()
    @StateObject private var podcastLibrary = PodcastLibraryStore()
    @State private var section: AppSection = .scenes
    @State private var playlistMode: PlaylistPageMode = .mine
    @State private var showSettings = false

    init() {
        let store = LibraryStore()
        _library = StateObject(wrappedValue: store)
        _repair = StateObject(wrappedValue: MetadataRepairModel(store: store))
    }

    var body: some View {
        ZStack {
            AmbientBackground()
            ScrollbarStyleInstaller()
                .frame(width: 0, height: 0)

            HStack(spacing: 0) {
                sidebar

                VStack(spacing: 0) {
                    HStack(spacing: 0) {
                        Group {
                            switch section {
                            case .search:
                                SearchPage(onOpenOnlinePlaylist: { playlist in
                                    onlinePlaylists.selectedPlaylist = playlist
                                    playlistMode = .online
                                    section = .playlists
                                })
                            case .radio:
                                RadioPage(store: radio) { track in
                                    section = .search
                                    vm.searchRadioTrack(track)
                                }
                            case .scenes:
                                ScenarioPage(store: radio)
                            case .charts:
                                ChartPage(store: radio)
                            case .downloads:
                                DownloadPage(onGoSearch: { section = .search })
                            case .liked:
                                LikedPage(onGoSearch: { section = .search })
                            case .recent:
                                RecentPage(onGoSearch: { section = .search })
                            case .playlists:
                                PlaylistPage(mode: $playlistMode, onGoSearch: { section = .search })
                            case .podcasts:
                                PodcastPage(
                                    store: podcasts,
                                    downloads: podcastDownloads,
                                    library: podcastLibrary,
                                    directory: vm.podcastDirectory,
                                    onOpenDirectory: { vm.revealPodcastDirectory() }
                                )
                            case .library:
                                LibraryPage(
                                    store: library,
                                    repair: repair,
                                    onGoSearch: { section = .search },
                                    onRepair: {
                                        if repair.phase == .idle || repair.phase == .finished {
                                            repair.start()
                                        }
                                        section = .repair
                                    },
                                    onPlayTracks: { tracks, index in
                                        player.setQueue(items: library.playbackItems(for: tracks), startAt: index)
                                    }
                                )
                            case .repair:
                                MetadataRepairPage(
                                    store: library,
                                    model: repair,
                                    onDone: { section = .library }
                                )
                            }
                        }
                        .id(section)
                        .transition(.opacity)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)

                        PlaybackQueuePanelHost()
                    }

                    MiniPlayerHost()
                }
            }

            NowPlayingHost()
            ToastHost()
            PlaylistTaskDockHost()
            PlayerAlertPresenter()

            if vm.isBusy {
                BusyOverlay()
                    .zIndex(30)
            }
        }
        .frame(minWidth: 1080, minHeight: 720)
        .environmentObject(music)
        .environmentObject(library)
        .environmentObject(onlinePlaylists)
        .environmentObject(playlistTasks)
        .environmentObject(vm.downloads)
        .animation(.easeInOut(duration: 0.2), value: section)
        .animation(.spring(response: 0.34, dampingFraction: 0.86), value: vm.toast)
        .alert(
            vm.alert?.title ?? "",
            isPresented: Binding(
                get: { vm.alert != nil },
                set: { if !$0 { vm.alert = nil } }
            ),
            presenting: vm.alert
        ) { _ in
            Button("好", role: .cancel) {}
        } message: { alert in
            Text(alert.message)
        }
        .sheet(isPresented: $showSettings) {
            SettingsView()
                .environmentObject(vm)
        }
        .sheet(item: $music.addRequest) { request in
            AddToPlaylistSheet(request: request)
                .environmentObject(music)
        }
        .onAppear {
            let store = library
            let userStore = music
            let downloads = vm.downloads
            let viewModel = vm
            viewModel.playlistTasks = playlistTasks
            store.remember(songs: userStore.knownSongs + downloads.tasks.map(\.song))
            repair.onApplied = { [weak viewModel] note in
                viewModel?.showToast(note)
            }
            downloads.onSucceeded = { song, url in
                store.insert(file: url, song: song)
            }
            downloads.onFailed = { song, vipRequired in
                if vipRequired { userStore.markVIP(song) }
            }
            downloads.findLocalTrack = { song in
                store.track(for: song)?.url
            }
            downloads.onDrained = { [weak viewModel] finished, failed in
                Task { @MainActor in
                    guard let viewModel else { return }
                    viewModel.showToast(
                        failed > 0
                            ? "下载完成 \(finished) 首，失败 \(failed) 首"
                            : "下载完成 \(finished) 首"
                    )
                }
            }
            let podcastStore = podcasts
            let podcastLibraryStore = podcastLibrary
            let podcastDownloadManager = podcastDownloads
            let radioStore = radio
            player.onTrackStarted = { item in
                if let station = item.liveStation {
                    radioStore.recordPlay(station)
                    return
                }
                if let episode = item.episode {
                    podcastStore.recordPlay(episode)
                    return
                }
                guard let song = item.song else { return }
                music.recordPlay(song)
            }
            player.onPodcastProgress = { episode, position, duration in
                podcastStore.recordProgress(episode, position: position, duration: duration)
            }
            podcastDownloadManager.onFinished = { _, _ in
                Task { await podcastLibraryStore.refresh(directory: viewModel.podcastDirectory, force: true) }
            }
            podcastDownloadManager.onFailed = { _, message in
                viewModel.showToast("播客下载失败：\(message)")
            }
            Task { await podcastLibraryStore.refresh(directory: viewModel.podcastDirectory) }
            if viewModel.podcastAutoRefresh {
                Task { await podcastStore.refreshAllIfNeeded() }
            }
            if QishuiCookieSync.isAutoSyncEnabled, QishuiCookieSync.hasLocalDatabase {
                Task { _ = await vm.syncQishuiFromLocalApp() }
            }
            if library.tracks.isEmpty {
                Task { await store.refresh(directory: vm.saveDirectory) }
            }
        }
        .onChange(of: vm.saveDirectory) { _, newValue in
            repair.reset()
            Task { await library.refresh(directory: newValue) }
        }
        .onChange(of: vm.podcastDirectory) { _, newValue in
            Task { await podcastLibrary.refresh(directory: newValue, force: true) }
        }
    }

    private var sidebar: some View {
        VStack(spacing: 12) {
            AppLogoMark(size: 48)
                .padding(.bottom, 4)

            VStack(spacing: 4) {
                ForEach(AppSection.allCases.filter { !$0.isUtility }) { item in
                    sectionButton(item)
                }
            }

            Spacer(minLength: 12)

            VStack(spacing: 4) {
                Rectangle()
                    .fill(VTheme.stroke)
                    .frame(width: 34, height: 1)
                    .padding(.bottom, 4)
                ForEach(AppSection.allCases.filter(\.isUtility)) { item in
                    sectionButton(item)
                }
            }

            Button {
                showSettings = true
            } label: {
                VStack(spacing: 5) {
                    Image(systemName: "slider.horizontal.3")
                        .font(.system(size: 16, weight: .medium))
                    Text("设置")
                        .font(.system(size: 9.5, weight: .medium))
                }
                .foregroundStyle(VTheme.textSecondary)
                .frame(width: 56, height: 48)
                .background(
                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                        .fill(Color.clear)
                )
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("设置")

            Text("1.0")
                .font(.system(size: 9))
                .foregroundStyle(VTheme.textTertiary.opacity(0.7))
        }
        .padding(.vertical, 16)
        .frame(width: 84)
        .frame(maxHeight: .infinity)
        .background(Color.black.opacity(0.3))
        .overlay(alignment: .trailing) {
            Rectangle().fill(VTheme.stroke).frame(width: 1)
        }
    }

    private func sectionButton(_ item: AppSection) -> some View {
        let selected = section == item
        return Button {
            section = item
        } label: {
            VStack(spacing: 5) {
                Group {
                    if item == .downloads {
                        Image(systemName: item.icon)
                            .symbolEffect(.bounce, value: vm.downloadPulse)
                    } else {
                        Image(systemName: item.icon)
                    }
                }
                .font(.system(size: 16, weight: .medium))
                Text(item.title)
                    .font(.system(size: 9.5, weight: .medium))
            }
            .foregroundStyle(selected ? VTheme.accent : VTheme.textSecondary)
            .frame(width: 56, height: 46)
            .background(
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .fill(selected ? VTheme.accentSoft : Color.clear)
            )
            .overlay(alignment: .leading) {
                if selected {
                    Capsule()
                        .fill(VTheme.accent)
                        .frame(width: 3, height: 20)
                        .offset(x: -9)
                }
            }
            .overlay(alignment: .topTrailing) {
                if item == .downloads {
                    DownloadBadge(manager: vm.downloads, cue: vm.downloadCue)
                } else if item == .repair {
                    RepairBadge(model: repair)
                } else if item == .playlists {
                    PlaylistTaskBadge(center: playlistTasks)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(item.title)
    }
}

private struct PlaybackQueuePanelHost: View {
    @EnvironmentObject private var player: PlayerService

    var body: some View {
        Group {
            if player.isQueueVisible, player.currentItem != nil, !player.isExpanded {
                PlaybackQueuePanel()
                    .transition(.move(edge: .trailing).combined(with: .opacity))
            }
        }
        .animation(.easeInOut(duration: 0.22), value: player.isQueueVisible)
    }
}

private struct MiniPlayerHost: View {
    @EnvironmentObject private var player: PlayerService

    var body: some View {
        Group {
            if player.currentItem != nil && !player.isExpanded {
                MiniPlayerView()
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.easeInOut(duration: 0.26), value: player.currentItem != nil)
        .animation(.easeInOut(duration: 0.26), value: player.isExpanded)
    }
}

private struct NowPlayingHost: View {
    @EnvironmentObject private var player: PlayerService

    var body: some View {
        Group {
            if player.isExpanded, player.currentItem != nil {
                NowPlayingView()
                    .transition(.asymmetric(
                        insertion: .move(edge: .bottom).combined(with: .opacity),
                        removal: .opacity
                    ))
                    .zIndex(20)
            }
        }
        .animation(.easeInOut(duration: 0.26), value: player.isExpanded)
    }
}

private struct ToastHost: View {
    @EnvironmentObject private var vm: AppViewModel
    @EnvironmentObject private var player: PlayerService

    var body: some View {
        Group {
            if let message = vm.toast {
                ToastBanner(message: message)
                    .padding(.bottom, player.currentItem != nil && !player.isExpanded ? 96 : 24)
                    .frame(maxHeight: .infinity, alignment: .bottom)
                    .allowsHitTesting(false)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.spring(response: 0.34, dampingFraction: 0.86), value: vm.toast)
        .zIndex(25)
    }
}

private struct PlayerAlertPresenter: View {
    @EnvironmentObject private var player: PlayerService

    var body: some View {
        Color.clear
            .frame(width: 0, height: 0)
            .alert(item: $player.alert) { alert in
                Alert(
                    title: Text("播放提示"),
                    message: Text(alert.message),
                    dismissButton: .default(Text("好"))
                )
            }
    }
}

private struct DownloadBadge: View {
    @ObservedObject var manager: DownloadManager
    var cue: DownloadCue?

    @State private var bump = false
    @State private var flashCount: Int?

    var body: some View {
        let count = manager.pendingBadge
        ZStack(alignment: .topTrailing) {
            if count > 0 {
                Text(count > 99 ? "99+" : "\(count)")
                    .font(.system(size: 8.5, weight: .bold, design: .rounded))
                    .foregroundStyle(Color(hex: 0x04211E))
                    .padding(.horizontal, 4)
                    .frame(minWidth: 15, minHeight: 15)
                    .background(Capsule().fill(VTheme.accent))
                    .scaleEffect(bump ? 1.28 : 1)
            }
            if let flashCount {
                Text("+\(flashCount)")
                    .font(.system(size: 9, weight: .bold, design: .rounded))
                    .foregroundStyle(VTheme.accent)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(VTheme.accentSoft))
                    .overlay(Capsule().stroke(VTheme.accent.opacity(0.45), lineWidth: 0.8))
                    .offset(y: bump ? -18 : 0)
                    .opacity(bump ? 0 : 1)
            }
        }
        .offset(x: 5, y: -4)
        .allowsHitTesting(false)
        .onChange(of: cue?.id) { _, _ in
            guard let cue else { return }
            flashCount = cue.added
            withAnimation(.spring(response: 0.26, dampingFraction: 0.55)) {
                bump = true
            }
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 650_000_000)
                withAnimation(.easeOut(duration: 0.35)) {
                    bump = false
                }
                try? await Task.sleep(nanoseconds: 400_000_000)
                flashCount = nil
            }
        }
    }
}

private struct RepairBadge: View {
    @ObservedObject var model: MetadataRepairModel

    var body: some View {
        Group {
            switch model.phase {
            case .scanning, .applying:
                ProgressView()
                    .controlSize(.mini)
                    .tint(VTheme.accent)
                    .offset(x: 3, y: -1)
            case .ready:
                if model.matchedCount > 0 {
                    Text(model.matchedCount > 99 ? "99+" : "\(model.matchedCount)")
                        .font(.system(size: 8.5, weight: .bold, design: .rounded))
                        .foregroundStyle(Color(hex: 0x04211E))
                        .padding(.horizontal, 4)
                        .frame(minWidth: 15, minHeight: 15)
                        .background(Capsule().fill(VTheme.accent))
                        .offset(x: 5, y: -4)
                }
            case .idle, .finished:
                EmptyView()
            }
        }
    }
}

private struct ToastBanner: View {
    let message: String

    private var isWarning: Bool {
        message.contains("失败")
    }

    var body: some View {
        HStack(spacing: 9) {
            Image(systemName: isWarning ? "exclamationmark.circle.fill" : "checkmark.circle.fill")
                .font(.system(size: 15))
                .foregroundStyle(isWarning ? VTheme.warning : VTheme.accent)
            Text(message)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(VTheme.textPrimary)
                .lineLimit(1)
                .frame(maxWidth: 620)
                .truncationMode(.tail)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 11)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(VTheme.surface.opacity(0.97))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(VTheme.strokeStrong, lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.42), radius: 18, y: 8)
    }
}

private struct BusyOverlay: View {
    @EnvironmentObject private var vm: AppViewModel

    var body: some View {
        ZStack {
            Color.black.opacity(0.48).ignoresSafeArea()

            VStack(spacing: 14) {
                ZStack {
                    Circle()
                        .fill(Color.white.opacity(0.06))
                        .frame(width: 48, height: 48)
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 19, weight: .medium))
                        .foregroundStyle(VTheme.accent)
                }

                VStack(spacing: 4) {
                    Text(vm.busyMessage)
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(VTheme.textPrimary)
                    if !vm.busyDetail.isEmpty {
                        Text(vm.busyDetail)
                            .font(.system(size: 11))
                            .foregroundStyle(VTheme.textSecondary)
                            .lineLimit(2)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: 300)
                    }
                }

                ProgressView()
                    .controlSize(.small)
                    .tint(VTheme.accent)
            }
            .padding(.horizontal, 26)
            .padding(.vertical, 24)
            .frame(width: 360)
            .background(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(VTheme.surface.opacity(0.98))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .stroke(VTheme.strokeStrong, lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.5), radius: 34, y: 14)
        }
        .transition(.opacity)
        .allowsHitTesting(false)
    }
}
