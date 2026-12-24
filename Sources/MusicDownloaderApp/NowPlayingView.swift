import SwiftUI
import AppKit
import MusicCore

struct NowPlayingView: View {
    @EnvironmentObject private var player: PlayerService
    @EnvironmentObject private var music: MusicStore
    @EnvironmentObject private var vm: AppViewModel
    @EnvironmentObject private var library: LibraryStore
    @State private var showLyrics = false

    var body: some View {
        if let item = player.currentItem {
            ZStack {
                backdrop(item: item)

                HStack(spacing: 0) {
                    VStack(spacing: 0) {
                        topBar(item: item)

                        GeometryReader { proxy in
                            let artSize = min(max(proxy.size.width * 0.33, 230), 380, proxy.size.height - 12)
                            HStack(alignment: .center, spacing: 52) {
                                artwork(item: item, size: artSize)
                                Group {
                                    if player.isLiveRadio {
                                        detailPanel(item: item)
                                    } else if showLyrics {
                                        LyricsPanel(item: item)
                                    } else {
                                        detailPanel(item: item)
                                    }
                                }
                                .frame(maxWidth: 560, maxHeight: .infinity)
                            }
                            .padding(.horizontal, 56)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                        }
                    }
                    .padding(.horizontal, 30)
                    .padding(.top, 20)
                    .padding(.bottom, 28)

                    if player.isQueueVisible {
                        PlaybackQueuePanel()
                            .transition(.move(edge: .trailing).combined(with: .opacity))
                    }
                }
                .animation(.easeInOut(duration: 0.22), value: player.isQueueVisible)
            }
            .onExitCommand { player.isExpanded = false }
        }
    }

    private func backdrop(item: PlaybackItem) -> some View {
        ZStack {
            AmbientBackground()
            BlurredArtworkView(
                artwork: item.artwork,
                coverURL: item.coverURL,
                opacity: 0.10,
                saturation: 0,
                maxPixel: 64,
                radius: 8
            )

            LinearGradient(
                colors: [.clear, Color.black.opacity(0.24)],
                startPoint: .top,
                endPoint: .bottom
            )
        }
        .ignoresSafeArea()
    }

    private func topBar(item: PlaybackItem) -> some View {
        HStack(spacing: 12) {
            Button {
                player.isExpanded = false
            } label: {
                Image(systemName: "chevron.down")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(VTheme.textPrimary)
                    .frame(width: 36, height: 36)
                    .background(Circle().fill(Color.white.opacity(0.09)))
            }
            .buttonStyle(.plain)
            .help("收起播放页")

            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    Text("正在播放")
                        .font(.system(size: 9.5, weight: .semibold))
                        .tracking(2.2)
                        .foregroundStyle(VTheme.textTertiary)
                    if player.isLiveRadio {
                        LiveBadge()
                    }
                }
                Text(player.radioTitle.map { "电台 · \($0)" } ?? item.sourceName)
                    .font(.system(size: 10.5))
                    .foregroundStyle(VTheme.textSecondary)
            }

            Spacer()

            if let song = item.song {
                Button {
                    music.toggleFavorite(song)
                } label: {
                    Image(systemName: music.isFavorite(song) ? "heart.fill" : "heart")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(music.isFavorite(song) ? VTheme.accent : VTheme.textSecondary)
                        .frame(width: 36, height: 36)
                        .background(
                            Circle().fill(music.isFavorite(song) ? VTheme.accentSoft : Color.white.opacity(0.07))
                        )
                }
                .buttonStyle(.plain)
                .help(music.isFavorite(song) ? "取消收藏" : "收藏此歌曲")

                if library.contains(song: song) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(VTheme.accent.opacity(0.9))
                        .frame(width: 36, height: 36)
                        .background(Circle().fill(VTheme.accentSoft))
                        .help("已下载")
                } else {
                    Button {
                        vm.requestDownload([song])
                    } label: {
                        Image(systemName: "arrow.down.circle")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(VTheme.textSecondary)
                            .frame(width: 36, height: 36)
                            .background(Circle().fill(Color.white.opacity(0.07)))
                    }
                    .buttonStyle(.plain)
                    .help("下载此歌曲")
                }

                Button {
                    music.requestAddToPlaylists([song])
                } label: {
                    Image(systemName: "text.badge.plus")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(VTheme.textSecondary)
                        .frame(width: 36, height: 36)
                        .background(Circle().fill(Color.white.opacity(0.07)))
                }
                .buttonStyle(.plain)
                .help("添加到歌单")
            }

            Button {
                player.isQueueVisible.toggle()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "list.bullet")
                        .font(.system(size: 11))
                    Text(player.isLiveRadio ? "\(player.queue.count) 个电台" : "\(player.queue.count) 首")
                        .font(.system(size: 11, weight: .medium))
                }
                .foregroundStyle(player.isQueueVisible ? VTheme.accent : VTheme.textSecondary)
                .padding(.horizontal, 12)
                .frame(height: 30)
                .background(Capsule().fill(player.isQueueVisible ? VTheme.accentSoft : Color.white.opacity(0.07)))
                .overlay(
                    Capsule().stroke(
                        player.isQueueVisible ? VTheme.accent.opacity(0.4) : VTheme.stroke,
                        lineWidth: 1
                    )
                )
            }
            .buttonStyle(.plain)
            .help(player.isQueueVisible ? "收起播放队列" : "展开播放队列")

            if !player.isLiveRadio {
                Button {
                    withAnimation(.easeInOut(duration: 0.25)) {
                        showLyrics.toggle()
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "quote.bubble")
                            .font(.system(size: 11))
                        Text("歌词")
                            .font(.system(size: 11, weight: .medium))
                    }
                    .foregroundStyle(showLyrics ? VTheme.accent : VTheme.textSecondary)
                    .padding(.horizontal, 12)
                    .frame(height: 30)
                    .background(Capsule().fill(showLyrics ? VTheme.accentSoft : Color.white.opacity(0.07)))
                    .overlay(Capsule().stroke(showLyrics ? VTheme.accent.opacity(0.4) : VTheme.stroke, lineWidth: 1))
                }
                .buttonStyle(.plain)
                .help(showLyrics ? "显示歌曲信息" : "显示歌词")
            }
        }
    }

    private func artwork(item: PlaybackItem, size: CGFloat) -> some View {
        VStack(spacing: 22) {
            CoverArtView(
                url: item.coverURL,
                image: item.artwork,
                size: size,
                radius: 26
            )
            .shadow(color: Color.black.opacity(0.55), radius: 46, y: 26)
            .shadow(color: VTheme.accent.opacity(0.16), radius: 70, y: 10)

            HStack(spacing: 10) {
                EqualizerBars(active: player.isPlaying)
                Text(item.album.isEmpty ? "单曲" : item.album)
                    .font(.system(size: 10.5))
                    .foregroundStyle(VTheme.textTertiary)
                    .lineLimit(1)
                    .frame(maxWidth: size - 60, alignment: .leading)
            }
            .frame(width: size)
        }
    }

    private func detailPanel(item: PlaybackItem) -> some View {
        VStack(alignment: .leading, spacing: 22) {
            VStack(alignment: .leading, spacing: 10) {
                Text(item.album.isEmpty ? "正在播放" : item.album)
                    .font(.system(size: 10.5, weight: .semibold))
                    .tracking(1.8)
                    .foregroundStyle(VTheme.accent)
                    .lineLimit(1)
                    .textCase(.uppercase)

                Text(item.title)
                    .font(.system(size: 36, weight: .bold, design: .rounded))
                    .foregroundStyle(VTheme.textPrimary)
                    .lineLimit(2)
                    .minimumScaleFactor(0.65)

                HStack(spacing: 9) {
                    Text(item.artist)
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(VTheme.textSecondary)
                    if !item.album.isEmpty {
                        Circle().fill(VTheme.textTertiary).frame(width: 3, height: 3)
                        Text(item.album)
                            .font(.system(size: 12))
                            .foregroundStyle(VTheme.textTertiary)
                            .lineLimit(1)
                    }
                    if item.isLive {
                        LiveBadge()
                    } else if item.song?.source == .qishui, let source = player.playbackSource {
                        PlaybackQualityBadge(isPreview: player.isPreview, source: source)
                    }
                }
            }

            if item.isLive {
                HStack(spacing: 10) {
                    LiveBadge()
                    Text("正在直播")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(VTheme.textPrimary)
                    if let station = item.liveStation, !station.qualityLabel.isEmpty {
                        Text(station.qualityLabel)
                            .font(.system(size: 10.5))
                            .foregroundStyle(VTheme.textTertiary)
                    }
                    Spacer()
                    Text("实时音频流 · 不支持进度拖动")
                        .font(.system(size: 10))
                        .foregroundStyle(VTheme.textTertiary)
                }
                .frame(height: 46)
            } else {
                VStack(spacing: 4) {
                    PlaybackWaveform()
                        .frame(height: 46)

                    HStack {
                        PlaybackTimeText(fontSize: 10.5)
                        Spacer()
                        PlaybackTimeText(showsDuration: true, fontSize: 10.5)
                    }
                }
            }

            HStack(spacing: 26) {
                if !item.isLive {
                    modeButton(icon: "shuffle", active: player.isShuffled, help: "随机播放") {
                        player.toggleShuffle()
                    }
                }

                Button {
                    player.previous()
                } label: {
                    Image(systemName: "backward.fill")
                        .font(.system(size: 19, weight: .semibold))
                        .foregroundStyle(VTheme.textPrimary)
                        .frame(width: 46, height: 46)
                        .background(Circle().fill(Color.white.opacity(0.08)))
                }
                .buttonStyle(.plain)
                .help(item.isLive ? "上一个电台" : "上一首")

                Button {
                    player.togglePlayPause()
                } label: {
                    ZStack {
                        Circle()
                            .fill(VTheme.accentGradient)
                            .frame(width: 66, height: 66)
                            .shadow(color: VTheme.accent.opacity(0.3), radius: 22, y: 8)
                        if player.isResolving {
                            ProgressView()
                                .controlSize(.small)
                                .tint(Color(hex: 0x04211E))
                        } else {
                            Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                                .font(.system(size: 24, weight: .bold))
                                .foregroundStyle(Color(hex: 0x04211E))
                                .offset(x: player.isPlaying ? 0 : 2)
                        }
                    }
                }
                .buttonStyle(.plain)
                .help(player.isPlaying ? "暂停" : "播放")

                Button {
                    player.next()
                } label: {
                    Image(systemName: "forward.fill")
                        .font(.system(size: 19, weight: .semibold))
                        .foregroundStyle(VTheme.textPrimary)
                        .frame(width: 46, height: 46)
                        .background(Circle().fill(Color.white.opacity(0.08)))
                }
                .buttonStyle(.plain)
                .help(item.isLive ? "下一个电台" : "下一首")

                if !item.isLive {
                    modeButton(icon: player.repeatMode.icon, active: player.repeatMode != .off, help: player.repeatMode.label) {
                        player.cycleRepeatMode()
                    }
                }
            }
            .frame(maxWidth: .infinity)

            HStack(spacing: 10) {
                Image(systemName: "speaker.wave.2.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(VTheme.textTertiary)
                Slider(value: $player.volume, in: 0...1)
                    .controlSize(.mini)
                    .tint(VTheme.accent)
                    .frame(width: 130)
                Spacer()
                Text(
                    item.isLive
                        ? "网络电台 · 实时直播"
                        : (player.radioTitle.map { "电台 · \($0)" } ?? (item.localURL == nil ? "在线试听 · \(item.sourceName)" : "本地音乐"))
                )
                .font(.system(size: 10))
                .foregroundStyle(VTheme.textTertiary)
            }

            if player.isLoadingLyrics, !item.isLive {
                HStack(spacing: 6) {
                    ProgressView().controlSize(.mini)
                    Text("正在加载歌词…")
                        .font(.system(size: 10))
                        .foregroundStyle(VTheme.textTertiary)
                }
            }
        }
        .frame(maxWidth: 560, alignment: .leading)
    }

    private func modeButton(icon: String, active: Bool, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(active ? VTheme.accent : VTheme.textTertiary)
                .frame(width: 34, height: 34)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(active ? VTheme.accentSoft : Color.clear)
                )
        }
        .buttonStyle(.plain)
        .help(help)
    }
}

private struct EqualizerBars: View {
    let active: Bool
    @State private var phase = false

    var body: some View {
        HStack(alignment: .bottom, spacing: 2.5) {
            ForEach(0..<4, id: \.self) { index in
                Capsule()
                    .fill(VTheme.accent.opacity(0.8))
                    .frame(width: 2.5, height: heights[index])
                    .animation(
                        active
                            ? .easeInOut(duration: 0.45 + Double(index) * 0.12)
                                .repeatForever(autoreverses: true)
                            : .default,
                        value: phase
                    )
            }
        }
        .frame(height: 12)
        .onAppear { phase = true }
        .opacity(active ? 1 : 0.35)
    }

    private var heights: [CGFloat] {
        if !active { return [4, 7, 5, 8] }
        return phase ? [11, 5, 12, 6] : [4, 10, 6, 11]
    }
}

private struct LyricsPanel: View {
    @EnvironmentObject private var player: PlayerService
    let item: PlaybackItem

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("歌词")
                    .font(.system(size: 10.5, weight: .semibold))
                    .tracking(2)
                    .foregroundStyle(VTheme.textTertiary)
                Spacer()
                if player.isLoadingLyrics {
                    ProgressView().controlSize(.mini)
                }
            }

            if player.lyrics.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "quote.bubble")
                        .font(.system(size: 24, weight: .light))
                        .foregroundStyle(VTheme.textTertiary)
                    Text(player.isLoadingLyrics ? "正在加载歌词…" : "暂无歌词")
                        .font(.system(size: 12))
                        .foregroundStyle(VTheme.textTertiary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollViewReader { proxy in
                    ScrollView(showsIndicators: false) {
                        LazyVStack(alignment: .leading, spacing: 18) {
                            ForEach(Array(player.lyrics.enumerated()), id: \.element.id) { index, line in
                                Text(line.text)
                                    .font(.system(
                                        size: index == player.currentLyricIndex ? 23 : 16,
                                        weight: index == player.currentLyricIndex ? .bold : .regular,
                                        design: .rounded
                                    ))
                                    .foregroundStyle(
                                        index == player.currentLyricIndex
                                            ? VTheme.textPrimary
                                            : VTheme.textTertiary.opacity(0.85)
                                    )
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .contentShape(Rectangle())
                                    .onTapGesture {
                                        player.seek(toSeconds: max(0, line.time - 0.05))
                                    }
                                    .id(index)
                                    .animation(.easeInOut(duration: 0.2), value: player.currentLyricIndex)
                            }
                        }
                        .padding(.vertical, 100)
                    }
                    .mask(
                        LinearGradient(
                            colors: [.clear, .black, .black, .clear],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .onChange(of: player.currentLyricIndex) { _, newValue in
                        guard let newValue else { return }
                        withAnimation(.easeInOut(duration: 0.35)) {
                            proxy.scrollTo(newValue, anchor: .center)
                        }
                    }
                    .onChange(of: player.lyrics.count) { _, _ in
                        if let index = player.currentLyricIndex {
                            proxy.scrollTo(index, anchor: .center)
                        }
                    }
                }
            }

            lyricsTransport
        }
        .frame(maxWidth: 560, maxHeight: .infinity)
    }

    private var lyricsTransport: some View {
        VStack(spacing: 5) {
            PlaybackWaveform()
                .frame(height: 30)

            HStack {
                PlaybackTimeText(fontSize: 9.5)
                    .frame(width: 36, alignment: .leading)

                Spacer()

                HStack(spacing: 16) {
                    Button {
                        player.previous()
                    } label: {
                        Image(systemName: "backward.fill")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(VTheme.textSecondary)
                            .frame(width: 26, height: 26)
                    }
                    .buttonStyle(.plain)
                    .help(player.isLiveRadio ? "上一个电台" : "上一首")

                    Button {
                        player.togglePlayPause()
                    } label: {
                        ZStack {
                            Circle()
                                .fill(VTheme.accentGradient)
                                .frame(width: 36, height: 36)
                            if player.isResolving {
                                ProgressView()
                                    .controlSize(.mini)
                                    .tint(Color(hex: 0x04211E))
                            } else {
                                Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                                    .font(.system(size: 13, weight: .bold))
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
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(VTheme.textSecondary)
                            .frame(width: 26, height: 26)
                    }
                    .buttonStyle(.plain)
                    .help(player.isLiveRadio ? "下一个电台" : "下一首")
                }

                Spacer()

                PlaybackTimeText(showsDuration: true, fontSize: 9.5)
                    .frame(width: 36, alignment: .trailing)
            }
        }
        .padding(.top, 2)
    }
}
