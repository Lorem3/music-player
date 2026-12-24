import SwiftUI
import MusicCore

struct OnlinePlaylistBrowser: View {
    @EnvironmentObject private var store: OnlinePlaylistStore
    @EnvironmentObject private var player: PlayerService
    @EnvironmentObject private var vm: AppViewModel
    @EnvironmentObject private var music: MusicStore
    @EnvironmentObject private var tasks: PlaylistTaskCenter

    @State private var platformFilter: OnlinePlaylistPlatform?
    @State private var showFavorites = false
    @State private var songs: [Song] = []
    @State private var qqTracks: [QQPlaylistTrack] = []
    @State private var isLoadingDetail = false
    @State private var detailError: String?
    @State private var parseJobID: UUID?
    @State private var parsePlaylistID: String?

    @State private var searchText = ""
    @State private var activeQuery = ""
    @State private var searchResults: [OnlinePlaylist] = []
    @State private var searchFailures: [OnlinePlaylistPlatform: String] = [:]
    @State private var isSearchingPlaylists = false
    @State private var searchTask: Task<Void, Never>?
    @FocusState private var searchFocused: Bool

    private let detailPreviewLimit = 100
    private let sidebarWidth: CGFloat = 300

    var body: some View {
        VStack(spacing: 12) {
            playlistSearchBar
            platformBar
            HStack(alignment: .top, spacing: 14) {
                sidebar
                detailPanel
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: platformFilter) {
            if activeQuery.isEmpty {
                await loadFeatured()
            } else {
                await runPlaylistSearch(activeQuery)
            }
        }
        .onChange(of: store.parsedSongs) { _, _ in
            guard let playlist = store.selectedPlaylist, playlist.platform == .qq,
                  songs.isEmpty, let cached = store.parsedSongs(for: playlist) else { return }
            songs = cached
            qqTracks = []
        }
        .onChange(of: showFavorites) { _, _ in
            syncSelection()
        }
        .onDisappear { searchTask?.cancel() }
    }

    // MARK: - Search

    private var playlistSearchBar: some View {
        HStack(spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(searchFocused ? VTheme.accent : VTheme.textTertiary)
                TextField("搜索公开歌单，如「周杰伦」「粤语经典」…", text: $searchText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12.5))
                    .foregroundStyle(VTheme.textPrimary)
                    .focused($searchFocused)
                    .onSubmit { submitPlaylistSearch() }
                if !searchText.isEmpty {
                    Button {
                        if activeQuery.isEmpty {
                            searchText = ""
                        } else {
                            clearPlaylistSearch()
                        }
                        searchFocused = true
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(VTheme.textTertiary)
                    }
                    .buttonStyle(.plain)
                    .help("清除搜索")
                }
            }
            .padding(.horizontal, 12)
            .frame(height: 38)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(VTheme.surfaceRaised)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(searchFocused ? VTheme.accent.opacity(0.55) : VTheme.stroke, lineWidth: 1)
            )

            Button {
                submitPlaylistSearch()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 11.5, weight: .bold))
                    Text("搜索歌单")
                        .font(.system(size: 12, weight: .bold))
                }
                .foregroundStyle(Color(hex: 0x04211E))
                .padding(.horizontal, 16)
                .frame(height: 38)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(VTheme.accentGradient)
                )
            }
            .buttonStyle(.plain)
            .disabled(!canSubmitSearch)
            .opacity(canSubmitSearch ? 1 : 0.5)
            .help("在网易云 / 酷我 / 酷狗搜索公开歌单")
        }
    }

    private var canSubmitSearch: Bool {
        !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !isSearchingPlaylists
    }

    private func submitPlaylistSearch() {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return }
        searchTask?.cancel()
        searchText = query
        activeQuery = query
        searchResults = []
        searchFailures = [:]
        isSearchingPlaylists = true
        searchTask = Task { await runPlaylistSearch(query) }
    }

    private func clearPlaylistSearch() {
        searchTask?.cancel()
        searchTask = nil
        searchText = ""
        activeQuery = ""
        searchResults = []
        searchFailures = [:]
        isSearchingPlaylists = false
        Task { await loadFeatured() }
    }

    private func loadFeatured() async {
        if let platformFilter {
            await store.load(platformFilter)
        } else {
            await store.loadAll()
        }
        syncSelection()
    }

    private func runPlaylistSearch(_ query: String) async {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let platforms = platformFilter.map { [$0] } ?? OnlinePlaylistService.searchablePlatforms
        isSearchingPlaylists = true
        defer { if !Task.isCancelled { isSearchingPlaylists = false } }
        let outcome = await OnlinePlaylistService.search(keyword: trimmed, platforms: platforms)
        guard !Task.isCancelled, activeQuery == trimmed else { return }
        searchResults = outcome.playlists
        searchFailures = outcome.failures
        syncSelection()
    }

    private var searchFailureText: String? {
        guard !activeQuery.isEmpty, !searchFailures.isEmpty else { return nil }
        return searchFailures
            .sorted { $0.key.rawValue < $1.key.rawValue }
            .map { "\($0.key.shortName)：\($0.value)" }
            .joined(separator: " · ")
    }

    // MARK: - Platform bar

    private var platformBar: some View {
        HStack(spacing: 8) {
            platformChip(nil)
            ForEach(OnlinePlaylistPlatform.allCases) { platform in
                platformChip(platform)
            }
            Spacer(minLength: 8)
            if !store.loadingPlatforms.isEmpty || isSearchingPlaylists {
                ProgressView()
                    .controlSize(.mini)
                    .tint(VTheme.accent)
            }
            Button {
                refresh()
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 10.5, weight: .semibold))
                    Text("刷新")
                        .font(.system(size: 10.5, weight: .medium))
                }
                .foregroundStyle(VTheme.textSecondary)
                .padding(.horizontal, 10)
                .frame(height: 28)
                .background(Capsule().fill(Color.white.opacity(0.05)))
                .overlay(Capsule().stroke(VTheme.stroke, lineWidth: 1))
            }
            .buttonStyle(.plain)
            .disabled(!store.loadingPlatforms.isEmpty || isSearchingPlaylists)
            .opacity(store.loadingPlatforms.isEmpty && !isSearchingPlaylists ? 1 : 0.5)
            .help(activeQuery.isEmpty ? "重新抓取当前平台的在线歌单" : "重新搜索当前关键词")
        }
    }

    private func platformChip(_ platform: OnlinePlaylistPlatform?) -> some View {
        let isSelected = platformFilter == platform
        let accent = platform?.accent ?? VTheme.accent
        return Button {
            platformFilter = platform
        } label: {
            HStack(spacing: 6) {
                Image(systemName: platform?.symbol ?? "square.grid.2x2")
                    .font(.system(size: 10.5, weight: .semibold))
                Text(platform?.shortName ?? "全部平台")
                    .font(.system(size: 11, weight: isSelected ? .semibold : .regular))
                if let platform, store.isLoading(platform) {
                    ProgressView()
                        .controlSize(.mini)
                        .tint(accent)
                }
            }
            .foregroundStyle(isSelected ? VTheme.textPrimary : VTheme.textSecondary)
            .padding(.horizontal, 11)
            .frame(height: 28)
            .background(
                Capsule().fill(isSelected ? accent.opacity(0.16) : Color.white.opacity(0.04))
            )
            .overlay(
                Capsule().stroke(isSelected ? accent.opacity(0.42) : Color.clear, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .help(platform?.displayName ?? "查看全部平台歌单")
    }

    // MARK: - Sidebar

    private var sidebar: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                if activeQuery.isEmpty {
                    sidebarTab("热门歌单", active: !showFavorites) {
                        showFavorites = false
                    }
                    sidebarTab("收藏", active: showFavorites, count: store.favorites.count) {
                        showFavorites = true
                    }
                    Spacer(minLength: 4)
                    if !store.loadingPlatforms.isEmpty {
                        ProgressView()
                            .controlSize(.mini)
                            .tint(VTheme.accent)
                    }
                } else {
                    sidebarTab("搜索结果", active: true, count: searchResults.count) {}
                    Text("“\(activeQuery)”")
                        .font(.system(size: 10))
                        .foregroundStyle(VTheme.textTertiary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer(minLength: 4)
                    if isSearchingPlaylists {
                        ProgressView()
                            .controlSize(.mini)
                            .tint(VTheme.accent)
                    } else {
                        Button {
                            clearPlaylistSearch()
                        } label: {
                            HStack(spacing: 3) {
                                Image(systemName: "xmark")
                                    .font(.system(size: 8, weight: .bold))
                                Text("清除")
                                    .font(.system(size: 10, weight: .medium))
                            }
                            .foregroundStyle(VTheme.textTertiary)
                            .padding(.horizontal, 7)
                            .frame(height: 22)
                            .background(Capsule().fill(Color.white.opacity(0.05)))
                            .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .help("清除搜索，返回热门歌单")
                    }
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)

            Rectangle().fill(VTheme.stroke).frame(height: 1)

            sidebarContent
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .frame(width: sidebarWidth)
        .frame(maxHeight: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(VTheme.surface.opacity(0.86))
        )
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(VTheme.stroke, lineWidth: 1)
        )
    }

    @ViewBuilder
    private var sidebarContent: some View {
        if !activeQuery.isEmpty {
            searchSidebarContent
        } else {
            let playlists = visiblePlaylists
            if playlists.isEmpty {
                if showFavorites {
                    favoritesEmptyState
                } else if !store.loadingPlatforms.isEmpty {
                    loadingState("正在加载歌单…")
                } else if let message = visibleError {
                    sidebarError(message)
                } else {
                    emptyState
                }
            } else {
                playlistList(playlists, footer: visibleError)
            }
        }
    }

    @ViewBuilder
    private var searchSidebarContent: some View {
        if isSearchingPlaylists && searchResults.isEmpty {
            loadingState("正在搜索公开歌单…")
        } else if visiblePlaylists.isEmpty {
            if let message = searchFailureText {
                searchEmptyState(title: "暂时没有搜到歌单", message: message)
            } else {
                searchEmptyState(
                    title: "没有找到相关歌单",
                    message: "换个关键词试试，例如「周杰伦」「粤语经典」「摇滚」"
                )
            }
        } else {
            playlistList(visiblePlaylists, footer: searchFailureText)
        }
    }

    private func playlistList(_ playlists: [OnlinePlaylist], footer: String?) -> some View {
        VStack(spacing: 0) {
            ScrollView {
                LazyVStack(spacing: 4) {
                    ForEach(playlists) { playlist in
                        OnlinePlaylistRow(playlist: playlist, isSelected: store.selectedPlaylist?.id == playlist.id) {
                            open(playlist)
                        }
                    }
                }
                .padding(8)
            }
            if let footer {
                Text(footer)
                    .font(.system(size: 9.5))
                    .foregroundStyle(VTheme.warning.opacity(0.9))
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 12)
                    .padding(.bottom, 8)
            }
        }
    }

    private var visiblePlaylists: [OnlinePlaylist] {
        if !activeQuery.isEmpty {
            if let platformFilter {
                return searchResults.filter { $0.platform == platformFilter }
            }
            return searchResults
        }
        var list: [OnlinePlaylist]
        if showFavorites {
            list = store.favorites
        } else if let platformFilter {
            list = store.playlists(for: platformFilter)
        } else {
            list = OnlinePlaylistPlatform.allCases.flatMap { store.playlists(for: $0) }
        }
        if let platformFilter {
            list = list.filter { $0.platform == platformFilter }
        }
        if !showFavorites, let selected = store.selectedPlaylist,
           platformFilter == nil || selected.platform == platformFilter,
           !list.contains(where: { $0.id == selected.id }) {
            list.insert(selected, at: 0)
        }
        return list
    }

    private var visibleError: String? {
        if showFavorites { return nil }
        if let platformFilter {
            return store.error(for: platformFilter)
        }
        let messages = OnlinePlaylistPlatform.allCases.compactMap { platform -> String? in
            guard let error = store.error(for: platform) else { return nil }
            return "\(platform.shortName)：\(error)"
        }
        return messages.isEmpty ? nil : messages.joined(separator: " · ")
    }

    private func searchEmptyState(title: String, message: String) -> some View {
        VStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 20, weight: .light))
                .foregroundStyle(VTheme.textTertiary)
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(VTheme.textSecondary)
            Text(message)
                .font(.system(size: 10))
                .foregroundStyle(VTheme.textTertiary)
                .multilineTextAlignment(.center)
                .lineLimit(4)
        }
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity)
        .frame(height: 220)
    }

    private func loadingState(_ text: String) -> some View {
        VStack(spacing: 10) {
            ProgressView()
                .controlSize(.small)
                .tint(VTheme.accent)
            Text(text)
                .font(.system(size: 11))
                .foregroundStyle(VTheme.textTertiary)
        }
        .frame(maxWidth: .infinity)
        .frame(height: 220)
    }

    private func sidebarError(_ message: String) -> some View {
        VStack(spacing: 10) {
            Image(systemName: "wifi.exclamationmark")
                .font(.system(size: 20, weight: .light))
                .foregroundStyle(VTheme.textTertiary)
            Text("歌单目录加载失败")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(VTheme.textSecondary)
            Text(message)
                .font(.system(size: 10))
                .foregroundStyle(VTheme.textTertiary)
                .multilineTextAlignment(.center)
                .lineLimit(3)
            Button("重试") { refresh() }
                .buttonStyle(AccentButtonStyle(prominent: false))
        }
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity)
        .frame(height: 240)
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Image(systemName: "music.note.list")
                .font(.system(size: 20, weight: .light))
                .foregroundStyle(VTheme.textTertiary)
            Text("这个平台暂时没有返回歌单")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(VTheme.textSecondary)
            Button("重新加载") { refresh() }
                .buttonStyle(AccentButtonStyle(prominent: false))
        }
        .frame(maxWidth: .infinity)
        .frame(height: 220)
    }

    private func sidebarTab(
        _ title: String,
        active: Bool,
        count: Int? = nil,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Text(title)
                    .font(.system(size: 11.5, weight: active ? .semibold : .medium))
                if let count, count > 0 {
                    Text("\(count)")
                        .font(.system(size: 9, weight: .semibold))
                        .monospacedDigit()
                        .padding(.horizontal, 4)
                        .frame(minWidth: 14, minHeight: 14)
                        .background(Capsule().fill(active ? VTheme.accent.opacity(0.22) : Color.white.opacity(0.07)))
                }
            }
            .foregroundStyle(active ? VTheme.textPrimary : VTheme.textSecondary)
            .padding(.horizontal, 9)
            .frame(height: 24)
            .background(Capsule().fill(active ? Color.white.opacity(0.08) : Color.clear))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private var favoritesEmptyState: some View {
        VStack(spacing: 10) {
            Image(systemName: "heart")
                .font(.system(size: 20, weight: .light))
                .foregroundStyle(VTheme.textTertiary)
            Text("还没有收藏的在线歌单")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(VTheme.textSecondary)
            Text("在热门歌单或搜索结果中点按心形即可收藏")
                .font(.system(size: 10))
                .foregroundStyle(VTheme.textTertiary)
                .multilineTextAlignment(.center)
                .lineLimit(3)
        }
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity)
        .frame(height: 220)
    }

    private func refresh() {
        if !activeQuery.isEmpty {
            searchTask?.cancel()
            searchTask = Task { await runPlaylistSearch(activeQuery) }
            return
        }
        Task {
            if let platformFilter {
                await store.load(platformFilter, force: true)
            } else {
                await store.loadAll(force: true)
            }
            syncSelection()
        }
    }

    // MARK: - Detail

    private var detailPanel: some View {
        Group {
            if let selected = store.selectedPlaylist {
                detailView(selected)
            } else {
                detailPlaceholder
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(VTheme.surface.opacity(0.86))
        )
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(VTheme.stroke, lineWidth: 1)
        )
    }

    private var detailPlaceholder: some View {
        VStack(spacing: 10) {
            Image(systemName: "music.note.list")
                .font(.system(size: 26, weight: .light))
                .foregroundStyle(VTheme.textTertiary)
            Text("选择左侧歌单查看曲目")
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(VTheme.textSecondary)
            Text("可直接试听、解析当前歌单，或导入到「我的歌单」")
                .font(.system(size: 10.5))
                .foregroundStyle(VTheme.textTertiary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func detailView(_ playlist: OnlinePlaylist) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 14) {
                PlaylistCover(url: playlist.coverURL)
                    .frame(width: 88, height: 88)

                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 7) {
                        platformPill(playlist.platform)
                        if playlist.trackCount > 0 {
                            Text("\(playlist.trackCount) 首")
                                .font(.system(size: 9.5))
                                .foregroundStyle(VTheme.textTertiary)
                        }
                        if let playCount = playlist.playCount {
                            Label(playCountText(playCount), systemImage: "play.circle")
                                .font(.system(size: 9.5))
                                .foregroundStyle(VTheme.textTertiary)
                        }
                    }
                    HStack(spacing: 8) {
                        Text(playlist.name)
                            .font(.system(size: 20, weight: .bold, design: .rounded))
                            .foregroundStyle(VTheme.textPrimary)
                            .lineLimit(2)
                        favoriteButton(playlist)
                            .padding(.top, 1)
                    }
                    if !playlist.creator.isEmpty {
                        Text(playlist.creator)
                            .font(.system(size: 10.5))
                            .foregroundStyle(VTheme.textSecondary)
                    }
                    if !playlist.intro.isEmpty {
                        Text(playlist.intro)
                            .font(.system(size: 10))
                            .foregroundStyle(VTheme.textTertiary)
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if playlist.platform == .qq && songs.isEmpty && !isParsing(playlist) {
                        Text("QQ 歌单点击「解析歌单」后即可在当前页试听。")
                            .font(.system(size: 10))
                            .foregroundStyle(VTheme.warning.opacity(0.92))
                    }
                    actionBar(playlist)
                        .padding(.top, 3)
                }

                Spacer(minLength: 0)
            }

            songPanel(playlist)
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func favoriteButton(_ playlist: OnlinePlaylist) -> some View {
        let isFavorite = store.isFavorite(playlist)
        return Button {
            store.toggleFavorite(playlist)
        } label: {
            Image(systemName: isFavorite ? "heart.fill" : "heart")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(isFavorite ? VTheme.accent : VTheme.textSecondary)
                .frame(width: 28, height: 28)
                .background(Circle().fill(Color.white.opacity(0.07)))
                .overlay(Circle().stroke(isFavorite ? VTheme.accent.opacity(0.35) : Color.clear, lineWidth: 1))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(isFavorite ? "取消收藏歌单" : "收藏歌单")
    }

    private func actionBar(_ playlist: OnlinePlaylist) -> some View {
        HStack(spacing: 8) {
            if playlist.platform == .qq {
                Button {
                    parseInPlace(playlist)
                } label: {
                    HStack(spacing: 6) {
                        if isParsing(playlist) {
                            ProgressView()
                                .controlSize(.mini)
                                .tint(VTheme.textPrimary)
                        } else {
                            Image(systemName: "bolt.horizontal.circle")
                        }
                        Text(isParsing(playlist) ? "解析中…" : (songs.isEmpty ? "解析歌单" : "重新解析"))
                    }
                }
                .buttonStyle(AccentButtonStyle())
                .disabled(isParsing(playlist))
                .help("在当前页按已选音乐源逐首匹配可试听的版本")
            }

            Button {
                player.setQueue(songs, startAt: 0)
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "play.fill")
                    Text("播放全部")
                }
            }
            .buttonStyle(AccentButtonStyle(prominent: playlist.platform != .qq))
            .disabled(songs.isEmpty)
            .opacity(songs.isEmpty ? 0.5 : 1)

            Button {
                tasks.importOnlinePlaylist(playlist, sources: vm.orderedSources, music: music)
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "square.and.arrow.down")
                    Text("导入我的歌单")
                }
            }
            .buttonStyle(AccentButtonStyle(prominent: false))
            .help("在后台解析歌单并加入「我的歌单」，可在右下角任务面板查看进度")
        }
    }

    private func songPanel(_ playlist: OnlinePlaylist) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text("歌曲列表")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(VTheme.textPrimary)
                if isParsing(playlist) {
                    Text("正在匹配可试听版本…")
                        .font(.system(size: 9.5))
                        .foregroundStyle(VTheme.accent)
                } else if !songs.isEmpty {
                    Text("\(songs.count) 首 · 可试听")
                        .font(.system(size: 9.5))
                        .foregroundStyle(VTheme.textTertiary)
                } else if playlist.platform == .qq && !qqTracks.isEmpty {
                    Text("\(qqTracks.count) 首 · 待解析")
                        .font(.system(size: 9.5))
                        .foregroundStyle(VTheme.textTertiary)
                }
                Spacer()
                if isLoadingDetail || isParsing(playlist) {
                    ProgressView()
                        .controlSize(.mini)
                        .tint(VTheme.accent)
                }
            }
            .padding(.horizontal, 13)
            .padding(.vertical, 10)

            Rectangle().fill(VTheme.stroke).frame(height: 1)

            songContent(playlist)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.black.opacity(0.12))
        )
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(VTheme.stroke.opacity(0.8), lineWidth: 1)
        )
    }

    @ViewBuilder
    private func songContent(_ playlist: OnlinePlaylist) -> some View {
        if isLoadingDetail && songs.isEmpty && qqTracks.isEmpty {
            loadingState("正在读取歌单曲目…")
        } else if let detailError, songs.isEmpty && qqTracks.isEmpty {
            VStack(spacing: 10) {
                Text(detailError)
                    .font(.system(size: 11))
                    .foregroundStyle(VTheme.textTertiary)
                    .multilineTextAlignment(.center)
                    .lineLimit(3)
                    .frame(maxWidth: 460)
                Button("重试") {
                    Task { await loadDetail(playlist) }
                }
                .buttonStyle(AccentButtonStyle(prominent: false))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if playlist.platform == .qq && songs.isEmpty {
            if qqTracks.isEmpty {
                emptyState
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(Array(qqTracks.enumerated()), id: \.offset) { index, track in
                            QQTrackRow(index: index + 1, track: track, accent: playlist.platform.accent)
                        }
                    }
                    .padding(.vertical, 6)
                }
            }
        } else if songs.isEmpty {
            emptyState
        } else {
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(Array(songs.enumerated()), id: \.element.id) { index, song in
                        DiscoverSongRow(
                            index: index + 1,
                            song: song,
                            accent: playlist.platform.accent,
                            isCurrent: player.currentItem?.song?.id == song.id,
                            isPlaying: player.isPlaying
                        ) {
                            if player.currentItem?.song?.id == song.id {
                                player.togglePlayPause()
                            } else {
                                player.setQueue(songs, startAt: index)
                            }
                        }
                    }
                }
                .padding(.vertical, 6)
            }
        }
    }

    // MARK: - Selection & parsing

    private func syncSelection() {
        let playlists = visiblePlaylists
        if let selected = store.selectedPlaylist, playlists.contains(where: { $0.id == selected.id }) {
            restoreDetailIfNeeded(selected)
            return
        }
        if let first = playlists.first {
            open(first)
        } else {
            store.selectedPlaylist = nil
            songs = []
            qqTracks = []
            detailError = nil
        }
    }

    private func restoreDetailIfNeeded(_ playlist: OnlinePlaylist) {
        guard songs.isEmpty, qqTracks.isEmpty, !isLoadingDetail else { return }
        if playlist.platform == .qq, let cached = store.parsedSongs(for: playlist) {
            songs = cached
            return
        }
        Task { await loadDetail(playlist) }
    }

    private func open(_ playlist: OnlinePlaylist) {
        guard store.selectedPlaylist?.id != playlist.id else { return }
        store.selectedPlaylist = playlist
        songs = []
        qqTracks = []
        detailError = nil
        parseJobID = nil
        parsePlaylistID = nil
        if playlist.platform == .qq, let cached = store.parsedSongs(for: playlist) {
            songs = cached
            return
        }
        Task { await loadDetail(playlist) }
    }

    private func isParsing(_ playlist: OnlinePlaylist) -> Bool {
        guard parsePlaylistID == playlist.id, let parseJobID else { return false }
        return tasks.isRunning(parseJobID)
    }

    private func parseInPlace(_ playlist: OnlinePlaylist) {
        guard !isParsing(playlist) else { return }
        parsePlaylistID = playlist.id
        parseJobID = tasks.parseOnlinePlaylistForPreview(playlist, sources: vm.orderedSources) { matched in
            parseJobID = nil
            parsePlaylistID = nil
            store.setParsedSongs(matched, for: playlist)
            guard store.selectedPlaylist?.id == playlist.id else { return }
            songs = matched
            qqTracks = []
        }
    }

    private func loadDetail(_ playlist: OnlinePlaylist) async {
        isLoadingDetail = true
        detailError = nil
        defer { isLoadingDetail = false }
        do {
            if playlist.platform == .qq {
                let info = try await OnlinePlaylistService.qqPlaylistInfo(playlist, maxSongs: 200)
                guard store.selectedPlaylist?.id == playlist.id else { return }
                qqTracks = info.tracks
            } else {
                let list = try await OnlinePlaylistService.songs(for: playlist, maxSongs: detailPreviewLimit)
                guard store.selectedPlaylist?.id == playlist.id else { return }
                songs = list
                if list.isEmpty {
                    detailError = "这个歌单暂时没有可播放的歌曲。"
                }
            }
        } catch {
            guard store.selectedPlaylist?.id == playlist.id else { return }
            detailError = error.localizedDescription
        }
    }
}

// MARK: - Rows

private struct OnlinePlaylistRow: View {
    @EnvironmentObject private var store: OnlinePlaylistStore

    let playlist: OnlinePlaylist
    let isSelected: Bool
    let action: () -> Void

    @State private var hovering = false

    var body: some View {
        let isFavorite = store.isFavorite(playlist)
        HStack(spacing: 10) {
                PlaylistCover(url: playlist.coverURL)
                    .frame(width: 44, height: 44)

                VStack(alignment: .leading, spacing: 3) {
                    Text(playlist.name)
                        .font(.system(size: 12, weight: isSelected ? .semibold : .medium))
                        .foregroundStyle(isSelected ? VTheme.textPrimary : VTheme.textSecondary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    HStack(spacing: 6) {
                        Text(playlist.platform.shortName)
                            .foregroundStyle(playlist.platform.accent)
                        if playlist.trackCount > 0 {
                            Text("\(playlist.trackCount) 首")
                                .foregroundStyle(VTheme.textTertiary)
                        }
                        if let playCount = playlist.playCount {
                            Text(playCountText(playCount))
                                .foregroundStyle(VTheme.textTertiary)
                        }
                    }
                    .font(.system(size: 9))
                    .lineLimit(1)
                }

                Spacer(minLength: 0)

                Button {
                    store.toggleFavorite(playlist)
                } label: {
                    Image(systemName: isFavorite ? "heart.fill" : "heart")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(isFavorite ? VTheme.accent : (hovering ? VTheme.textSecondary : VTheme.textTertiary))
                        .frame(width: 24, height: 24)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(isFavorite ? "取消收藏歌单" : "收藏歌单")
            }
            .padding(6)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(
                        isSelected
                            ? playlist.platform.accent.opacity(0.14)
                            : (hovering ? VTheme.surfaceHover : Color.clear)
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(isSelected ? playlist.platform.accent.opacity(0.38) : Color.clear, lineWidth: 1)
            )
            .contentShape(Rectangle())
            .onHover { hovering = $0 }
            .onTapGesture(perform: action)
            .help("查看《\(playlist.name)》")
    }
}

private struct PlaylistCover: View {
    let url: URL?

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Color(hex: 0x1D2230), Color(hex: 0x12151C)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            if let url {
                AsyncImage(url: CoverArt.highRes(url)) { phase in
                    switch phase {
                    case .success(let image):
                        image.resizable().scaledToFill()
                    default:
                        placeholderIcon
                    }
                }
            } else {
                placeholderIcon
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .stroke(Color.white.opacity(0.08), lineWidth: 1)
        )
    }

    private var placeholderIcon: some View {
        Image(systemName: "music.note")
            .font(.system(size: 26, weight: .light))
            .foregroundStyle(Color.white.opacity(0.26))
    }
}

private func platformPill(_ platform: OnlinePlaylistPlatform) -> some View {
    HStack(spacing: 4) {
        Image(systemName: platform.symbol)
            .font(.system(size: 8, weight: .semibold))
        Text(platform.shortName)
            .font(.system(size: 8.5, weight: .semibold))
    }
    .foregroundStyle(platform.accent)
    .padding(.horizontal, 6)
    .frame(height: 18)
    .background(Capsule().fill(Color.black.opacity(0.42)))
    .overlay(Capsule().stroke(platform.accent.opacity(0.35), lineWidth: 1))
}

private func playCountText(_ count: Int) -> String {
    if count >= 100_000_000 {
        return String(format: "%.1f亿", Double(count) / 100_000_000)
    }
    if count >= 10_000 {
        return String(format: "%.1f万", Double(count) / 10_000)
    }
    return "\(count)"
}

private struct DiscoverSongRow: View {
    @EnvironmentObject private var player: PlayerService
    @EnvironmentObject private var music: MusicStore
    @EnvironmentObject private var vm: AppViewModel

    let index: Int
    let song: Song
    let accent: Color
    let isCurrent: Bool
    let isPlaying: Bool
    let action: () -> Void

    @State private var hovering = false

    var body: some View {
        HStack(spacing: 10) {
            ZStack {
                if isCurrent {
                    Image(systemName: isPlaying ? "waveform" : "pause.fill")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(accent)
                        .symbolEffect(.variableColor.iterative, isActive: isPlaying)
                } else {
                    Text(String(format: "%02d", index))
                        .font(.system(size: 9.5, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(hovering ? accent : VTheme.textTertiary)
                }
            }
            .frame(width: 22)

            VStack(alignment: .leading, spacing: 2) {
                Text(song.songName)
                    .font(.system(size: 12.5, weight: isCurrent ? .semibold : .medium))
                    .foregroundStyle(isCurrent ? accent : VTheme.textPrimary)
                    .lineLimit(1)
                Text(song.singers)
                    .font(.system(size: 10))
                    .foregroundStyle(VTheme.textSecondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            Text(song.source.shortName)
                .font(.system(size: 9, weight: .medium))
                .foregroundStyle(VTheme.textTertiary)
                .padding(.horizontal, 6)
                .frame(height: 16)
                .background(Capsule().fill(Color.white.opacity(0.05)))

            Text(song.displayDuration)
                .font(.system(size: 9.5))
                .monospacedDigit()
                .foregroundStyle(VTheme.textTertiary)
                .frame(width: 38, alignment: .trailing)

            AddSongMenu(song: song, player: player, music: music, vm: vm, iconSize: 12)

            Image(systemName: hovering ? "play.circle.fill" : "play.circle")
                .font(.system(size: 13))
                .foregroundStyle(hovering ? accent : Color.white.opacity(0.22))
                .frame(width: 16)
        }
        .padding(.horizontal, 13)
        .frame(height: 40)
        .background(
            Rectangle().fill(isCurrent ? accent.opacity(0.10) : (hovering ? VTheme.surfaceHover : Color.clear))
        )
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture(perform: action)
        .help("试听「\(song.songName)」")
    }
}

private struct QQTrackRow: View {
    let index: Int
    let track: QQPlaylistTrack
    let accent: Color

    var body: some View {
        HStack(spacing: 10) {
            Text(String(format: "%02d", index))
                .font(.system(size: 9.5, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(VTheme.textTertiary)
                .frame(width: 22, alignment: .trailing)

            VStack(alignment: .leading, spacing: 2) {
                Text(track.songName)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(VTheme.textPrimary)
                    .lineLimit(1)
                Text(track.singers)
                    .font(.system(size: 10))
                    .foregroundStyle(VTheme.textSecondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            Text("待解析")
                .font(.system(size: 9, weight: .medium))
                .foregroundStyle(accent.opacity(0.9))
                .padding(.horizontal, 6)
                .frame(height: 16)
                .background(Capsule().fill(accent.opacity(0.12)))

            if let duration = track.durationSeconds, duration > 0 {
                Text(formatTime(Double(duration)))
                    .font(.system(size: 9.5))
                    .monospacedDigit()
                    .foregroundStyle(VTheme.textTertiary)
                    .frame(width: 38, alignment: .trailing)
            } else {
                Text("--:--")
                    .font(.system(size: 9.5))
                    .monospacedDigit()
                    .foregroundStyle(VTheme.textTertiary)
                    .frame(width: 38, alignment: .trailing)
            }
        }
        .padding(.horizontal, 13)
        .frame(height: 40)
    }
}

private extension OnlinePlaylistPlatform {
    var accent: Color {
        switch self {
        case .netease: return Color(hex: 0xF4485C)
        case .qq: return Color(hex: 0x2ECC8F)
        case .kuwo: return Color(hex: 0xFF7A45)
        case .kugou: return Color(hex: 0x4A9EFF)
        case .qishui: return Color(hex: 0x22C3D6)
        }
    }
}