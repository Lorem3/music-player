import SwiftUI
import MusicCore

struct LikedPage: View {
    @EnvironmentObject private var player: PlayerService
    @EnvironmentObject private var music: MusicStore
    @EnvironmentObject private var library: LibraryStore
    var onGoSearch: () -> Void = {}

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            header
            content
        }
        .padding(.horizontal, 26)
        .padding(.top, 22)
        .padding(.bottom, 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var header: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 5) {
                Text("喜欢")
                    .font(.system(size: 30, weight: .bold, design: .rounded))
                    .foregroundStyle(VTheme.textPrimary)
                Text("收藏了 \(music.favorites.count) 首歌曲 · 在播放页或搜索结果点按心形即可收藏")
                    .font(.system(size: 12.5))
                    .foregroundStyle(VTheme.textSecondary)
            }
            Spacer()
            LocalDataBadge()
        }
    }

    @ViewBuilder
    private var content: some View {
        if music.favorites.isEmpty {
            MineEmptyState(
                icon: "heart",
                title: "还没有喜欢的歌曲",
                subtitle: "在播放页或搜索结果中点按心形按钮，即可收藏当前收听的歌曲"
            ) {
                Button("去搜索") { onGoSearch() }
                    .buttonStyle(AccentButtonStyle())
            }
        } else {
            let songs = music.favorites.map(\.song)
            SongListCard(
                title: "喜欢的歌曲",
                detail: "共 \(songs.count) 首",
                onPlayAll: { player.setQueue(items: library.playbackItems(for: songs), startAt: 0) }
            ) {
                ForEach(music.favorites) { entry in
                    MineSongRow(
                        song: entry.song,
                        isCurrent: player.currentItem?.id == library.playbackID(for: entry.song),
                        isPlaying: player.isPlaying,
                        subtitle: entry.song.album.isEmpty ? entry.song.source.displayName : entry.song.album,
                        onPlay: { play(entry.song, in: songs) },
                        trailing: { FavoriteToggleButton(song: entry.song) }
                    )
                }
            }
        }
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
}

struct RecentPage: View {
    @EnvironmentObject private var player: PlayerService
    @EnvironmentObject private var music: MusicStore
    @EnvironmentObject private var library: LibraryStore
    var onGoSearch: () -> Void = {}

    @State private var confirmClearHistory = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            header
            content
        }
        .padding(.horizontal, 26)
        .padding(.top, 22)
        .padding(.bottom, 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .confirmationDialog(
            "清空播放历史",
            isPresented: $confirmClearHistory,
            titleVisibility: .visible
        ) {
            Button("清空历史", role: .destructive) { music.clearHistory() }
            Button("取消", role: .cancel) {}
        } message: {
            Text("将移除全部 \(music.history.count) 条历史记录，喜欢和歌单不受影响。")
        }
    }

    private var header: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 5) {
                Text("最近")
                    .font(.system(size: 30, weight: .bold, design: .rounded))
                    .foregroundStyle(VTheme.textPrimary)
                Text("最近播放 \(music.history.count) 首 · 自动去重，最多保留最近 300 首")
                    .font(.system(size: 12.5))
                    .foregroundStyle(VTheme.textSecondary)
            }
            Spacer()
            if !music.history.isEmpty {
                Button {
                    confirmClearHistory = true
                } label: {
                    Label("清空历史", systemImage: "trash")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(VTheme.textTertiary)
                        .padding(.horizontal, 11)
                        .frame(height: 28)
                        .background(Capsule().fill(VTheme.surfaceRaised))
                }
                .buttonStyle(.plain)
            }
            LocalDataBadge()
        }
    }

    @ViewBuilder
    private var content: some View {
        if music.history.isEmpty {
            MineEmptyState(
                icon: "clock.arrow.circlepath",
                title: "还没有播放记录",
                subtitle: "试听过的歌曲会自动出现在这里，最多保留最近 300 首"
            ) {
                Button("去听歌") { onGoSearch() }
                    .buttonStyle(AccentButtonStyle())
            }
        } else {
            let songs = music.history.map(\.song)
            SongListCard(
                title: "最近播放",
                detail: "共 \(music.history.count) 首 · 按最近播放排序",
                onPlayAll: { player.setQueue(items: library.playbackItems(for: songs), startAt: 0) }
            ) {
                ForEach(music.history) { entry in
                    MineSongRow(
                        song: entry.song,
                        isCurrent: player.currentItem?.id == library.playbackID(for: entry.song),
                        isPlaying: player.isPlaying,
                        subtitle: historyTimeText(entry.playedAt),
                        onPlay: { play(entry.song, in: songs) },
                        trailing: { FavoriteToggleButton(song: entry.song) }
                    )
                }
            }
        }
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

    private func historyTimeText(_ date: Date) -> String {
        let calendar = Calendar.current
        let time = Self.timeFormatter.string(from: date)
        if calendar.isDateInToday(date) { return "今天 \(time)" }
        if calendar.isDateInYesterday(date) { return "昨天 \(time)" }
        if calendar.isDate(date, equalTo: Date(), toGranularity: .year) {
            return Self.dateFormatter.string(from: date)
        }
        return Self.yearFormatter.string(from: date)
    }

    private static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "HH:mm"
        return formatter
    }()

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "M月d日"
        return formatter
    }()

    private static let yearFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "yyyy年M月d日"
        return formatter
    }()
}

struct LocalDataBadge: View {
    var body: some View {
        HStack(spacing: 8) {
            Circle().fill(VTheme.accent).frame(width: 6, height: 6)
            Text("数据保存在本机")
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(VTheme.textSecondary)
        }
        .padding(.horizontal, 12)
        .frame(height: 28)
        .background(Capsule().fill(VTheme.surface.opacity(0.7)))
        .overlay(Capsule().stroke(VTheme.stroke, lineWidth: 1))
    }
}

struct MineEmptyState<Actions: View>: View {
    let icon: String
    let title: String
    let subtitle: String
    @ViewBuilder var actions: Actions

    var body: some View {
        VStack(spacing: 14) {
            ZStack {
                Circle()
                    .fill(VTheme.surfaceRaised)
                    .frame(width: 72, height: 72)
                Image(systemName: icon)
                    .font(.system(size: 26, weight: .light))
                    .foregroundStyle(VTheme.textTertiary)
            }
            Text(title)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(VTheme.textSecondary)
            Text(subtitle)
                .font(.system(size: 11.5))
                .foregroundStyle(VTheme.textTertiary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 360)
            actions
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(VTheme.surface.opacity(0.55))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .stroke(VTheme.stroke, lineWidth: 1)
        )
    }
}

struct SongListCard<Rows: View>: View {
    let title: String
    let detail: String
    var playDisabled = false
    let onPlayAll: () -> Void
    @ViewBuilder var rows: Rows

    var body: some View {
        GlassCard(padding: 0) {
            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title)
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(VTheme.textPrimary)
                        Text(detail)
                            .font(.system(size: 11))
                            .foregroundStyle(VTheme.textTertiary)
                    }
                    Spacer()
                    Button {
                        onPlayAll()
                    } label: {
                        Label("播放全部", systemImage: "play.fill")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(VTheme.accent)
                            .padding(.horizontal, 11)
                            .frame(height: 28)
                            .background(Capsule().fill(VTheme.accentSoft))
                    }
                    .buttonStyle(.plain)
                    .disabled(playDisabled)
                    .opacity(playDisabled ? 0.4 : 1)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)

                Rectangle().fill(VTheme.stroke).frame(height: 1)

                ScrollView {
                    LazyVStack(spacing: 2) {
                        rows
                    }
                    .padding(8)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct FavoriteToggleButton: View {
    @EnvironmentObject private var music: MusicStore
    let song: Song

    var body: some View {
        Button {
            music.toggleFavorite(song)
        } label: {
            Image(systemName: music.isFavorite(song) ? "heart.fill" : "heart")
                .font(.system(size: 13))
                .foregroundStyle(music.isFavorite(song) ? VTheme.accent : VTheme.textTertiary)
                .frame(width: 26, height: 26)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(music.isFavorite(song) ? "取消喜欢" : "喜欢")
    }
}

struct MineSongRow<Trailing: View>: View {
    @EnvironmentObject private var vm: AppViewModel
    @EnvironmentObject private var player: PlayerService
    @EnvironmentObject private var music: MusicStore

    let song: Song
    let isCurrent: Bool
    let isPlaying: Bool
    let subtitle: String
    let onPlay: () -> Void
    @ViewBuilder var trailing: Trailing
    var onRemove: (() -> Void)?
    var isSelecting = false
    var isSelected = false
    var onToggleSelect: (() -> Void)?

    @State private var hovered = false

    var body: some View {
        HStack(spacing: 12) {
            if isSelecting {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(isSelected ? VTheme.accent : VTheme.textTertiary)
                    .frame(width: 20)
            }

            CoverArtView(url: song.coverURL, size: 42, radius: 9)
                .overlay {
                    if !isSelecting && (hovered || isCurrent) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .fill(Color.black.opacity(0.45))
                            Image(systemName: isCurrent && isPlaying ? "waveform" : "play.fill")
                                .font(.system(size: 13, weight: .bold))
                                .foregroundStyle(VTheme.accent)
                        }
                    }
                }

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 5) {
                    Text(song.songName)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(isCurrent ? VTheme.accent : VTheme.textPrimary)
                        .lineLimit(1)
                    if song.requiresVIP {
                        VIPBadge()
                    }
                }
                Text(song.singers)
                    .font(.system(size: 10.5))
                    .foregroundStyle(VTheme.textSecondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            if !subtitle.isEmpty {
                Text(subtitle)
                    .font(.system(size: 10.5))
                    .foregroundStyle(VTheme.textTertiary)
                    .lineLimit(1)
                    .frame(maxWidth: 180, alignment: .trailing)
            }

            trailing

            AddSongMenu(song: song, player: player, music: music, vm: vm, iconSize: 13)

            if let onRemove {
                Button {
                    onRemove()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(VTheme.textTertiary)
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(.plain)
                .help("从歌单移除")
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 54)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(
                    isCurrent
                        ? VTheme.accentSoft.opacity(0.6)
                        : (isSelected
                            ? VTheme.accentSoft.opacity(0.35)
                            : (hovered ? Color.white.opacity(0.04) : Color.clear))
                )
        )
        .contentShape(Rectangle())
        .onHover { hovered = $0 }
        .onTapGesture {
            if isSelecting {
                onToggleSelect?()
            } else {
                onPlay()
            }
        }
        .contextMenu {
            Button("播放") { onPlay() }
            Button(music.isFavorite(song) ? "取消喜欢" : "喜欢") { music.toggleFavorite(song) }
            Button("添加到歌单…") { music.requestAddToPlaylists([song]) }
            Button("下载此歌曲") { vm.requestDownload([song]) }
            if let onRemove {
                Divider()
                Button("从歌单中移除", role: .destructive) { onRemove() }
            }
        }
        .help("\(song.songName) - \(song.singers)")
    }
}

// MARK: - Sheets

struct PlaylistCreateSheet: View {
    @EnvironmentObject private var music: MusicStore
    @Environment(\.dismiss) private var dismiss
    @FocusState private var nameFocused: Bool

    @State private var name = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 5) {
                Text("新建歌单")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(VTheme.textPrimary)
                Text("创建后可在搜索结果、播放页或「歌单」中把歌曲加入歌单")
                    .font(.system(size: 11.5))
                    .foregroundStyle(VTheme.textTertiary)
            }

            TextField("歌单名称", text: $name)
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .foregroundStyle(VTheme.textPrimary)
                .padding(.horizontal, 12)
                .frame(height: 38)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(VTheme.surfaceRaised))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(VTheme.stroke, lineWidth: 1))
                .focused($nameFocused)
                .onSubmit { create() }

            HStack {
                Spacer()
                Button("取消") { dismiss() }
                    .buttonStyle(AccentButtonStyle(prominent: false))
                Button("创建") { create() }
                    .buttonStyle(AccentButtonStyle())
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .opacity(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? 0.5 : 1)
            }
        }
        .padding(22)
        .frame(width: 400)
        .background(VTheme.background)
        .preferredColorScheme(.dark)
        .onAppear { nameFocused = true }
    }

    private func create() {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        music.createPlaylist(name: trimmed)
        dismiss()
    }
}

struct PlaylistRenameSheet: View {
    let playlistID: UUID
    let initialName: String

    @EnvironmentObject private var music: MusicStore
    @Environment(\.dismiss) private var dismiss
    @FocusState private var nameFocused: Bool

    @State private var name = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 5) {
                Text("重命名歌单")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(VTheme.textPrimary)
                Text("歌单中的歌曲与喜欢不受影响")
                    .font(.system(size: 11.5))
                    .foregroundStyle(VTheme.textTertiary)
            }

            TextField("歌单名称", text: $name)
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .foregroundStyle(VTheme.textPrimary)
                .padding(.horizontal, 12)
                .frame(height: 38)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(VTheme.surfaceRaised))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(VTheme.stroke, lineWidth: 1))
                .focused($nameFocused)
                .onSubmit { save() }

            HStack {
                Spacer()
                Button("取消") { dismiss() }
                    .buttonStyle(AccentButtonStyle(prominent: false))
                Button("保存") { save() }
                    .buttonStyle(AccentButtonStyle())
                    .disabled(trimmedName.isEmpty)
                    .opacity(trimmedName.isEmpty ? 0.5 : 1)
            }
        }
        .padding(22)
        .frame(width: 400)
        .background(VTheme.background)
        .preferredColorScheme(.dark)
        .onAppear {
            name = initialName
            nameFocused = true
        }
    }

    private var trimmedName: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func save() {
        guard !trimmedName.isEmpty else { return }
        music.renamePlaylist(id: playlistID, to: trimmedName)
        dismiss()
    }
}

struct PlaylistImportSheet: View {
    @EnvironmentObject private var music: MusicStore
    @EnvironmentObject private var vm: AppViewModel
    @EnvironmentObject private var tasks: PlaylistTaskCenter
    @Environment(\.dismiss) private var dismiss

    @State private var link = ""
    @State private var name = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 5) {
                Text("导入歌单")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(VTheme.textPrimary)
                Text("粘贴酷我 / 酷狗 / 网易云 / 汽水歌单链接直接解析（支持汽水分享短链）；QQ 歌单会使用设置中启用的音乐源逐首匹配")
                    .font(.system(size: 11.5))
                    .foregroundStyle(VTheme.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("歌单链接")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(VTheme.textSecondary)
                TextField("粘贴歌单分享链接…", text: $link)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12.5))
                    .foregroundStyle(VTheme.textPrimary)
                    .padding(.horizontal, 12)
                    .frame(height: 38)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(VTheme.surfaceRaised))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(VTheme.stroke, lineWidth: 1))
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("歌单名称（可选）")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(VTheme.textSecondary)
                TextField("留空则使用默认名称", text: $name)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12.5))
                    .foregroundStyle(VTheme.textPrimary)
                    .padding(.horizontal, 12)
                    .frame(height: 38)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(VTheme.surfaceRaised))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(VTheme.stroke, lineWidth: 1))
            }

            if isQQLink {
                HStack(spacing: 6) {
                    Image(systemName: "info.circle")
                        .font(.system(size: 10.5))
                    Text("QQ 歌单将使用当前启用的 \(vm.orderedSources.count) 个音乐源匹配，可在「设置 → 音源」调整")
                        .font(.system(size: 10.5))
                }
                .foregroundStyle(VTheme.textTertiary)
            }

            HStack(alignment: .top, spacing: 6) {
                Image(systemName: "clock.arrow.circlepath")
                    .font(.system(size: 10.5))
                Text("导入会在后台进行，可随时收起右下角任务面板继续浏览，完成后自动加入「我的歌单」。")
                    .font(.system(size: 10.5))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .foregroundStyle(VTheme.textTertiary)

            Spacer(minLength: 0)

            HStack {
                Spacer()
                Button("取消") { dismiss() }
                    .buttonStyle(AccentButtonStyle(prominent: false))
                Button {
                    startImport()
                } label: {
                    Text("后台导入")
                }
                .buttonStyle(AccentButtonStyle())
                .disabled(link.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .opacity(link.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? 0.55 : 1)
            }
        }
        .padding(22)
        .frame(width: 470, height: 360)
        .background(VTheme.background)
        .preferredColorScheme(.dark)
    }

    private var isQQLink: Bool {
        QQPlaylistService.isQQPlaylistLink(link)
    }

    private func startImport() {
        let trimmedLink = link.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedLink.isEmpty else { return }
        tasks.importLink(
            link: trimmedLink,
            preferredName: name.trimmingCharacters(in: .whitespacesAndNewlines),
            sources: vm.orderedSources,
            music: music
        )
        dismiss()
    }
}

struct AddToPlaylistSheet: View {
    let request: AddToPlaylistRequest

    @EnvironmentObject private var music: MusicStore
    @Environment(\.dismiss) private var dismiss

    @State private var newName = ""

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("添加到歌单")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(VTheme.textPrimary)
                    Text(request.songs.count == 1
                         ? request.songs[0].songName
                         : "\(request.songs.count) 首歌曲 · \(request.songs[0].songName) 等")
                        .font(.system(size: 11))
                        .foregroundStyle(VTheme.textTertiary)
                        .lineLimit(1)
                }
                Spacer()
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(VTheme.textSecondary)
                        .frame(width: 28, height: 28)
                        .background(Circle().fill(Color.white.opacity(0.07)))
                }
                .buttonStyle(.plain)
            }
            .padding(18)

            Rectangle().fill(VTheme.stroke).frame(height: 1)

            if music.playlists.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "music.note.list")
                        .font(.system(size: 24, weight: .light))
                        .foregroundStyle(VTheme.textTertiary)
                    Text("还没有歌单")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(VTheme.textSecondary)
                    Text("在下方输入名称，新建一个歌单并直接加入")
                        .font(.system(size: 11))
                        .foregroundStyle(VTheme.textTertiary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 4) {
                        ForEach(music.playlists) { playlist in
                            playlistRow(playlist)
                        }
                    }
                    .padding(10)
                }
            }

            Rectangle().fill(VTheme.stroke).frame(height: 1)

            HStack(spacing: 8) {
                TextField("新建歌单名称…", text: $newName)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
                    .foregroundStyle(VTheme.textPrimary)
                    .padding(.horizontal, 11)
                    .frame(height: 32)
                    .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(VTheme.surfaceRaised))
                    .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).stroke(VTheme.stroke, lineWidth: 1))
                    .onSubmit { createAndAdd() }
                Button("新建并加入") { createAndAdd() }
                    .buttonStyle(AccentButtonStyle())
                    .disabled(newName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .opacity(newName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? 0.5 : 1)
            }
            .padding(14)
        }
        .frame(width: 430, height: 500)
        .background(VTheme.background)
        .preferredColorScheme(.dark)
    }

    private func playlistRow(_ playlist: UserPlaylist) -> some View {
        let contained = isContained(playlist)
        return Button {
            music.add(request.songs, to: playlist.id)
        } label: {
            HStack(spacing: 11) {
                ZStack {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(VTheme.accentSoft)
                        .frame(width: 36, height: 36)
                    Image(systemName: "music.note.list")
                        .font(.system(size: 14))
                        .foregroundStyle(VTheme.accent)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(playlist.name)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(VTheme.textPrimary)
                        .lineLimit(1)
                    Text(contained ? "已包含所选歌曲" : "\(playlist.songs.count) 首歌曲")
                        .font(.system(size: 10.5))
                        .foregroundStyle(contained ? VTheme.accent : VTheme.textTertiary)
                }
                Spacer()
                Image(systemName: contained ? "checkmark.circle.fill" : "plus.circle")
                    .font(.system(size: 15))
                    .foregroundStyle(contained ? VTheme.accent : VTheme.textTertiary)
            }
            .padding(.horizontal, 10)
            .frame(height: 50)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(contained ? VTheme.accentSoft.opacity(0.35) : Color.white.opacity(0.03))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(contained)
    }

    private func isContained(_ playlist: UserPlaylist) -> Bool {
        let keys = Set(playlist.songs.map(MusicStore.key(for:)))
        return request.songs.allSatisfy { keys.contains(MusicStore.key(for: $0)) }
    }

    private func createAndAdd() {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        music.createPlaylist(name: trimmed, songs: request.songs)
        newName = ""
    }
}