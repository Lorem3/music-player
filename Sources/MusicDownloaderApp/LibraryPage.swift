import SwiftUI
import AppKit
import MusicCore

struct LibraryPage: View {
    @EnvironmentObject private var vm: AppViewModel
    @EnvironmentObject private var player: PlayerService
    @EnvironmentObject private var music: MusicStore
    @ObservedObject var store: LibraryStore
    @ObservedObject var repair: MetadataRepairModel
    var onGoSearch: () -> Void = {}
    var onRepair: () -> Void = {}
    var onPlayTracks: ([LibraryTrack], Int) -> Void = { _, _ in }

    @State private var query = ""
    @State private var artistQuery = ""
    @State private var selectedArtist: String?
    @State private var viewMode: LibraryViewMode = .tracks
    @State private var scope: LibrarySearchScope = .local
    @State private var onlineResults: [Song] = []
    @State private var onlineQuery = ""
    @State private var onlineFailures: [SourceFailure] = []
    @State private var isSearchingOnline = false
    @State private var onlineTask: Task<Void, Never>?

    private var incompleteCount: Int {
        store.tracks.filter { $0.isMetadataIncomplete || $0.missingCover }.count
    }

    private var albums: [LibraryAlbum] {
        var groups: [String: [LibraryTrack]] = [:]
        for track in filtered where track.albumLabel != LibraryTrack.unknownAlbum {
            let artist = track.artistNames.first ?? "未知歌手"
            groups["\(track.albumLabel)\u{1}\(artist)", default: []].append(track)
        }
        return groups.map { key, tracks in
            let parts = key.split(separator: "\u{1}").map(String.init)
            let title = parts.first ?? LibraryTrack.unknownAlbum
            let artist = parts.count > 1 ? parts[1] : "未知歌手"
            let art = tracks.first(where: { $0.artwork != nil })
                ?? tracks.first(where: { $0.coverURL != nil })
            return LibraryAlbum(
                id: key,
                title: title,
                artist: artist,
                artwork: art?.artwork,
                coverURL: art?.coverURL,
                tracks: tracks
            )
        }
        .sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }

    private var unknownAlbumCount: Int {
        filtered.filter { $0.albumLabel == LibraryTrack.unknownAlbum }.count
    }

    private var filtered: [LibraryTrack] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return store.tracks.filter { track in
            if let selectedArtist, !track.artistNames.contains(selectedArtist) {
                return false
            }
            return trimmed.isEmpty
                || track.title.localizedCaseInsensitiveContains(trimmed)
                || track.artist.localizedCaseInsensitiveContains(trimmed)
                || track.album.localizedCaseInsensitiveContains(trimmed)
        }
    }

    private var isFiltering: Bool {
        !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || selectedArtist != nil
    }

    private var countText: String {
        if viewMode == .albums {
            return "共 \(albums.count) 张专辑 · \(filtered.count) 首"
        }
        if isFiltering {
            return "筛选出 \(filtered.count) / \(store.tracks.count) 首"
        }
        return "显示 \(store.tracks.count) 首"
    }

    private var onlineCountText: String {
        if isSearchingOnline { return "正在搜索在线歌曲…" }
        if onlineQuery.isEmpty { return "在已启用音源中搜索歌曲" }
        return "在线找到 \(onlineResults.count) 首"
    }

    private var visibleArtists: [LibraryFacetOption] {
        let trimmed = artistQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return store.facets.artists }
        return store.facets.artists.filter { $0.label.localizedCaseInsensitiveContains(trimmed) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            header
            HStack(alignment: .top, spacing: 14) {
                if scope == .local {
                    artistSidebar
                        .frame(width: 260)
                }
                VStack(alignment: .leading, spacing: 12) {
                    toolbar
                    if scope == .online {
                        onlineContent
                    } else {
                        content
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(.horizontal, 26)
        .padding(.top, 22)
        .padding(.bottom, 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .onAppear {
            if store.tracks.isEmpty || store.lastScanDirectory != vm.saveDirectory {
                refresh()
            }
        }
        .onDisappear {
            onlineTask?.cancel()
        }
        .onChange(of: store.facets.artists.map(\.label)) { _, labels in
            if let selectedArtist, !labels.contains(selectedArtist) {
                self.selectedArtist = nil
            }
        }
    }

    private var header: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 5) {
                Text("音乐库")
                    .font(.system(size: 30, weight: .bold, design: .rounded))
                    .foregroundStyle(VTheme.textPrimary)
                Text("本地已下载 \(store.tracks.count) 首 · 共 \(store.totalSizeText)")
                    .font(.system(size: 12.5))
                    .foregroundStyle(VTheme.textSecondary)
            }
            Spacer()
            repairButton
            Button {
                NSWorkspace.shared.open(vm.saveDirectory)
            } label: {
                Label("打开目录", systemImage: "folder")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(VTheme.textSecondary)
                    .padding(.horizontal, 12)
                    .frame(height: 30)
                    .background(
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .fill(VTheme.surface.opacity(0.8))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .stroke(VTheme.stroke, lineWidth: 1)
                    )
            }
            .buttonStyle(.plain)

            Button {
                refresh()
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(VTheme.textSecondary)
                    .rotationEffect(.degrees(store.isScanning ? 360 : 0))
                    .animation(
                        store.isScanning
                            ? .linear(duration: 1).repeatForever(autoreverses: false)
                            : .default,
                        value: store.isScanning
                    )
                    .frame(width: 30, height: 30)
                    .background(
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .fill(VTheme.surface.opacity(0.8))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .stroke(VTheme.stroke, lineWidth: 1)
                    )
            }
            .buttonStyle(.plain)
            .disabled(store.isScanning)
            .help("重新扫描保存目录")
        }
    }

    private var repairButton: some View {
        Button {
            onRepair()
        } label: {
            HStack(spacing: 6) {
                if repair.isActive {
                    ProgressView()
                        .controlSize(.mini)
                        .tint(VTheme.accent)
                } else {
                    Image(systemName: "wand.and.stars")
                        .font(.system(size: 11, weight: .semibold))
                }
                Text(repair.progressText ?? (incompleteCount > 0 ? "整理元数据 · \(incompleteCount)" : "整理元数据"))
                    .font(.system(size: 11.5, weight: .semibold))
                    .monospacedDigit()
            }
            .foregroundStyle(incompleteCount > 0 || repair.isActive ? VTheme.accent : VTheme.textSecondary)
            .padding(.horizontal, 12)
            .frame(height: 30)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(incompleteCount > 0 || repair.isActive ? VTheme.accentSoft : VTheme.surface.opacity(0.8))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .stroke(incompleteCount > 0 || repair.isActive ? VTheme.accent.opacity(0.45) : VTheme.stroke, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .disabled(store.tracks.isEmpty || store.isScanning)
        .help("打开整理页，扫描缺失标签并从网易云 / QQ 音乐补全")
    }

    private var artistSidebar: some View {
        GlassCard(padding: 0) {
            VStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("歌手")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(VTheme.textPrimary)
                    Text("\(store.facets.artists.count) 位 · 按歌曲数排序")
                        .font(.system(size: 10))
                        .foregroundStyle(VTheme.textTertiary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(13)

                Rectangle().fill(VTheme.stroke).frame(height: 1)

                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 10))
                        .foregroundStyle(VTheme.textTertiary)
                    TextField("搜索歌手…", text: $artistQuery)
                        .textFieldStyle(.plain)
                        .font(.system(size: 11.5))
                        .foregroundStyle(VTheme.textPrimary)
                    if !artistQuery.isEmpty {
                        Button {
                            artistQuery = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 10))
                                .foregroundStyle(VTheme.textTertiary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 8)
                .frame(height: 28)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(VTheme.surfaceRaised)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .stroke(VTheme.stroke, lineWidth: 1)
                )
                .padding(.horizontal, 10)
                .padding(.vertical, 9)

                Rectangle().fill(VTheme.stroke).frame(height: 1)

                ScrollView {
                    VStack(spacing: 8) {
                        ArtistNavRow(
                            label: "全部歌曲",
                            count: store.tracks.count,
                            selected: selectedArtist == nil,
                            icon: "square.stack",
                            avatarURL: nil
                        ) {
                            selectedArtist = nil
                        }

                        Rectangle()
                            .fill(VTheme.stroke.opacity(0.7))
                            .frame(height: 1)
                            .padding(.horizontal, 2)

                        if visibleArtists.isEmpty {
                            Text("没有匹配的歌手")
                                .font(.system(size: 11))
                                .foregroundStyle(VTheme.textTertiary)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 18)
                        } else {
                            LazyVGrid(
                                columns: [
                                    GridItem(.flexible(), spacing: 6),
                                    GridItem(.flexible(), spacing: 6),
                                ],
                                spacing: 6
                            ) {
                                ForEach(visibleArtists) { option in
                                    ArtistGridCard(
                                        label: option.label,
                                        count: option.count,
                                        selected: selectedArtist == option.label,
                                        avatarURL: store.artistAvatars[option.label]
                                    ) {
                                        selectedArtist = option.label
                                    }
                                    .task(id: option.label) {
                                        await store.loadArtistAvatar(named: option.label)
                                    }
                                }
                            }
                        }
                    }
                    .padding(8)
                }
            }
        }
        .frame(maxHeight: .infinity)
    }

    private var toolbar: some View {
        GlassCard(padding: 12) {
            HStack(spacing: 12) {
                scopeSwitch

                searchField

                Text(scope == .online ? onlineCountText : countText)
                    .font(.system(size: 11))
                    .foregroundStyle(VTheme.textTertiary)
                    .lineLimit(1)

                Spacer(minLength: 8)

                if scope == .online {
                    if !onlineResults.isEmpty {
                        Button {
                            player.setQueue(items: store.playbackItems(for: onlineResults), startAt: 0)
                        } label: {
                            Label("全部试听", systemImage: "play.fill")
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(VTheme.textSecondary)
                                .padding(.horizontal, 12)
                                .frame(height: 30)
                                .background(
                                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                                        .fill(VTheme.surface.opacity(0.8))
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                                        .stroke(VTheme.stroke, lineWidth: 1)
                                )
                        }
                        .buttonStyle(.plain)

                        Button {
                            vm.requestDownload(onlineResults)
                        } label: {
                            Label("下载全部", systemImage: "arrow.down.circle")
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
                    }
                } else {
                    HStack(spacing: 2) {
                        modeButton(icon: "music.note", title: "歌曲", mode: .tracks)
                        modeButton(icon: "rectangle.stack", title: "专辑", mode: .albums)
                    }
                    .padding(2)
                    .background(
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .fill(VTheme.surfaceRaised.opacity(0.8))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .stroke(VTheme.stroke, lineWidth: 1)
                    )

                    if !filtered.isEmpty {
                        Button {
                            onPlayTracks(filtered, 0)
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
                    }
                }
            }
        }
    }

    private var scopeSwitch: some View {
        HStack(spacing: 2) {
            scopeButton(icon: "internaldrive", title: "本地", target: .local)
            scopeButton(icon: "globe", title: "在线", target: .online)
        }
        .padding(2)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(VTheme.surfaceRaised.opacity(0.8))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .stroke(VTheme.stroke, lineWidth: 1)
        )
    }

    private func scopeButton(icon: String, title: String, target: LibrarySearchScope) -> some View {
        Button {
            selectScope(target)
        } label: {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 9.5, weight: .semibold))
                Text(title)
                    .font(.system(size: 10.5, weight: .semibold))
            }
            .foregroundStyle(scope == target ? VTheme.textPrimary : VTheme.textTertiary)
            .padding(.horizontal, 8)
            .frame(height: 24)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(scope == target ? VTheme.surfaceHover : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(target == .local ? "搜索本地已下载歌曲" : "搜索在线歌曲")
    }

    private var searchField: some View {
        HStack(spacing: 9) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 12))
                .foregroundStyle(VTheme.textTertiary)
            TextField(
                scope == .local ? "在音乐库中搜索…" : "搜索在线歌曲，回车搜索…",
                text: $query
            )
            .textFieldStyle(.plain)
            .font(.system(size: 12.5))
            .foregroundStyle(VTheme.textPrimary)
            .onSubmit {
                if scope == .online {
                    submitOnlineSearch()
                }
            }
            if !query.isEmpty {
                Button {
                    clearQuery()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(VTheme.textTertiary)
                }
                .buttonStyle(.plain)
            }
            if scope == .online {
                Button {
                    submitOnlineSearch()
                } label: {
                    Image(systemName: "arrow.right.circle.fill")
                        .font(.system(size: 14))
                        .foregroundStyle(
                            query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                ? VTheme.textTertiary
                                : VTheme.accent
                        )
                }
                .buttonStyle(.plain)
                .disabled(query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .help("搜索在线歌曲")
            }
        }
        .padding(.horizontal, 12)
        .frame(width: scope == .local ? 260 : 300, height: 32)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(VTheme.surfaceRaised)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .stroke(VTheme.stroke, lineWidth: 1)
        )
    }

    @ViewBuilder
    private var content: some View {
        if store.isScanning && store.tracks.isEmpty {
            VStack(spacing: 12) {
                ProgressView()
                    .controlSize(.small)
                Text("正在扫描本地音乐…")
                    .font(.system(size: 12))
                    .foregroundStyle(VTheme.textSecondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if filtered.isEmpty {
            emptyState
        } else if viewMode == .albums {
            if albums.isEmpty {
                noAlbumState
            } else {
                LibraryAlbumGrid(
                    albums: albums,
                    unknownCount: unknownAlbumCount,
                    onOpen: openAlbum
                )
            }
        } else {
            LibraryGrid(tracks: filtered, onPlayTracks: onPlayTracks)
        }
    }

    @ViewBuilder
    private var onlineContent: some View {
        if isSearchingOnline {
            VStack(spacing: 12) {
                ProgressView()
                    .controlSize(.small)
                Text("正在搜索在线歌曲…")
                    .font(.system(size: 12))
                    .foregroundStyle(VTheme.textSecondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if onlineQuery.isEmpty {
            onlineIdleState
        } else if onlineResults.isEmpty {
            onlineEmptyState
        } else {
            onlineResultsList
        }
    }

    private var onlineIdleState: some View {
        VStack(spacing: 14) {
            ZStack {
                Circle()
                    .fill(VTheme.surfaceRaised)
                    .frame(width: 72, height: 72)
                Image(systemName: "globe")
                    .font(.system(size: 26, weight: .light))
                    .foregroundStyle(VTheme.textTertiary)
            }
            Text("搜索在线歌曲")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(VTheme.textSecondary)
            Text("输入关键词后回车，在已启用的音乐源中搜索；结果可直接试听或下载")
                .font(.system(size: 11.5))
                .foregroundStyle(VTheme.textTertiary)
            if vm.orderedSources.isEmpty {
                Text("请先在「设置 → 音源」中至少启用一个音乐来源")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(VTheme.accent)
            } else {
                Text("当前音源：\(vm.orderedSources.map(\.displayName).joined(separator: " · "))")
                    .font(.system(size: 10.5))
                    .foregroundStyle(VTheme.textTertiary)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var onlineEmptyState: some View {
        VStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(VTheme.surfaceRaised)
                    .frame(width: 72, height: 72)
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 26, weight: .light))
                    .foregroundStyle(VTheme.textTertiary)
            }
            Text("没有找到「\(onlineQuery)」的在线歌曲")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(VTheme.textSecondary)
            if onlineFailures.isEmpty {
                Text("试试更换关键词，或切换回「本地」查看已下载的歌曲")
                    .font(.system(size: 11.5))
                    .foregroundStyle(VTheme.textTertiary)
            } else {
                Text(
                    onlineFailures
                        .map { "\($0.source.displayName)：\($0.message)" }
                        .joined(separator: "\n")
                )
                .font(.system(size: 10.5))
                .foregroundStyle(VTheme.textTertiary)
                .multilineTextAlignment(.center)
                .lineLimit(4)
            }
            Button("切回本地") { selectScope(.local) }
                .buttonStyle(AccentButtonStyle(prominent: false))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var onlineResultsList: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Text("在线结果")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(VTheme.textPrimary)
                Text("点击歌曲试听，已下载的歌曲会优先播放本地文件")
                    .font(.system(size: 10.5))
                    .foregroundStyle(VTheme.textTertiary)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 2)

            GlassCard(padding: 0) {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(Array(onlineResults.enumerated()), id: \.element.id) { index, song in
                            OnlineSongRow(
                                song: song,
                                hasLocalCopy: store.contains(song: song),
                                isFavorite: music.isFavorite(song),
                                isCurrent: player.currentItem?.song?.id == song.id,
                                isPlaying: player.isPlaying,
                                onPlay: { playOnline(song) },
                                onToggleFavorite: { music.toggleFavorite(song) },
                                onDownload: { vm.requestDownload([song]) },
                                onAddToPlaylist: { music.requestAddToPlaylists([song]) }
                            )
                            if index != onlineResults.count - 1 {
                                Rectangle()
                                    .fill(VTheme.stroke.opacity(0.55))
                                    .frame(height: 1)
                                    .padding(.leading, 64)
                            }
                        }
                    }
                    .padding(.vertical, 6)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func selectScope(_ target: LibrarySearchScope) {
        guard scope != target else { return }
        scope = target
        if target == .online {
            if !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                submitOnlineSearch()
            }
        } else {
            onlineTask?.cancel()
            onlineTask = nil
            isSearchingOnline = false
        }
    }

    private func clearQuery() {
        query = ""
        if scope == .online {
            onlineTask?.cancel()
            onlineTask = nil
            onlineResults = []
            onlineQuery = ""
            onlineFailures = []
            isSearchingOnline = false
        }
    }

    private func submitOnlineSearch() {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            vm.alert = AppAlert(title: "提示", message: "请输入你要搜索的关键词。")
            return
        }
        guard !vm.orderedSources.isEmpty else {
            vm.alert = AppAlert(title: "提示", message: "请先在「设置 → 音源」中至少启用一个音乐来源。")
            return
        }
        onlineTask?.cancel()
        onlineQuery = trimmed
        onlineResults = []
        onlineFailures = []
        isSearchingOnline = true
        onlineTask = Task {
            let outcome = await SearchService.search(
                keyword: trimmed,
                sources: vm.orderedSources,
                perSourceLimit: vm.perSourceLimit
            )
            guard !Task.isCancelled, onlineQuery == trimmed else { return }
            onlineResults = outcome.songs
            onlineFailures = outcome.failures
            isSearchingOnline = false
            if !outcome.songs.isEmpty {
                vm.showToast("已找到 \(outcome.songs.count) 首在线歌曲")
            }
        }
    }

    private func playOnline(_ song: Song) {
        guard let index = onlineResults.firstIndex(where: { $0.id == song.id }) else { return }
        if player.currentItem?.song?.id == song.id {
            player.togglePlayPause()
            return
        }
        player.setQueue(items: store.playbackItems(for: onlineResults), startAt: index)
    }

    private func modeButton(icon: String, title: String, mode: LibraryViewMode) -> some View {
        Button {
            viewMode = mode
        } label: {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 9.5, weight: .semibold))
                Text(title)
                    .font(.system(size: 10.5, weight: .semibold))
            }
            .foregroundStyle(viewMode == mode ? VTheme.textPrimary : VTheme.textTertiary)
            .padding(.horizontal, 8)
            .frame(height: 24)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(viewMode == mode ? VTheme.surfaceHover : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(mode == .albums ? "按专辑浏览" : "按歌曲浏览")
    }

    private func openAlbum(_ album: LibraryAlbum) {
        selectedArtist = album.artist == "未知歌手" ? nil : album.artist
        viewMode = .tracks
    }

    private var noAlbumState: some View {
        VStack(spacing: 14) {
            Image(systemName: "rectangle.stack")
                .font(.system(size: 30, weight: .light))
                .foregroundStyle(VTheme.textTertiary)
            Text("这些歌曲还没有专辑信息")
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(VTheme.textSecondary)
            Text("可以先点「整理元数据」补全专辑标签")
                .font(.system(size: 11.5))
                .foregroundStyle(VTheme.textTertiary)
            Button("整理元数据") { onRepair() }
                .buttonStyle(AccentButtonStyle())
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var emptyState: some View {
        VStack(spacing: 14) {
            ZStack {
                Circle()
                    .fill(VTheme.surfaceRaised)
                    .frame(width: 72, height: 72)
                Image(systemName: isFiltering ? "line.3.horizontal.decrease.circle" : "waveform.path")
                    .font(.system(size: 26, weight: .light))
                    .foregroundStyle(VTheme.textTertiary)
            }
            Text(isFiltering ? "没有找到匹配的本地歌曲" : "音乐库还是空的")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(VTheme.textSecondary)
            if isFiltering {
                Text("试试更换关键词，或清除部分筛选条件")
                    .font(.system(size: 11.5))
                    .foregroundStyle(VTheme.textTertiary)
                Button("清除筛选与搜索") {
                    query = ""
                    artistQuery = ""
                    selectedArtist = nil
                }
                .buttonStyle(AccentButtonStyle(prominent: false))
            } else {
                Text("在搜索页下载歌曲后，会自动出现在这里")
                    .font(.system(size: 11.5))
                    .foregroundStyle(VTheme.textTertiary)
                Button("去搜索") { onGoSearch() }
                    .buttonStyle(AccentButtonStyle())
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func refresh() {
        let directory = vm.saveDirectory
        Task {
            await store.refresh(directory: directory)
        }
    }
}

private struct LibraryGrid: View {
    let tracks: [LibraryTrack]
    let onPlayTracks: ([LibraryTrack], Int) -> Void

    var body: some View {
        ScrollView {
            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 162, maximum: 196), spacing: 18)],
                alignment: .leading,
                spacing: 22
            ) {
                ForEach(Array(tracks.enumerated()), id: \.element.id) { index, track in
                    LibraryTrackCard(track: track) {
                        onPlayTracks(tracks, index)
                    }
                }
            }
            .padding(.top, 4)
            .padding(.bottom, 20)
            .padding(.horizontal, 2)
        }
    }
}

private enum LibrarySearchScope {
    case local
    case online
}

private struct OnlineSongRow: View {
    @EnvironmentObject private var player: PlayerService
    @EnvironmentObject private var music: MusicStore
    @EnvironmentObject private var vm: AppViewModel

    let song: Song
    let hasLocalCopy: Bool
    let isFavorite: Bool
    let isCurrent: Bool
    let isPlaying: Bool
    let onPlay: () -> Void
    let onToggleFavorite: () -> Void
    let onDownload: () -> Void
    let onAddToPlaylist: () -> Void

    @State private var hovered = false

    var body: some View {
        HStack(spacing: 10) {
            CoverArtView(url: song.coverURL, size: 38, radius: 7)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 5) {
                    Text(song.songName)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(isCurrent ? VTheme.accent : VTheme.textPrimary)
                        .lineLimit(1)
                        .help(song.songName)
                    if song.requiresVIP {
                        VIPBadge()
                    }
                    if hasLocalCopy {
                        Text("本地已有")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(VTheme.accent)
                            .padding(.horizontal, 6)
                            .frame(height: 16)
                            .background(Capsule().fill(VTheme.accentSoft))
                    }
                }
                Text(song.singers)
                    .font(.system(size: 11))
                    .foregroundStyle(VTheme.textSecondary)
                    .lineLimit(1)
            }
            .frame(minWidth: 170, maxWidth: 300, alignment: .leading)

            Text(song.album.isEmpty ? "—" : song.album)
                .font(.system(size: 11))
                .foregroundStyle(song.album.isEmpty ? VTheme.textTertiary : VTheme.textSecondary)
                .lineLimit(1)
                .frame(width: 160, alignment: .leading)

            Text(song.format)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(VTheme.accent)
                .padding(.horizontal, 6)
                .frame(height: 19)
                .background(Capsule().fill(VTheme.accentSoft))
                .frame(width: 62)

            Text(song.displayDuration)
                .font(.system(size: 11))
                .monospacedDigit()
                .foregroundStyle(VTheme.textTertiary)
                .frame(width: 48)

            Text(song.source.displayName)
                .font(.system(size: 10.5))
                .foregroundStyle(VTheme.textTertiary)
                .lineLimit(1)
                .frame(width: 76, alignment: .leading)

            Spacer(minLength: 8)

            AddSongMenu(song: song, player: player, music: music, vm: vm, iconSize: 13)

            Button(action: onToggleFavorite) {
                Image(systemName: isFavorite ? "heart.fill" : "heart")
                    .font(.system(size: 13))
                    .foregroundStyle(isFavorite ? VTheme.accent : VTheme.textTertiary)
                    .frame(width: 24, height: 24)
            }
            .buttonStyle(.plain)
            .help(isFavorite ? "取消收藏" : "收藏")

            Button(action: onPlay) {
                Image(systemName: isCurrent
                      ? (isPlaying ? "pause.circle.fill" : "play.circle.fill")
                      : "play.circle")
                    .font(.system(size: 17))
                    .foregroundStyle(isCurrent ? VTheme.accent : VTheme.textTertiary)
                    .frame(width: 24, height: 24)
            }
            .buttonStyle(.plain)
            .help("试听")

            Button(action: onDownload) {
                Image(systemName: "arrow.down.circle")
                    .font(.system(size: 15))
                    .foregroundStyle(VTheme.textTertiary)
                    .frame(width: 24, height: 24)
            }
            .buttonStyle(.plain)
            .help("下载此歌曲")
        }
        .padding(.horizontal, 12)
        .frame(height: 54)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(isCurrent
                      ? VTheme.accentSoft.opacity(0.45)
                      : (hovered ? Color.white.opacity(0.04) : Color.clear))
                .padding(.horizontal, 6)
        )
        .contentShape(Rectangle())
        .onTapGesture(perform: onPlay)
        .onHover { hovered = $0 }
        .contextMenu {
            Button("试听此歌曲", action: onPlay)
            Button("下载此歌曲", action: onDownload)
            Divider()
            Button(isFavorite ? "取消收藏" : "收藏", action: onToggleFavorite)
            Button("添加到歌单…", action: onAddToPlaylist)
        }
    }
}

private enum LibraryViewMode {
    case tracks
    case albums
}

private struct LibraryAlbum: Identifiable {
    let id: String
    let title: String
    let artist: String
    let artwork: NSImage?
    let coverURL: URL?
    let tracks: [LibraryTrack]
}

private struct LibraryAlbumGrid: View {
    let albums: [LibraryAlbum]
    let unknownCount: Int
    let onOpen: (LibraryAlbum) -> Void

    var body: some View {
        ScrollView {
            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 162, maximum: 196), spacing: 18)],
                alignment: .leading,
                spacing: 22
            ) {
                ForEach(albums) { album in
                    LibraryAlbumCard(album: album) {
                        onOpen(album)
                    }
                }
            }
            .padding(.top, 4)
            .padding(.horizontal, 2)

            if unknownCount > 0 {
                Text("另有 \(unknownCount) 首未识别专辑的歌曲未归入分组，可在「歌曲」视图查看")
                    .font(.system(size: 10.5))
                    .foregroundStyle(VTheme.textTertiary)
                    .padding(.top, 18)
                    .padding(.bottom, 20)
            } else {
                Color.clear.frame(height: 20)
            }
        }
    }
}

private struct LibraryAlbumCard: View {
    let album: LibraryAlbum
    let onOpen: () -> Void

    @State private var hovered = false

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            GeometryReader { proxy in
                CoverArtView(
                    url: album.coverURL,
                    image: album.artwork,
                    size: proxy.size.width,
                    radius: 16
                )
                .overlay(alignment: .topTrailing) {
                    Text("\(album.tracks.count) 首")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(VTheme.textPrimary)
                        .padding(.horizontal, 8)
                        .frame(height: 20)
                        .background(Capsule().fill(Color.black.opacity(0.55)))
                        .padding(9)
                }
            }
            .aspectRatio(1, contentMode: .fit)
            .scaleEffect(hovered ? 1.012 : 1)
            .animation(.easeOut(duration: 0.16), value: hovered)

            VStack(alignment: .leading, spacing: 3) {
                Text(album.title)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(VTheme.textPrimary)
                    .lineLimit(1)
                Text(album.artist)
                    .font(.system(size: 11))
                    .foregroundStyle(VTheme.textSecondary)
                    .lineLimit(1)
                Text("\(album.tracks.count) 首歌曲")
                    .font(.system(size: 10))
                    .foregroundStyle(VTheme.textTertiary)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture(perform: onOpen)
        .onHover { hovered = $0 }
        .help("查看专辑「\(album.title)」的 \(album.tracks.count) 首歌曲")
    }
}

private struct LibraryTrackCard: View {
    @EnvironmentObject private var player: PlayerService
    @EnvironmentObject private var music: MusicStore
    @EnvironmentObject private var vm: AppViewModel

    let track: LibraryTrack
    let onPlay: () -> Void

    @State private var hovered = false

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            GeometryReader { proxy in
                CoverArtView(
                    url: track.coverURL,
                    image: track.artwork,
                    size: proxy.size.width,
                    radius: 16
                )
                .overlay(alignment: .bottomTrailing) {
                    Button {
                        onPlay()
                    } label: {
                        TrackPlayPauseIcon(trackID: track.id)
                            .frame(width: 36, height: 36)
                            .background(Circle().fill(VTheme.accentGradient))
                            .shadow(color: .black.opacity(0.35), radius: 10, y: 4)
                    }
                    .buttonStyle(.plain)
                    .padding(10)
                    .opacity(hovered ? 1 : 0.82)
                    .scaleEffect(hovered ? 1.06 : 1)
                    .animation(.easeOut(duration: 0.16), value: hovered)
                }
                .overlay(alignment: .topLeading) {
                    TrackCurrentBadge(trackID: track.id)
                }
                .overlay(alignment: .topTrailing) {
                    AddSongMenu(track: track, player: player, music: music, vm: vm, iconSize: 13, chrome: true)
                        .padding(9)
                        .opacity(hovered ? 1 : 0.68)
                }
            }
            .aspectRatio(1, contentMode: .fit)
            .scaleEffect(hovered ? 1.012 : 1)
            .animation(.easeOut(duration: 0.16), value: hovered)

            VStack(alignment: .leading, spacing: 3) {
                TrackTitleLabel(trackID: track.id, title: track.title)
                Text(track.artist)
                    .font(.system(size: 11))
                    .foregroundStyle(VTheme.textSecondary)
                    .lineLimit(1)
                HStack(spacing: 5) {
                    Text(track.durationText)
                        .monospacedDigit()
                    Text("·")
                    Text(ByteCountFormatter.string(fromByteCount: track.fileSize, countStyle: .file))
                    Spacer(minLength: 0)
                }
                .font(.system(size: 10))
                .foregroundStyle(VTheme.textTertiary)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { onPlay() }
        .onHover { hovered = $0 }
        .contextMenu {
            Button("播放") { onPlay() }
            Button("在 Finder 中显示") {
                NSWorkspace.shared.activateFileViewerSelecting([track.url])
            }
        }
        .help("\(track.title) - \(track.artist)")
    }
}

private struct TrackPlayPauseIcon: View {
    @EnvironmentObject private var player: PlayerService
    let trackID: String

    var body: some View {
        Image(systemName: player.currentItem?.id == trackID && player.isPlaying ? "pause.fill" : "play.fill")
            .font(.system(size: 13, weight: .bold))
            .foregroundStyle(Color(hex: 0x04211E))
    }
}

private struct TrackCurrentBadge: View {
    @EnvironmentObject private var player: PlayerService
    let trackID: String

    var body: some View {
        if player.currentItem?.id == trackID {
            Text(player.isPlaying ? "正在播放" : "已暂停")
                .font(.system(size: 9.5, weight: .semibold))
                .foregroundStyle(Color(hex: 0x04211E))
                .padding(.horizontal, 8)
                .frame(height: 20)
                .background(Capsule().fill(VTheme.accent))
                .padding(9)
        }
    }
}

private struct TrackTitleLabel: View {
    @EnvironmentObject private var player: PlayerService
    let trackID: String
    let title: String

    var body: some View {
        Text(title)
            .font(.system(size: 12.5, weight: .semibold))
            .foregroundStyle(player.currentItem?.id == trackID ? VTheme.accent : VTheme.textPrimary)
            .lineLimit(1)
    }
}

private struct ArtistAvatar: View {
    let label: String
    let icon: String?
    let avatarURL: URL?
    let selected: Bool
    var size: CGFloat = 24

    private static let palette: [Color] = [
        VTheme.accent,
        VTheme.violet,
        Color(hex: 0x6EA8FF),
        Color(hex: 0xF2C14E),
        Color(hex: 0xE58FB8),
        Color(hex: 0x7BD88F),
    ]

    private var monogram: String {
        guard let character = label.first(where: { !$0.isWhitespace }) else { return "♪" }
        return String(character).uppercased()
    }

    private var tint: Color {
        guard icon == nil else { return VTheme.accent }
        let seed = label.unicodeScalars.reduce(0) { $0 + Int($1.value) }
        return Self.palette[seed % Self.palette.count]
    }

    @ViewBuilder
    private var content: some View {
        if let icon {
            Image(systemName: icon)
                .font(.system(size: size * 0.42, weight: .semibold))
                .foregroundStyle(selected ? VTheme.accent : tint)
        } else if let avatarURL {
            AsyncImage(url: avatarURL) { phase in
                if case .success(let image) = phase {
                    image
                        .resizable()
                        .scaledToFill()
                } else {
                    monogramText
                }
            }
        } else {
            monogramText
        }
    }

    private var monogramText: some View {
        Text(monogram)
            .font(.system(size: size * 0.44, weight: .bold, design: .rounded))
            .foregroundStyle(selected ? VTheme.accent : tint)
    }

    var body: some View {
        ZStack {
            Circle()
                .fill(tint.opacity(selected ? 0.24 : 0.13))
            content
                .frame(width: size, height: size)
                .clipShape(Circle())
            Circle()
                .stroke(tint.opacity(selected ? 0.42 : 0.18), lineWidth: 0.8)
        }
        .frame(width: size, height: size)
    }
}

private struct ArtistNavRow: View {
    let label: String
    let count: Int
    let selected: Bool
    let icon: String?
    let avatarURL: URL?
    let action: () -> Void

    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 9) {
                ArtistAvatar(
                    label: label,
                    icon: icon,
                    avatarURL: avatarURL,
                    selected: selected,
                    size: 24
                )

                Text(label)
                    .font(.system(size: 12, weight: selected ? .semibold : .medium))
                    .foregroundStyle(selected ? VTheme.accent : VTheme.textPrimary)
                    .lineLimit(1)

                Spacer(minLength: 6)

                Text("\(count)")
                    .font(.system(size: 9.5, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(selected ? VTheme.accent.opacity(0.9) : VTheme.textTertiary)
                    .padding(.horizontal, 6)
                    .frame(height: 18)
                    .background(
                        Capsule(style: .continuous)
                            .fill(selected ? VTheme.accent.opacity(0.12) : Color.white.opacity(0.04))
                    )
                    .overlay(
                        Capsule(style: .continuous)
                            .stroke(selected ? VTheme.accent.opacity(0.22) : Color.white.opacity(0.05), lineWidth: 0.6)
                    )
            }
            .padding(.horizontal, 7)
            .frame(height: 34)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(selected ? VTheme.accentSoft.opacity(0.72) : (hovered ? Color.white.opacity(0.035) : Color.clear))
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
        .animation(.easeOut(duration: 0.14), value: hovered)
        .animation(.easeOut(duration: 0.14), value: selected)
        .help(label)
    }
}

private struct ArtistGridCard: View {
    let label: String
    let count: Int
    let selected: Bool
    let avatarURL: URL?
    let action: () -> Void

    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                ArtistAvatar(
                    label: label,
                    icon: nil,
                    avatarURL: avatarURL,
                    selected: selected,
                    size: 28
                )

                VStack(alignment: .leading, spacing: 1) {
                    Text(label)
                        .font(.system(size: 11, weight: selected ? .semibold : .medium))
                        .foregroundStyle(selected ? VTheme.accent : VTheme.textPrimary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                    Text("\(count) 首")
                        .font(.system(size: 9))
                        .monospacedDigit()
                        .foregroundStyle(selected ? VTheme.accent.opacity(0.8) : VTheme.textTertiary)
                        .lineLimit(1)
                }

                Spacer(minLength: 0)
            }
            .padding(.horizontal, 7)
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: 46)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(selected ? VTheme.accentSoft.opacity(0.72) : (hovered ? Color.white.opacity(0.035) : Color.clear))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
        .animation(.easeOut(duration: 0.14), value: hovered)
        .animation(.easeOut(duration: 0.14), value: selected)
        .help(label)
    }
}
