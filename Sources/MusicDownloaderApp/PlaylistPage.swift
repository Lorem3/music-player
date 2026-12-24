import SwiftUI
import MusicCore

enum PlaylistPageMode: String, CaseIterable, Identifiable {
    case mine
    case online

    var id: String { rawValue }

    var title: String {
        switch self {
        case .mine: return "我的歌单"
        case .online: return "在线歌单"
        }
    }

    var icon: String {
        switch self {
        case .mine: return "music.note.list"
        case .online: return "music.note.house"
        }
    }
}

private struct SourceSwitchRequest: Identifiable {
    let id = UUID()
    let playlist: UserPlaylist
    let source: MusicSource
    let songs: [Song]
}

struct PlaylistPage: View {
    @EnvironmentObject private var vm: AppViewModel
    @EnvironmentObject private var music: MusicStore
    @Binding var mode: PlaylistPageMode
    var onGoSearch: () -> Void = {}
    @State private var showImportPlaylist = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header
            modeBar
            Group {
                switch mode {
                case .mine:
                    MyPlaylistsView(
                        onGoSearch: onGoSearch,
                        onBrowseOnline: { switchMode(.online) },
                        onImport: { showImportPlaylist = true }
                    )
                case .online:
                    OnlinePlaylistBrowser()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(.horizontal, 22)
        .padding(.top, 18)
        .padding(.bottom, 20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .sheet(isPresented: $showImportPlaylist) {
            PlaylistImportSheet()
                .environmentObject(music)
                .environmentObject(vm)
        }
    }

    private var header: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 5) {
                Text("歌单")
                    .font(.system(size: 30, weight: .bold, design: .rounded))
                    .foregroundStyle(VTheme.textPrimary)
                Text("我的歌单 \(music.playlists.count) 个 · 在线歌单可搜索公开歌单、直接试听与解析")
                    .font(.system(size: 12.5))
                    .foregroundStyle(VTheme.textSecondary)
            }
            Spacer()
            LocalDataBadge()
        }
    }

    private var modeBar: some View {
        HStack(spacing: 8) {
            modeChip(.mine)
            modeChip(.online)
            Spacer(minLength: 0)
            Button {
                showImportPlaylist = true
            } label: {
                HStack(spacing: 7) {
                    Image(systemName: "square.and.arrow.down")
                        .font(.system(size: 11))
                    Text("导入歌单")
                        .font(.system(size: 12, weight: .semibold))
                }
                .foregroundStyle(VTheme.accent)
                .padding(.horizontal, 13)
                .frame(height: 32)
                .background(Capsule().fill(VTheme.accentSoft))
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .help("粘贴歌单链接，解析后加入我的歌单")
        }
    }

    private func modeChip(_ item: PlaylistPageMode) -> some View {
        let selected = mode == item
        return Button {
            switchMode(item)
        } label: {
            HStack(spacing: 7) {
                Image(systemName: item.icon)
                    .font(.system(size: 11))
                Text(item.title)
                    .font(.system(size: 12, weight: .semibold))
                if item == .mine {
                    Text("\(music.playlists.count)")
                        .font(.system(size: 10, weight: .semibold))
                        .monospacedDigit()
                        .padding(.horizontal, 6)
                        .frame(height: 17)
                        .background(
                            Capsule().fill(selected ? Color.black.opacity(0.13) : VTheme.surfaceRaised)
                        )
                }
            }
            .foregroundStyle(selected ? Color(hex: 0x04211E) : VTheme.textSecondary)
            .padding(.horizontal, 13)
            .frame(height: 32)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(selected ? AnyShapeStyle(VTheme.accentGradient) : AnyShapeStyle(VTheme.surface.opacity(0.78)))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(selected ? Color.clear : VTheme.stroke, lineWidth: 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func switchMode(_ newMode: PlaylistPageMode) {
        withAnimation(.easeInOut(duration: 0.18)) {
            mode = newMode
        }
    }
}

// MARK: - My playlists

struct MyPlaylistsView: View {
    @EnvironmentObject private var vm: AppViewModel
    @EnvironmentObject private var player: PlayerService
    @EnvironmentObject private var music: MusicStore
    @EnvironmentObject private var library: LibraryStore

    var onGoSearch: () -> Void = {}
    var onBrowseOnline: () -> Void = {}
    var onImport: () -> Void = {}

    @State private var showCreatePlaylist = false
    @State private var selectedPlaylistID: UUID?
    @State private var playlistSelecting = false
    @State private var playlistSelection: Set<String> = []
    @State private var playlistOnlyMissing = false
    @State private var playlistPendingDelete: UserPlaylist?
    @State private var playlistToRename: UserPlaylist?
    @State private var playlistSourceSwitch: SourceSwitchRequest?

    var body: some View {
        Group {
            if music.playlists.isEmpty {
                emptyState
            } else {
                playlistWorkspace
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .sheet(isPresented: $showCreatePlaylist) {
            PlaylistCreateSheet()
                .environmentObject(music)
        }
        .sheet(item: $playlistToRename) { playlist in
            PlaylistRenameSheet(playlistID: playlist.id, initialName: playlist.name)
                .environmentObject(music)
        }
        .confirmationDialog(
            "删除歌单",
            isPresented: Binding(
                get: { playlistPendingDelete != nil },
                set: { if !$0 { playlistPendingDelete = nil } }
            ),
            titleVisibility: .visible,
            presenting: playlistPendingDelete
        ) { playlist in
            Button("删除《\(playlist.name)》", role: .destructive) {
                music.deletePlaylist(id: playlist.id)
                playlistPendingDelete = nil
            }
            Button("取消", role: .cancel) { playlistPendingDelete = nil }
        } message: { playlist in
            Text("只会删除歌单本身，歌单中的 \(playlist.songs.count) 首歌曲不会被删除。")
        }
        .confirmationDialog(
            "切换音源",
            isPresented: Binding(
                get: { playlistSourceSwitch != nil },
                set: { if !$0 { playlistSourceSwitch = nil } }
            ),
            titleVisibility: .visible,
            presenting: playlistSourceSwitch
        ) { request in
            Button("用\(request.source.displayName)匹配 \(request.songs.count) 首") {
                let playlistID = request.playlist.id
                let source = request.source
                let songs = request.songs
                playlistSourceSwitch = nil
                vm.switchSourceAndDownload(songs: songs, to: source) { pairs in
                    let replacements = Dictionary(
                        pairs.map { (MusicStore.key(for: $0.original), $0.replacement) },
                        uniquingKeysWith: { _, latest in latest }
                    )
                    music.replaceSongs(in: playlistID, with: replacements)
                    return pairs.map(\.replacement)
                }
            }
            Button("取消", role: .cancel) { playlistSourceSwitch = nil }
        } message: { request in
            Text("将用\(request.source.displayName)重新匹配未下载的 \(request.songs.count) 首歌曲。匹配成功的会用新版本替换歌单中的原记录，并立即开始下载。")
        }
    }

    private var emptyState: some View {
        MineEmptyState(
            icon: "music.note.list",
            title: "还没有歌单",
            subtitle: "新建一个歌单，把喜欢的歌曲整理到一起；也可以粘贴其他平台的歌单链接导入"
        ) {
            HStack(spacing: 10) {
                Button("新建歌单") { showCreatePlaylist = true }
                    .buttonStyle(AccentButtonStyle())
                Button("导入歌单") { onImport() }
                    .buttonStyle(AccentButtonStyle(prominent: false))
                Button("浏览在线歌单") { onBrowseOnline() }
                    .buttonStyle(AccentButtonStyle(prominent: false))
            }
        }
    }

    private var playlistWorkspace: some View {
        HStack(spacing: 14) {
            playlistSidebar
                .frame(width: 252)

            playlistDetailPanel
                .frame(maxWidth: .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear { ensurePlaylistSelection() }
        .onChange(of: music.playlists.map(\.id)) { _, _ in
            ensurePlaylistSelection()
        }
        .onChange(of: selectedPlaylistID) { _, _ in
            playlistSelecting = false
            playlistSelection = []
            playlistOnlyMissing = false
        }
        .task {
            guard !library.isScanning else { return }
            if library.tracks.isEmpty || library.lastScanDirectory != vm.saveDirectory {
                await library.refresh(directory: vm.saveDirectory)
            }
        }
    }

    private var selectedPlaylist: UserPlaylist? {
        guard let id = selectedPlaylistID else { return nil }
        return music.playlists.first { $0.id == id }
    }

    private func ensurePlaylistSelection() {
        if let id = selectedPlaylistID, music.playlists.contains(where: { $0.id == id }) {
            return
        }
        selectedPlaylistID = music.playlists.first?.id
    }

    private var playlistSidebar: some View {
        GlassCard(padding: 0) {
            VStack(spacing: 0) {
                HStack(spacing: 6) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("我的歌单")
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(VTheme.textPrimary)
                        Text("\(music.playlists.count) 个歌单")
                            .font(.system(size: 10.5))
                            .foregroundStyle(VTheme.textTertiary)
                    }
                    Spacer(minLength: 4)
                    sidebarActionButton("music.note.house", help: "浏览在线歌单") {
                        onBrowseOnline()
                    }
                    sidebarActionButton("square.and.arrow.down", help: "从歌单链接导入") {
                        onImport()
                    }
                    sidebarActionButton("plus", help: "新建歌单", emphasized: true) {
                        showCreatePlaylist = true
                    }
                }
                .padding(.leading, 14)
                .padding(.trailing, 10)
                .padding(.vertical, 11)

                Rectangle().fill(VTheme.stroke).frame(height: 1)

                ScrollView {
                    LazyVStack(spacing: 3) {
                        ForEach(music.playlists) { playlist in
                            PlaylistNavRow(
                                playlist: playlist,
                                selected: playlist.id == selectedPlaylistID,
                                onSelect: { selectedPlaylistID = playlist.id },
                                onPlay: { playPlaylist(playlist) },
                                onDelete: { playlistPendingDelete = playlist },
                                onRename: { playlistToRename = playlist },
                                onDuplicate: { duplicatePlaylist(playlist) }
                            )
                        }
                    }
                    .padding(8)
                }
            }
        }
        .frame(maxHeight: .infinity)
    }

    private func sidebarActionButton(
        _ icon: String,
        help: String,
        emphasized: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(emphasized ? Color(hex: 0x04211E) : VTheme.textSecondary)
                .frame(width: 27, height: 27)
                .background(
                    Circle().fill(emphasized ? AnyShapeStyle(VTheme.accentGradient) : AnyShapeStyle(VTheme.surfaceRaised))
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
    }

    @ViewBuilder
    private var playlistDetailPanel: some View {
        if let playlist = selectedPlaylist {
            let missing = playlist.songs.filter { !library.contains(song: $0) }
            let visibleSongs = playlistOnlyMissing ? missing : playlist.songs

            GlassCard(padding: 0) {
                VStack(spacing: 0) {
                    playlistDetailHeader(playlist)

                    Rectangle().fill(VTheme.stroke).frame(height: 1)

                    if playlist.songs.isEmpty {
                        VStack(spacing: 10) {
                            Image(systemName: "music.note.list")
                                .font(.system(size: 26, weight: .light))
                                .foregroundStyle(VTheme.textTertiary)
                            Text("歌单还是空的")
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundStyle(VTheme.textSecondary)
                            Text("在搜索结果或播放页通过「添加到歌单」加入歌曲")
                                .font(.system(size: 11))
                                .foregroundStyle(VTheme.textTertiary)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        playlistFilterBar(playlist, missingCount: missing.count)

                        Rectangle().fill(VTheme.stroke).frame(height: 1)

                        if visibleSongs.isEmpty {
                            VStack(spacing: 10) {
                                Image(systemName: "checkmark.circle")
                                    .font(.system(size: 26, weight: .light))
                                    .foregroundStyle(VTheme.accent)
                                Text("歌单中的歌曲都已下载")
                                    .font(.system(size: 12.5, weight: .semibold))
                                    .foregroundStyle(VTheme.textSecondary)
                                Text("切换到「全部」可以查看完整歌单")
                                    .font(.system(size: 11))
                                    .foregroundStyle(VTheme.textTertiary)
                            }
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                        } else {
                            ScrollView {
                                LazyVStack(spacing: 2) {
                                    ForEach(visibleSongs) { song in
                                        let localTrack = library.track(for: song)
                                        MineSongRow(
                                            song: song,
                                            isCurrent: player.currentItem?.id == (localTrack?.id ?? song.id),
                                            isPlaying: player.isPlaying,
                                            subtitle: song.album.isEmpty ? song.source.displayName : song.album,
                                            onPlay: { play(song, in: playlist.songs) },
                                            trailing: {
                                                if localTrack != nil {
                                                    HStack(spacing: 3) {
                                                        Image(systemName: "checkmark.circle.fill")
                                                        Text("本地")
                                                    }
                                                    .font(.system(size: 10.5, weight: .medium))
                                                    .foregroundStyle(VTheme.accent.opacity(0.85))
                                                    .help("已下载，播放时优先使用本地文件")
                                                }
                                                Text(song.displayDuration)
                                                    .font(.system(size: 10.5))
                                                    .monospacedDigit()
                                                    .foregroundStyle(VTheme.textTertiary)
                                            },
                                            onRemove: {
                                                playlistSelection.remove(MusicStore.key(for: song))
                                                music.remove(song, from: playlist.id)
                                            },
                                            isSelecting: playlistSelecting,
                                            isSelected: playlistSelection.contains(MusicStore.key(for: song)),
                                            onToggleSelect: { togglePlaylistSelection(song) }
                                        )
                                    }
                                }
                                .padding(8)
                            }
                        }
                    }
                }
            }
            .frame(maxHeight: .infinity)
        } else {
            MineEmptyState(
                icon: "music.note.list",
                title: "选择一个歌单",
                subtitle: "在左侧选择歌单查看曲目，或新建一个歌单"
            ) {
                Button("新建歌单") { showCreatePlaylist = true }
                    .buttonStyle(AccentButtonStyle())
            }
        }
    }

    private func playlistFilterBar(_ playlist: UserPlaylist, missingCount: Int) -> some View {
        HStack(spacing: 8) {
            filterChip("全部", count: playlist.songs.count, active: !playlistOnlyMissing) {
                if playlistOnlyMissing {
                    playlistOnlyMissing = false
                    playlistSelection = []
                }
            }
            filterChip("未下载", count: missingCount, active: playlistOnlyMissing) {
                if !playlistOnlyMissing {
                    playlistOnlyMissing = true
                    playlistSelection = []
                }
            }

            Spacer(minLength: 8)

            if missingCount == 0 {
                Label("已全部下载", systemImage: "checkmark.circle.fill")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(VTheme.accent)
            } else {
                Menu {
                    ForEach(sourceSwitchOrder) { source in
                        Button {
                            playlistSourceSwitch = SourceSwitchRequest(
                                playlist: playlist,
                                source: source,
                                songs: playlist.songs.filter { !library.contains(song: $0) }
                            )
                        } label: {
                            Label("用\(source.displayName)重新匹配并下载", systemImage: "arrow.triangle.2.circlepath")
                        }
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "arrow.left.arrow.right")
                            .font(.system(size: 10.5))
                        Text("换源")
                            .font(.system(size: 11.5, weight: .semibold))
                    }
                    .foregroundStyle(VTheme.textSecondary)
                    .padding(.horizontal, 11)
                    .frame(height: 30)
                    .background(
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .fill(VTheme.surfaceRaised)
                    )
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .disabled(vm.isBusy)
                .opacity(vm.isBusy ? 0.45 : 1)
                .help("切换到指定线路重新匹配未下载的歌曲")

                Button {
                    vm.requestDownload(playlist.songs.filter { !library.contains(song: $0) })
                } label: {
                    Label("下载未下载 \(missingCount) 首", systemImage: "arrow.down.circle")
                        .font(.system(size: 11.5, weight: .bold))
                        .foregroundStyle(Color(hex: 0x04211E))
                        .padding(.horizontal, 12)
                        .frame(height: 30)
                        .background(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .fill(VTheme.accentGradient)
                        )
                }
                .buttonStyle(.plain)
                .help("只下载歌单中尚未下载的歌曲")
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    private var sourceSwitchOrder: [MusicSource] {
        MusicSource.allCases.filter { source in
            source != .qishui && source != .audius
                && source.descriptor.capabilities.contains(.search)
                && !source.descriptor.capabilities.contains(.previewOnly)
        }
    }

    private func filterChip(
        _ title: String,
        count: Int,
        active: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Text(title)
                    .font(.system(size: 11.5, weight: .semibold))
                Text("\(count)")
                    .font(.system(size: 10, weight: .semibold))
                    .monospacedDigit()
                    .padding(.horizontal, 5)
                    .frame(height: 16)
                    .background(
                        Capsule().fill(active ? Color.black.opacity(0.13) : VTheme.surfaceRaised)
                    )
            }
            .foregroundStyle(active ? Color(hex: 0x04211E) : VTheme.textSecondary)
            .padding(.horizontal, 10)
            .frame(height: 28)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(active ? AnyShapeStyle(VTheme.accentGradient) : AnyShapeStyle(VTheme.surfaceRaised))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func playlistDetailHeader(_ playlist: UserPlaylist) -> some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .fill(VTheme.surfaceRaised)
                    .frame(width: 60, height: 60)

                if let cover = playlist.songs.first?.coverURL {
                    AsyncImage(url: CoverArt.highRes(cover)) { phase in
                        if case .success(let image) = phase {
                            image
                                .resizable()
                                .scaledToFill()
                        }
                    }
                    .frame(width: 60, height: 60)
                    .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                } else {
                    Image(systemName: "music.note.list")
                        .font(.system(size: 23, weight: .medium))
                        .foregroundStyle(VTheme.accent)
                }
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(playlist.name)
                    .font(.system(size: 19, weight: .bold))
                    .foregroundStyle(VTheme.textPrimary)
                    .lineLimit(1)
                Text("\(playlist.songs.count) 首歌曲 · 更新于 \(Self.dateFormatter.string(from: playlist.updatedAt))")
                    .font(.system(size: 11))
                    .foregroundStyle(VTheme.textTertiary)
            }

            Spacer(minLength: 8)

            if playlistSelecting {
                Text("已选 \(playlistSelection.count) 首")
                    .font(.system(size: 11.5, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(VTheme.textSecondary)

                smallButton(allSelected(playlist) ? "取消全选" : "全选") {
                    toggleSelectAll(playlist)
                }

                Button {
                    downloadSelected(in: playlist)
                } label: {
                    Label("下载所选", systemImage: "arrow.down.circle")
                        .font(.system(size: 11.5, weight: .bold))
                        .foregroundStyle(Color(hex: 0x04211E))
                        .padding(.horizontal, 13)
                        .frame(height: 30)
                        .background(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .fill(VTheme.accentGradient)
                        )
                }
                .buttonStyle(.plain)
                .disabled(playlistSelection.isEmpty)
                .opacity(playlistSelection.isEmpty ? 0.45 : 1)

                smallButton("取消") {
                    playlistSelecting = false
                    playlistSelection = []
                }
            } else {
                Button {
                    vm.requestDownload(playlist.songs)
                } label: {
                    Label("下载全部", systemImage: "arrow.down.circle")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(VTheme.textSecondary)
                        .padding(.horizontal, 12)
                        .frame(height: 30)
                        .background(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .fill(VTheme.surfaceRaised)
                        )
                }
                .buttonStyle(.plain)
                .disabled(playlist.songs.isEmpty)
                .opacity(playlist.songs.isEmpty ? 0.45 : 1)
                .help("将歌单中全部歌曲加入下载队列")

                smallButton("选择", icon: "checkmark.circle") {
                    playlistSelecting = true
                }
                .disabled(playlist.songs.isEmpty)
                .opacity(playlist.songs.isEmpty ? 0.45 : 1)
                .help("批量选择歌曲下载")

                Button {
                    playPlaylist(playlist)
                } label: {
                    Label("播放全部", systemImage: "play.fill")
                        .font(.system(size: 11.5, weight: .bold))
                        .foregroundStyle(Color(hex: 0x04211E))
                        .padding(.horizontal, 14)
                        .frame(height: 30)
                        .background(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .fill(VTheme.accentGradient)
                        )
                }
                .buttonStyle(.plain)
                .disabled(playlist.songs.isEmpty)
                .opacity(playlist.songs.isEmpty ? 0.45 : 1)

                Button {
                    playlistToRename = playlist
                } label: {
                    Image(systemName: "pencil")
                        .font(.system(size: 12))
                        .foregroundStyle(VTheme.textTertiary)
                        .frame(width: 30, height: 30)
                        .background(Circle().fill(Color.white.opacity(0.07)))
                }
                .buttonStyle(.plain)
                .help("重命名歌单")

                Button {
                    playlistPendingDelete = playlist
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 12))
                        .foregroundStyle(VTheme.textTertiary)
                        .frame(width: 30, height: 30)
                        .background(Circle().fill(Color.white.opacity(0.07)))
                }
                .buttonStyle(.plain)
                .help("删除歌单")
            }
        }
        .padding(16)
    }

    private func smallButton(
        _ title: String,
        icon: String? = nil,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let icon {
                    Image(systemName: icon)
                        .font(.system(size: 11))
                }
                Text(title)
                    .font(.system(size: 11.5, weight: .medium))
            }
            .foregroundStyle(VTheme.textSecondary)
            .padding(.horizontal, 11)
            .frame(height: 30)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(VTheme.surfaceRaised)
            )
        }
        .buttonStyle(.plain)
    }

    private func togglePlaylistSelection(_ song: Song) {
        let key = MusicStore.key(for: song)
        if playlistSelection.contains(key) {
            playlistSelection.remove(key)
        } else {
            playlistSelection.insert(key)
        }
    }

    private func allSelected(_ playlist: UserPlaylist) -> Bool {
        !playlist.songs.isEmpty && playlist.songs.allSatisfy {
            playlistSelection.contains(MusicStore.key(for: $0))
        }
    }

    private func toggleSelectAll(_ playlist: UserPlaylist) {
        if allSelected(playlist) {
            playlistSelection = []
        } else {
            playlistSelection = Set(playlist.songs.map(MusicStore.key(for:)))
        }
    }

    private func downloadSelected(in playlist: UserPlaylist) {
        let songs = playlist.songs.filter {
            playlistSelection.contains(MusicStore.key(for: $0))
        }
        guard !songs.isEmpty else { return }
        vm.requestDownload(songs)
        playlistSelecting = false
        playlistSelection = []
    }

    private func play(_ song: Song, in list: [Song]) {
        guard let index = list.firstIndex(where: { $0.id == song.id }) else { return }
        let items = library.playbackItems(for: list)
        if player.currentItem?.id == items[index].id {
            player.togglePlayPause()
            return
        }
        player.setQueue(items: items, startAt: index)
    }

    private func playPlaylist(_ playlist: UserPlaylist) {
        guard !playlist.songs.isEmpty else { return }
        player.setQueue(items: library.playbackItems(for: playlist.songs), startAt: 0)
    }

    private func duplicatePlaylist(_ playlist: UserPlaylist) {
        guard let id = music.duplicatePlaylist(id: playlist.id) else { return }
        selectedPlaylistID = id
    }

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "M月d日 HH:mm"
        return formatter
    }()
}

private struct PlaylistNavRow: View {
    let playlist: UserPlaylist
    let selected: Bool
    let onSelect: () -> Void
    let onPlay: () -> Void
    let onDelete: () -> Void
    let onRename: () -> Void
    let onDuplicate: () -> Void

    @State private var hovered = false

    var body: some View {
        Button(action: onSelect) {
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(VTheme.surfaceRaised)
                        .frame(width: 38, height: 38)

                    if let cover = playlist.songs.first?.coverURL {
                        AsyncImage(url: CoverArt.highRes(cover)) { phase in
                            if case .success(let image) = phase {
                                image
                                    .resizable()
                                    .scaledToFill()
                            }
                        }
                        .frame(width: 38, height: 38)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    } else {
                        Image(systemName: "music.note.list")
                            .font(.system(size: 14))
                            .foregroundStyle(VTheme.accent.opacity(0.8))
                    }
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(playlist.name)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(selected ? VTheme.accent : VTheme.textPrimary)
                        .lineLimit(1)
                    Text("\(playlist.songs.count) 首")
                        .font(.system(size: 10.5))
                        .foregroundStyle(VTheme.textTertiary)
                }

                Spacer(minLength: 4)

                if selected {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(VTheme.accent)
                }
            }
            .padding(.horizontal, 9)
            .frame(height: 52)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(selected ? VTheme.accentSoft.opacity(0.75) : (hovered ? Color.white.opacity(0.04) : Color.clear))
            )
            .overlay(alignment: .leading) {
                if selected {
                    Capsule()
                        .fill(VTheme.accent)
                        .frame(width: 2.5, height: 18)
                        .offset(x: -1)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
        .contextMenu {
            Button("播放全部") { onPlay() }
            Button("重命名…") { onRename() }
            Button("复制歌单") { onDuplicate() }
            Divider()
            Button("删除歌单", role: .destructive) { onDelete() }
        }
        .help(playlist.name)
    }
}