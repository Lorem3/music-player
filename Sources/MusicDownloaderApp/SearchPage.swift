import SwiftUI
import MusicCore

private enum QualityFilter: String, CaseIterable, Identifiable {
    case all = "全部音质"
    case highPlus = "高品及以上"
    case losslessOnly = "仅无损"

    var id: String { rawValue }

    func matches(_ song: Song) -> Bool {
        switch self {
        case .all: return true
        case .highPlus: return song.inferredQuality >= .high
        case .losslessOnly: return song.inferredQuality >= .lossless
        }
    }
}

struct SearchPage: View {
    @EnvironmentObject private var vm: AppViewModel
    @EnvironmentObject private var player: PlayerService
    @EnvironmentObject private var music: MusicStore
    @EnvironmentObject private var onlinePlaylists: OnlinePlaylistStore
    var onOpenOnlinePlaylist: (OnlinePlaylist) -> Void = { _ in }
    @FocusState private var searchFocused: Bool
    @State private var qualityFilter: QualityFilter = .all

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header
            searchCard
            resultTabs
            if vm.searchTab == .songs {
                sourceTabBar
            }
            if vm.searchTab == .songs {
                resultsCard
            } else {
                playlistResultsCard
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
                Text("发现音乐")
                    .font(.system(size: 30, weight: .bold, design: .rounded))
                    .foregroundStyle(VTheme.textPrimary)
                Text("多源聚合搜索 · 歌曲与歌单 · 一键下载")
                    .font(.system(size: 12.5))
                    .foregroundStyle(VTheme.textSecondary)
            }
            Spacer()
        }
    }

    private var visibleSongs: [Song] {
        vm.sortedSongs.filter { qualityFilter.matches($0) }
    }

    private var countSummary: String {
        guard qualityFilter != .all else {
            return "共 \(vm.songs.count) 首 · 已勾选 \(vm.checkedCount) 首"
        }
        return "筛选出 \(visibleSongs.count)/\(vm.songs.count) 首 · 已勾选 \(vm.checkedCount) 首"
    }

    private var searchCard: some View {
        GlassCard(padding: 16) {
            HStack(spacing: 10) {
                HStack(spacing: 10) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(searchFocused ? VTheme.accent : VTheme.textTertiary)
                    TextField(searchPlaceholder, text: $vm.keyword)
                        .textFieldStyle(.plain)
                        .font(.system(size: 13.5))
                        .foregroundStyle(VTheme.textPrimary)
                        .focused($searchFocused)
                        .onSubmit { vm.beginSearch() }
                    if !vm.keyword.isEmpty {
                        Button {
                            vm.keyword = ""
                            searchFocused = true
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(VTheme.textTertiary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 14)
                .frame(height: 46)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(VTheme.surfaceRaised)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(searchFocused ? VTheme.accent.opacity(0.55) : VTheme.stroke, lineWidth: 1)
                )

                Button {
                    vm.beginSearch()
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 13, weight: .bold))
                        Text("立即搜索")
                            .font(.system(size: 13, weight: .bold))
                    }
                    .foregroundStyle(Color(hex: 0x04211E))
                    .frame(width: 120, height: 46)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(VTheme.accentGradient)
                    )
                }
                .buttonStyle(.plain)
                .disabled(vm.isBusy)
                .opacity(vm.isBusy ? 0.5 : 1)
            }
        }
    }

    private var sourceTabBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 7) {
                sourceTabChip(nil)
                ForEach(vm.orderedSources) { source in
                    sourceTabChip(source)
                }
            }
            .padding(.horizontal, 2)
            .padding(.vertical, 1)
        }
        .frame(height: 30)
    }

    private func sourceTabChip(_ source: MusicSource?) -> some View {
        let selected = vm.activeSearchSource == source
        let title = source?.shortName ?? "全部"
        let hasPreview = source?.descriptor.capabilities.contains(.previewOnly) ?? false
        return Button {
            guard vm.searchSource != source else { return }
            withAnimation(.easeInOut(duration: 0.15)) {
                vm.selectSearchSource(source)
            }
        } label: {
            HStack(spacing: 5) {
                if let source {
                    Circle()
                        .fill(Color(hex: source.descriptor.accentHex))
                        .frame(width: 5, height: 5)
                }
                Text(title)
                    .font(.system(size: 11.5, weight: selected ? .semibold : .regular))
                if hasPreview {
                    Text("试听")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(selected ? Color(hex: 0x04211E).opacity(0.65) : VTheme.warning)
                }
            }
            .foregroundStyle(selected ? Color(hex: 0x04211E) : VTheme.textSecondary)
            .padding(.horizontal, 10)
            .frame(height: 26)
            .background(
                Capsule().fill(selected ? AnyShapeStyle(VTheme.accentGradient) : AnyShapeStyle(VTheme.surfaceRaised))
            )
            .overlay(
                Capsule().stroke(selected ? Color.clear : VTheme.stroke, lineWidth: 1)
            )
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .help(source.map { "只搜索\($0.displayName)" } ?? "搜索全部已启用音源（较慢）")
    }

    private var searchPlaceholder: String {
        switch vm.searchTab {
        case .songs: return "搜索歌曲、歌手或关键词…"
        case .playlists: return "搜索公开歌单，如「周杰伦」「粤语经典」…"
        }
    }

    private var resultTabs: some View {
        HStack(spacing: 8) {
            ForEach(SearchTab.allCases) { tab in
                resultTabChip(tab)
            }
            Spacer(minLength: 0)
            if vm.searchTab == .playlists, !onlinePlaylists.favorites.isEmpty {
                Text("已收藏 \(onlinePlaylists.favorites.count) 个歌单")
                    .font(.system(size: 11))
                    .foregroundStyle(VTheme.textTertiary)
                    .padding(.trailing, 2)
            }
        }
    }

    private func resultTabChip(_ tab: SearchTab) -> some View {
        let selected = vm.searchTab == tab
        let count = tab == .songs ? vm.songs.count : vm.playlistResults.count
        return Button {
            withAnimation(.easeInOut(duration: 0.18)) {
                vm.selectSearchTab(tab)
            }
        } label: {
            HStack(spacing: 7) {
                Image(systemName: tab.icon)
                    .font(.system(size: 11))
                Text(tab.rawValue)
                    .font(.system(size: 12.5, weight: .semibold))
                if count > 0 {
                    Text("\(count)")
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
            .padding(.horizontal, 14)
            .frame(height: 34)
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
        .help(tab == .songs ? "查看歌曲搜索结果" : "查看公开歌单搜索结果")
    }

    private var playlistResultsCard: some View {
        GlassCard(padding: 0) {
            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("公开歌单")
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(VTheme.textPrimary)
                        Text("共 \(vm.playlistResults.count) 个公开歌单 · 来自 \(OnlinePlaylistService.searchablePlatforms.map(\.shortName).joined(separator: " / "))")
                            .font(.system(size: 11))
                            .foregroundStyle(VTheme.textTertiary)
                    }
                    Spacer()
                    if !vm.playlistSearchFailures.isEmpty {
                        Text(vm.playlistSearchFailures
                            .map { "\($0.key.shortName)未返回" }
                            .joined(separator: " · "))
                            .font(.system(size: 10.5))
                            .foregroundStyle(VTheme.warning.opacity(0.9))
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)

                Rectangle().fill(VTheme.stroke).frame(height: 1)

                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(vm.playlistResults) { playlist in
                            PlaylistSearchResultRow(
                                playlist: playlist,
                                isFavorite: onlinePlaylists.isFavorite(playlist),
                                onOpen: { onOpenOnlinePlaylist(playlist) },
                                onToggleFavorite: { onlinePlaylists.toggleFavorite(playlist) }
                            )
                        }
                    }
                    .padding(8)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .overlay {
                    if vm.playlistResults.isEmpty {
                        VStack(spacing: 10) {
                            Image(systemName: "music.note.list")
                                .font(.system(size: 26, weight: .light))
                                .foregroundStyle(VTheme.textTertiary)
                            Text("搜索后歌单会显示在这里")
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(VTheme.textSecondary)
                            Text("支持按关键词搜索公开歌单，收藏后可随时在「歌单」页打开")
                                .font(.system(size: 11))
                                .foregroundStyle(VTheme.textTertiary)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .allowsHitTesting(false)
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var resultsCard: some View {
        GlassCard(padding: 0) {
            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(vm.activeSearchSource.map { "歌曲结果 · \($0.displayName)" } ?? "歌曲结果")
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(VTheme.textPrimary)
                        Text(countSummary)
                            .font(.system(size: 11))
                            .foregroundStyle(VTheme.textTertiary)
                    }
                    Spacer()
                    Picker("音质筛选", selection: $qualityFilter) {
                        ForEach(QualityFilter.allCases) { option in
                            Text(option.rawValue).tag(option)
                        }
                    }
                    .pickerStyle(.menu)
                    .labelsHidden()
                    .frame(width: 108)
                    .help("按音质筛选结果")
                    Button("全选") { vm.selectAll() }
                        .buttonStyle(.plain)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(VTheme.textSecondary)
                    Button("取消") { vm.deselectAll() }
                        .buttonStyle(.plain)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(VTheme.textSecondary)
                        .padding(.trailing, 3)

                    Button {
                        guard !visibleSongs.isEmpty else { return }
                        player.setQueue(visibleSongs, startAt: 0)
                    } label: {
                        Label("全部试听", systemImage: "play.fill")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(VTheme.accent)
                            .padding(.horizontal, 11)
                            .frame(height: 28)
                            .background(
                                Capsule().fill(VTheme.accentSoft)
                            )
                    }
                    .buttonStyle(.plain)
                    .disabled(vm.songs.isEmpty)
                    .opacity(vm.songs.isEmpty ? 0.4 : 1)

                    Button {
                        vm.requestDownload(vm.checkedSongs)
                    } label: {
                        Label(
                            vm.checkedCount > 0 ? "下载选中 (\(vm.checkedCount))" : "下载选中",
                            systemImage: "arrow.down"
                        )
                        .font(.system(size: 11.5, weight: .bold))
                        .foregroundStyle(Color(hex: 0x04211E))
                        .padding(.horizontal, 12)
                        .frame(height: 28)
                        .background(Capsule().fill(VTheme.accentGradient))
                    }
                    .buttonStyle(.plain)
                    .disabled(vm.checkedCount == 0 || vm.isBusy)
                    .opacity(vm.checkedCount == 0 || vm.isBusy ? 0.45 : 1)
                    .help("下载已勾选的歌曲")
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)

                Rectangle().fill(VTheme.stroke).frame(height: 1)

                Table(visibleSongs, selection: $vm.selection, sortOrder: $vm.sortOrder) {
                    TableColumn("") { song in
                        checkCell(song)
                    }
                    .width(34)

                    TableColumn("封面") { song in
                        coverCell(song)
                    }
                    .width(54)

                    TableColumn("歌曲名", value: \.songName) { song in
                        titleCell(song)
                    }
                    .width(min: 160, ideal: 220)

                    TableColumn("歌手", value: \.singers) { song in
                        singerCell(song)
                    }
                    .width(min: 100, ideal: 140)

                    TableColumn("专辑", value: \.album) { song in
                        albumCell(song)
                    }
                    .width(min: 110, ideal: 170)

                    TableColumn("格式", value: \.format) { song in
                        formatCell(song)
                    }
                    .width(72)

                    TableColumn("音质", value: \.qualitySortKey) { song in
                        qualityCell(song)
                    }
                    .width(64)

                    TableColumn("时长", value: \.durationSortKey) { song in
                        durationCell(song)
                    }
                    .width(112)

                    TableColumn("来源", value: \.sourceSortKey) { song in
                        sourceCell(song)
                    }
                    .width(92)

                    TableColumn("") { song in
                        rowActions(for: song)
                    }
                    .width(102)
                }
                .tableStyle(.inset(alternatesRowBackgrounds: true))
                .environment(\.defaultMinListRowHeight, 52)
                .scrollContentBackground(.hidden)
                .background(Color.clear)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .overlay {
                    if vm.songs.isEmpty {
                        emptyState
                    } else if visibleSongs.isEmpty {
                        filterEmptyState
                    }
                }
                .contextMenu(forSelectionType: String.self) { ids in
                    let selected = ids.compactMap { vm.song(withID: $0) }
                    let allFavorite = !selected.isEmpty && selected.allSatisfy { music.isFavorite($0) }
                    Button("试听此歌曲") {
                        guard let first = selected.first else { return }
                        play(first)
                    }
                    .disabled(selected.isEmpty)
                    Button("下载此歌曲") {
                        vm.requestDownload(selected)
                    }
                    .disabled(selected.isEmpty)
                    Divider()
                    Button(allFavorite ? "取消收藏" : "收藏") {
                        if allFavorite {
                            selected.forEach { music.toggleFavorite($0) }
                        } else {
                            selected.filter { !music.isFavorite($0) }.forEach { music.toggleFavorite($0) }
                        }
                    }
                    .disabled(selected.isEmpty)
                    Button("添加到歌单…") {
                        music.requestAddToPlaylists(selected)
                    }
                    .disabled(selected.isEmpty)
                    Divider()
                    Button("全选所有歌曲") { vm.selectAll() }
                    Button("取消全选") { vm.deselectAll() }
                } primaryAction: { ids in
                    guard let id = ids.first, let song = vm.song(withID: id) else { return }
                    activate(song)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var filterEmptyState: some View {
        VStack(spacing: 10) {
            Image(systemName: "line.3.horizontal.decrease.circle")
                .font(.system(size: 24, weight: .light))
                .foregroundStyle(VTheme.textTertiary)
            Text("当前筛选没有匹配的歌曲")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(VTheme.textSecondary)
            Button("显示全部音质") { qualityFilter = .all }
                .buttonStyle(.plain)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(VTheme.accent)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(VTheme.surface)
        .allowsHitTesting(false)
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(VTheme.surfaceRaised)
                    .frame(width: 64, height: 64)
                Image(systemName: "music.note.list")
                    .font(.system(size: 24, weight: .light))
                    .foregroundStyle(VTheme.textTertiary)
            }
            Text("搜索后结果会显示在这里")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(VTheme.textSecondary)
            Text("按歌名、歌手或关键词搜索；导入歌单链接请到「歌单 → 导入歌单」")
                .font(.system(size: 11))
                .foregroundStyle(VTheme.textTertiary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(VTheme.surface)
        .allowsHitTesting(false)
    }

    private func checkCell(_ song: Song) -> AnyView {
        AnyView(
            Toggle("", isOn: vm.checkBinding(for: song.id))
                .toggleStyle(.checkbox)
                .labelsHidden()
        )
    }

    private func coverCell(_ song: Song) -> AnyView {
        AnyView(CoverArtView(url: song.coverURL, size: 38, radius: 7))
    }

    private func durationCell(_ song: Song) -> AnyView {
        AnyView(
            HStack(spacing: 5) {
                Text(song.displayDuration)
                    .monospacedDigit()
                Text("·")
                    .foregroundStyle(VTheme.textTertiary.opacity(0.5))
                Text(song.displaySize)
            }
            .font(.system(size: 11))
            .foregroundStyle(VTheme.textTertiary)
            .lineLimit(1)
        )
    }

    private func sourceCell(_ song: Song) -> AnyView {
        AnyView(
            Text(song.source.displayName)
                .font(.system(size: 10.5))
                .foregroundStyle(VTheme.textTertiary)
        )
    }

    private func titleCell(_ song: Song) -> AnyView {
        AnyView(
            HStack(spacing: 6) {
                Button { vm.requestDownload([song]) } label: {
                    Image(systemName: "arrow.down.circle")
                        .font(.system(size: 15))
                        .foregroundStyle(VTheme.accent)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("下载\(song.songName)")
                .help("下载到本地")

                Text(song.songName)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(VTheme.textPrimary)
                    .lineLimit(1)
                    .help(song.songName)
                if song.requiresVIP {
                    VIPBadge()
                } else if song.source.descriptor.capabilities.contains(.previewOnly) {
                    PreviewBadge()
                }
                if let license = song.license, !license.isEmpty {
                    LicenseBadge(text: license, attribution: song.attribution)
                }
            }
        )
    }

    private func singerCell(_ song: Song) -> AnyView {
        AnyView(
            Text(song.singers)
                .font(.system(size: 11.5))
                .foregroundStyle(VTheme.textSecondary)
                .lineLimit(1)
                .help(song.singers)
        )
    }

    private func albumCell(_ song: Song) -> AnyView {
        AnyView(
            Text(song.album.isEmpty ? "—" : song.album)
                .font(.system(size: 11.5))
                .foregroundStyle(song.album.isEmpty ? VTheme.textTertiary : VTheme.textSecondary)
                .lineLimit(1)
                .help(song.album)
        )
    }

    private func formatCell(_ song: Song) -> AnyView {
        AnyView(
            Text(song.format)
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(VTheme.accent)
                .padding(.horizontal, 6)
                .frame(height: 19)
                .background(Capsule().fill(VTheme.accentSoft))
        )
    }

    private func qualityCell(_ song: Song) -> AnyView {
        AnyView(
            Text(song.displayQuality)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(song.inferredQuality >= .high ? VTheme.accent : VTheme.textTertiary)
                .lineLimit(1)
                .help(qualityHelp(song))
        )
    }

    private func rowActions(for song: Song) -> AnyView {
        AnyView(
            HStack(spacing: 7) {
                AddSongMenu(song: song, player: player, music: music, vm: vm, iconSize: 13)

                Button {
                    music.toggleFavorite(song)
                } label: {
                    Image(systemName: music.isFavorite(song) ? "heart.fill" : "heart")
                        .font(.system(size: 13))
                        .foregroundStyle(music.isFavorite(song) ? VTheme.accent : VTheme.textTertiary)
                }
                .buttonStyle(.plain)
                .help(music.isFavorite(song) ? "取消收藏" : "收藏")

                Button {
                    playPause(song)
                } label: {
                    Image(systemName: playIconName(song))
                        .font(.system(size: 17))
                        .foregroundStyle(player.currentItem?.id == song.id ? VTheme.accent : VTheme.textTertiary)
                }
                .buttonStyle(.plain)
                .help("试听")
            }
        )
    }

    private func playIconName(_ song: Song) -> String {
        guard player.currentItem?.id == song.id else { return "play.circle" }
        return player.isPlaying ? "pause.circle.fill" : "play.circle.fill"
    }

    private func playPause(_ song: Song) {
        if player.currentItem?.id == song.id {
            player.togglePlayPause()
        } else {
            play(song)
        }
    }

    private func activate(_ song: Song) {
        if player.currentItem?.id == song.id {
            if !player.isPlaying { player.togglePlayPause() }
        } else {
            play(song)
        }
    }

    private func play(_ song: Song) {
        let list = vm.sortedSongs
        let index = list.firstIndex(where: { $0.id == song.id }) ?? 0
        player.setQueue(list, startAt: index)
    }

}

private struct PlaylistSearchResultRow: View {
    let playlist: OnlinePlaylist
    let isFavorite: Bool
    let onOpen: () -> Void
    let onToggleFavorite: () -> Void

    @State private var hovering = false

    var body: some View {
        HStack(spacing: 12) {
            PlaylistResultCover(url: playlist.coverURL)
                .frame(width: 46, height: 46)

            VStack(alignment: .leading, spacing: 4) {
                Text(playlist.name)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(VTheme.textPrimary)
                    .lineLimit(1)
                    .help(playlist.name)
                HStack(spacing: 8) {
                    Text(playlist.platform.shortName)
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(playlist.platform.accent)
                    if playlist.trackCount > 0 {
                        Text("\(playlist.trackCount) 首")
                            .font(.system(size: 10))
                            .foregroundStyle(VTheme.textTertiary)
                    }
                    if let playCount = playlist.playCount {
                        Label(playlistSearchCountText(playCount), systemImage: "play.circle")
                            .font(.system(size: 10))
                            .foregroundStyle(VTheme.textTertiary)
                    }
                    if !playlist.creator.isEmpty {
                        Text(playlist.creator)
                            .font(.system(size: 10))
                            .foregroundStyle(VTheme.textTertiary)
                            .lineLimit(1)
                    }
                }
            }

            Spacer(minLength: 8)

            Button(action: onToggleFavorite) {
                Image(systemName: isFavorite ? "heart.fill" : "heart")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(isFavorite ? VTheme.accent : VTheme.textTertiary)
                    .frame(width: 28, height: 28)
                    .background(Circle().fill(Color.white.opacity(0.06)))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(isFavorite ? "取消收藏歌单" : "收藏歌单")

            Button(action: onOpen) {
                HStack(spacing: 5) {
                    Text("打开")
                        .font(.system(size: 11, weight: .semibold))
                    Image(systemName: "arrow.up.forward")
                        .font(.system(size: 9, weight: .semibold))
                }
                .foregroundStyle(VTheme.accent)
                .padding(.horizontal, 10)
                .frame(height: 26)
                .background(Capsule().fill(VTheme.accentSoft))
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .help("在「歌单 → 在线歌单」中打开")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(hovering ? VTheme.surfaceHover : Color.clear)
        )
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture(perform: onOpen)
    }
}

private struct PlaylistResultCover: View {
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
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(Color.white.opacity(0.08), lineWidth: 1)
        )
    }

    private var placeholderIcon: some View {
        Image(systemName: "music.note")
            .font(.system(size: 16, weight: .light))
            .foregroundStyle(Color.white.opacity(0.26))
    }
}

private struct LicenseBadge: View {
    let text: String
    let attribution: String?

    private var label: String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.count > 14 ? String(trimmed.prefix(13)) + "…" : trimmed
    }

    var body: some View {
        Text(label)
            .font(.system(size: 9.5, weight: .semibold))
            .foregroundStyle(VTheme.textSecondary)
            .padding(.horizontal, 5)
            .frame(height: 16)
            .background(Capsule().fill(VTheme.surfaceRaised))
            .help([text, attribution].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
    }
}

private func qualityHelp(_ song: Song) -> String {
    var parts = [song.inferredQuality.displayName]
    if let bitrate = song.bitrateKbps { parts.append("\(bitrate) kbps") }
    if let sampleRate = song.sampleRateHz { parts.append("\(sampleRate) Hz") }
    if let license = song.license, !license.isEmpty { parts.append(license) }
    return parts.joined(separator: " · ")
}

private func playlistSearchCountText(_ count: Int) -> String {
    if count >= 100_000_000 {
        return String(format: "%.1f亿", Double(count) / 100_000_000)
    }
    if count >= 10_000 {
        return String(format: "%.1f万", Double(count) / 10_000)
    }
    return "\(count)"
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
