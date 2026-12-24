import SwiftUI

struct MiniPlayerView: View {
    @EnvironmentObject private var player: PlayerService
    @EnvironmentObject private var music: MusicStore
    @EnvironmentObject private var vm: AppViewModel
    @EnvironmentObject private var library: LibraryStore

    var body: some View {
        if let item = player.currentItem {
            VStack(spacing: 0) {
                Rectangle()
                    .fill(VTheme.stroke)
                    .frame(height: 1)

                HStack(spacing: 16) {
                    Button {
                        player.isExpanded = true
                    } label: {
                        HStack(spacing: 11) {
                            CoverArtView(
                                url: item.coverURL,
                                image: item.artwork,
                                size: 46,
                                radius: 10
                            )
                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 6) {
                                    if player.radioTitle != nil {
                                        Text(item.isLive ? "直播" : "电台")
                                            .font(.system(size: 8, weight: .semibold))
                                            .foregroundStyle(item.isLive ? VTheme.danger : VTheme.accent)
                                            .padding(.horizontal, 5)
                                            .frame(height: 14)
                                            .background(Capsule().fill(item.isLive ? VTheme.danger.opacity(0.14) : VTheme.accentSoft))
                                    }
                                    Text(item.title)
                                        .font(.system(size: 12.5, weight: .semibold))
                                        .foregroundStyle(VTheme.textPrimary)
                                        .lineLimit(1)
                                    if item.song?.source == .qishui, let source = player.playbackSource {
                                        PlaybackQualityBadge(isPreview: player.isPreview, source: source)
                                    }
                                }
                                Text(item.artist)
                                    .font(.system(size: 11))
                                    .foregroundStyle(VTheme.textSecondary)
                                    .lineLimit(1)
                            }
                            .frame(maxWidth: 200, alignment: .leading)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("打开播放页")

                    Spacer(minLength: 8)

                    HStack(spacing: 10) {
                        if !item.isLive {
                            Button {
                                player.cycleRepeatMode()
                            } label: {
                                Image(systemName: player.repeatMode.icon)
                                    .font(.system(size: 11.5, weight: .semibold))
                                    .foregroundStyle(player.repeatMode != .off ? VTheme.accent : VTheme.textTertiary)
                                    .frame(width: 26, height: 26)
                                    .background(
                                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                                            .fill(player.repeatMode != .off ? VTheme.accentSoft : Color.clear)
                                    )
                            }
                            .buttonStyle(.plain)
                            .help("播放模式：\(player.repeatMode.label)，点击切换")
                        }

                        Button {
                            player.previous()
                        } label: {
                            Image(systemName: "backward.fill")
                                .font(.system(size: 13))
                                .foregroundStyle(VTheme.textSecondary)
                        }
                        .buttonStyle(.plain)
                        .help(item.isLive ? "上一个电台" : "上一首")

                        Button {
                            player.togglePlayPause()
                        } label: {
                            ZStack {
                                Circle()
                                    .fill(VTheme.accentGradient)
                                    .frame(width: 36, height: 36)
                                if player.isResolving {
                                    ProgressView()
                                        .controlSize(.small)
                                        .tint(Color(hex: 0x04211E))
                                } else {
                                    Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                                        .font(.system(size: 14, weight: .bold))
                                        .foregroundStyle(Color(hex: 0x04211E))
                                }
                            }
                        }
                        .buttonStyle(.plain)
                        .help(player.isPlaying ? "暂停" : "播放")

                        Button {
                            player.next()
                        } label: {
                            Image(systemName: "forward.fill")
                                .font(.system(size: 13))
                                .foregroundStyle(VTheme.textSecondary)
                        }
                        .buttonStyle(.plain)
                        .help(item.isLive ? "下一个电台" : "下一首")
                    }

                    if let song = item.song {
                        HStack(spacing: 2) {
                            miniActionButton(
                                icon: music.isFavorite(song) ? "heart.fill" : "heart",
                                tint: music.isFavorite(song) ? VTheme.accent : VTheme.textTertiary,
                                help: music.isFavorite(song) ? "取消收藏" : "收藏"
                            ) {
                                music.toggleFavorite(song)
                            }

                            if library.contains(song: song) {
                                Image(systemName: "checkmark.circle.fill")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(VTheme.accent.opacity(0.85))
                                    .frame(width: 26, height: 26)
                                    .help("已下载")
                            } else {
                                miniActionButton(icon: "arrow.down.circle", help: "下载") {
                                    vm.requestDownload([song])
                                }
                            }

                            miniActionButton(icon: "text.badge.plus", help: "添加到歌单") {
                                music.requestAddToPlaylists([song])
                            }
                        }
                    }

                    Spacer(minLength: 8)

                    if item.isLive {
                        HStack(spacing: 8) {
                            LiveBadge()
                            if let station = item.liveStation, !station.qualityLabel.isEmpty {
                                Text(station.qualityLabel)
                                    .font(.system(size: 10))
                                    .foregroundStyle(VTheme.textTertiary)
                                    .lineLimit(1)
                            }
                        }
                        .frame(maxWidth: 320)
                    } else {
                        HStack(spacing: 9) {
                            PlaybackTimeText(fontSize: 10)
                                .frame(width: 34, alignment: .trailing)
                            PlaybackWaveform()
                                .frame(width: 210, height: 26)
                            PlaybackTimeText(showsDuration: true, fontSize: 10)
                                .frame(width: 34, alignment: .leading)
                        }
                        .frame(maxWidth: 320)
                    }

                    Spacer(minLength: 8)

                    HStack(spacing: 7) {
                        Image(systemName: "speaker.wave.2.fill")
                            .font(.system(size: 10))
                            .foregroundStyle(VTheme.textTertiary)
                        Slider(value: $player.volume, in: 0...1)
                            .controlSize(.mini)
                            .tint(VTheme.accent)
                            .frame(width: 74)
                    }

                    HStack(spacing: 8) {
                        Button {
                            player.isQueueVisible.toggle()
                        } label: {
                            Image(systemName: "list.bullet")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(player.isQueueVisible ? VTheme.accent : VTheme.textSecondary)
                                .frame(width: 30, height: 30)
                                .background(
                                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                                        .fill(player.isQueueVisible ? VTheme.accentSoft : VTheme.surfaceRaised)
                                )
                        }
                        .buttonStyle(.plain)
                        .help(player.isQueueVisible ? "收起播放队列" : "播放队列")

                        Button {
                            player.isExpanded = true
                        } label: {
                            Image(systemName: "chevron.up")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(VTheme.textSecondary)
                                .frame(width: 30, height: 30)
                                .background(
                                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                                        .fill(VTheme.surfaceRaised)
                                )
                        }
                        .buttonStyle(.plain)
                        .help("展开播放页")
                    }
                }
                .padding(.horizontal, 18)
                .frame(height: 74)
            }
            .background(VTheme.surface.opacity(0.94))
            .overlay(alignment: .top) {
                LinearGradient(
                    colors: [VTheme.accent.opacity(0.14), .clear],
                    startPoint: .leading,
                    endPoint: .trailing
                )
                .frame(height: 1)
            }
        }
    }

    private func miniActionButton(
        icon: String,
        tint: Color = VTheme.textTertiary,
        help: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 26, height: 26)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
    }
}
