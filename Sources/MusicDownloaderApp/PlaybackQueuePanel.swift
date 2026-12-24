import SwiftUI
import AppKit
import MusicCore

struct PlaybackQueuePanel: View {
    @EnvironmentObject private var player: PlayerService

    var body: some View {
        VStack(spacing: 0) {
            header
            Rectangle()
                .fill(VTheme.stroke)
                .frame(height: 1)
            if player.queue.isEmpty {
                emptyState
            } else {
                queueList
            }
        }
        .frame(width: 332)
        .frame(maxHeight: .infinity)
        .background(VTheme.surface.opacity(0.95))
        .overlay(alignment: .leading) {
            Rectangle()
                .fill(VTheme.stroke)
                .frame(width: 1)
        }
        .shadow(color: .black.opacity(0.28), radius: 20, x: -8, y: 0)
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text("播放队列")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(VTheme.textPrimary)
                Text(subtitle)
                    .font(.system(size: 10.5))
                    .foregroundStyle(VTheme.textTertiary)
                    .lineLimit(1)
            }
            Spacer(minLength: 6)
            Button {
                player.isQueueVisible = false
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(VTheme.textSecondary)
                    .frame(width: 26, height: 26)
                    .background(Circle().fill(Color.white.opacity(0.07)))
            }
            .buttonStyle(.plain)
            .help("收起队列")
        }
        .padding(.horizontal, 16)
        .padding(.top, 16)
        .padding(.bottom, 12)
    }

    private var subtitle: String {
        if let radio = player.radioTitle {
            let unit = player.currentItem?.isLive == true ? "个电台" : "首"
            return "电台 · \(radio) · \(player.queue.count) \(unit)"
        }
        return "\(player.queue.count) 首歌曲 · 点击播放"
    }

    private var queueList: some View {
        ScrollViewReader { proxy in
            ScrollView(showsIndicators: false) {
                LazyVStack(spacing: 2) {
                    ForEach(Array(player.queue.enumerated()), id: \.element.id) { index, item in
                        QueueRow(
                            index: index,
                            item: item,
                            isCurrent: player.currentItem?.id == item.id,
                            isPlaying: player.isPlaying,
                            onTap: { player.jumpToQueueItem(item.id) },
                            onRemove: { player.removeFromQueue(item.id) }
                        )
                        .id(item.id)
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 8)
            }
            .onAppear { scrollToCurrent(proxy, animated: false) }
            .onChange(of: player.currentItem?.id) { _, _ in
                scrollToCurrent(proxy, animated: true)
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Image(systemName: "list.bullet")
                .font(.system(size: 26, weight: .light))
                .foregroundStyle(VTheme.textTertiary)
            Text("队列为空")
                .font(.system(size: 12))
                .foregroundStyle(VTheme.textTertiary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func scrollToCurrent(_ proxy: ScrollViewProxy, animated: Bool) {
        guard let id = player.currentItem?.id else { return }
        if animated {
            withAnimation(.easeInOut(duration: 0.3)) {
                proxy.scrollTo(id, anchor: .center)
            }
        } else {
            proxy.scrollTo(id, anchor: .center)
        }
    }
}

private struct QueueRow: View {
    @EnvironmentObject private var music: MusicStore
    @EnvironmentObject private var vm: AppViewModel
    let index: Int
    let item: PlaybackItem
    let isCurrent: Bool
    let isPlaying: Bool
    let onTap: () -> Void
    let onRemove: () -> Void

    @State private var hovering = false

    var body: some View {
        HStack(spacing: 10) {
            Text("\(index + 1)")
                .font(.system(size: 9.5, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(isCurrent ? VTheme.accent : VTheme.textTertiary)
                .frame(width: 18, alignment: .trailing)

            CoverArtView(
                url: item.coverURL,
                image: item.artwork,
                size: 38,
                radius: 8
            )

            VStack(alignment: .leading, spacing: 2) {
                Text(item.title)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(isCurrent ? VTheme.accent : VTheme.textPrimary)
                    .lineLimit(1)
                HStack(spacing: 4) {
                    if item.localURL != nil {
                        Image(systemName: "arrow.down.circle.fill")
                            .font(.system(size: 8.5))
                            .foregroundStyle(VTheme.accent.opacity(0.85))
                    }
                    Text(item.artist)
                        .lineLimit(1)
                }
                .font(.system(size: 10.5))
                .foregroundStyle(VTheme.textSecondary)
            }

            Spacer(minLength: 4)

            if isCurrent {
                Image(systemName: isPlaying ? "waveform" : "pause.fill")
                    .font(.system(size: 10.5))
                    .foregroundStyle(VTheme.accent)
                    .symbolEffect(.variableColor.iterative, isActive: isPlaying)
            }

            if item.song != nil || item.localURL != nil {
                Menu {
                    if let song = item.song {
                        Button {
                            music.toggleFavorite(song)
                        } label: {
                            Label(
                                music.isFavorite(song) ? "取消收藏" : "收藏",
                                systemImage: music.isFavorite(song) ? "heart.fill" : "heart"
                            )
                        }

                        Menu("添加到歌单") {
                            if music.playlists.isEmpty {
                                Button("暂无歌单，点击新建…") {
                                    music.requestAddToPlaylists([song])
                                }
                            } else {
                                ForEach(music.playlists) { playlist in
                                    Button(playlist.name) {
                                        add(song, to: playlist)
                                    }
                                }
                                Divider()
                                Button("新建歌单…") {
                                    music.requestAddToPlaylists([song])
                                }
                            }
                        }
                    } else if let url = item.localURL {
                        Button {
                            NSWorkspace.shared.activateFileViewerSelecting([url])
                        } label: {
                            Label("在 Finder 中显示", systemImage: "folder")
                        }
                        Divider()
                        Button("收藏（本地歌曲暂不支持）") {}
                            .disabled(true)
                        Button("添加到歌单（本地歌曲暂不支持）") {}
                            .disabled(true)
                    }
                } label: {
                    Image(systemName: "plus.circle")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(VTheme.textTertiary)
                        .frame(width: 22, height: 22)
                        .contentShape(Rectangle())
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .opacity(hovering || isCurrent ? 1 : 0.4)
                .help(item.song != nil ? "收藏或添加到歌单" : "本地歌曲选项")
            }

            Button(action: onRemove) {
                Image(systemName: "xmark")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(VTheme.textTertiary)
                    .frame(width: 22, height: 22)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .opacity(hovering || isCurrent ? 1 : 0.4)
            .help("从队列移除")
        }
        .padding(.horizontal, 8)
        .frame(height: 52)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(
                    isCurrent
                        ? VTheme.accentSoft.opacity(0.7)
                        : (hovering ? VTheme.surfaceHover : Color.clear)
                )
        )
        .contentShape(Rectangle())
        .onTapGesture(perform: onTap)
        .onHover { hovering = $0 }
        .help("播放「\(item.title)」")
    }

    private func add(_ song: Song, to playlist: UserPlaylist) {
        let key = MusicStore.key(for: song)
        guard !playlist.songs.contains(where: { MusicStore.key(for: $0) == key }) else {
            vm.showToast("「\(song.songName)」已在歌单「\(playlist.name)」中")
            return
        }
        music.add([song], to: playlist.id)
        vm.showToast("已将「\(song.songName)」添加到歌单「\(playlist.name)」")
    }
}
