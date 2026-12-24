import SwiftUI
import MusicCore

struct AddSongMenu: View {
    private let item: PlaybackItem
    private let song: Song?
    private let player: PlayerService
    private let music: MusicStore
    private let vm: AppViewModel
    private let iconSize: CGFloat
    private let chrome: Bool

    init(
        song: Song,
        player: PlayerService,
        music: MusicStore,
        vm: AppViewModel,
        iconSize: CGFloat = 14,
        chrome: Bool = false
    ) {
        item = .remote(song)
        self.song = song
        self.player = player
        self.music = music
        self.vm = vm
        self.iconSize = iconSize
        self.chrome = chrome
    }

    init(
        track: LibraryTrack,
        player: PlayerService,
        music: MusicStore,
        vm: AppViewModel,
        iconSize: CGFloat = 14,
        chrome: Bool = false
    ) {
        item = .local(track)
        song = nil
        self.player = player
        self.music = music
        self.vm = vm
        self.iconSize = iconSize
        self.chrome = chrome
    }

    var body: some View {
        Menu {
            Button {
                enqueue(next: true)
            } label: {
                Label("下一曲播放", systemImage: "text.line.first.and.arrowtriangle.forward")
            }

            Button {
                enqueue(next: false)
            } label: {
                Label("添加到队列末尾", systemImage: "text.line.last.and.arrowtriangle.forward")
            }

            Divider()

            if let song {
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
            } else {
                Button("添加到歌单（本地歌曲暂不支持）") {}
                    .disabled(true)
            }
        } label: {
            Image(systemName: "plus.circle")
                .font(.system(size: iconSize, weight: .medium))
                .foregroundStyle(chrome ? Color.white.opacity(0.92) : VTheme.textTertiary)
                .frame(width: 24, height: 24)
                .background {
                    if chrome {
                        Circle().fill(Color.black.opacity(0.42))
                    }
                }
                .contentShape(Rectangle())
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("添加到播放队列或歌单")
    }

    private func enqueue(next: Bool) {
        let added = next ? player.playNext(item) : player.appendToQueue(item)
        guard added else {
            vm.showToast("「\(item.title)」已在播放队列中")
            return
        }
        vm.showToast(next ? "「\(item.title)」已设为下一曲" : "已将「\(item.title)」添加到队列末尾")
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