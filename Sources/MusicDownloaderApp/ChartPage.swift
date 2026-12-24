import SwiftUI
import MusicCore

struct ChartPage: View {
    @EnvironmentObject private var player: PlayerService
    @EnvironmentObject private var vm: AppViewModel
    @ObservedObject var store: RadioStore

    @State private var songsByChart: [String: [Song]] = [:]
    @State private var loadingCharts: Set<String> = []
    @State private var loadedCharts: Set<String> = []
    @State private var chartErrors: [String: String] = [:]
    @State private var selectedCharts: [String: String] = [:]

    private let previewLimit = 10
    private let rowHeight: CGFloat = 38
    private let chartColumns = [GridItem(.adaptive(minimum: 430), spacing: 14)]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                header
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text("全部榜单")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(VTheme.textPrimary)
                    Text("\(groups.count) 个平台 · \(ChartStation.all.count) 个榜单 · 每个榜单展示前 \(previewLimit) 首")
                        .font(.system(size: 10.5))
                        .foregroundStyle(VTheme.textTertiary)
                    Spacer()
                }
                LazyVGrid(columns: chartColumns, spacing: 14) {
                    ForEach(groups) { group in
                        groupCard(group)
                    }
                }
                Text("榜单歌曲按当前排名展示，点击任意歌曲即从该榜单队列开始播放；同一平台卡片内可切换榜单类型，右上角刷新只会重新抓取当前选中的榜单。")
                    .font(.system(size: 10.5))
                    .foregroundStyle(VTheme.textTertiary)
                    .padding(.top, 2)
            }
            .padding(.horizontal, 26)
            .padding(.top, 22)
            .padding(.bottom, 26)
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .alert(
            "榜单提示",
            isPresented: Binding(
                get: { store.errorMessage != nil },
                set: { if !$0 { store.errorMessage = nil } }
            )
        ) {
            Button("好", role: .cancel) {}
        } message: {
            Text(store.errorMessage ?? "")
        }
    }

    private var groups: [ChartGroup] {
        ChartPlatform.allCases.compactMap { platform in
            let charts = ChartStation.all.filter { $0.platform == platform }
            return charts.isEmpty ? nil : ChartGroup(platform: platform, charts: charts)
        }
    }

    private func currentChart(in group: ChartGroup) -> ChartStation {
        if let id = selectedCharts[group.id],
           let chart = group.charts.first(where: { $0.id == id }) {
            return chart
        }
        return group.charts[0]
    }

    private func groupCard(_ group: ChartGroup) -> some View {
        let chart = currentChart(in: group)
        let songs = songsByChart[chart.id] ?? []
        return ChartGroupCard(
            group: group,
            chart: chart,
            songs: songs,
            isLoading: loadingCharts.contains(chart.id),
            isStarting: store.isLoading("chart:\(chart.id)"),
            error: chartErrors[chart.id],
            isActive: player.radioTitle == chart.title,
            isPlaying: player.isPlaying,
            previewLimit: previewLimit,
            rowHeight: rowHeight,
            onSelect: { selectedCharts[group.id] = $0.id },
            onLoad: { await load(chart) },
            onRefresh: { await load(chart, force: true) },
            onPlay: { start(chart) },
            onPlaySong: { index in
                guard songs.indices.contains(index) else { return }
                player.setQueue(songs, startAt: index)
            }
        )
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 5) {
                Text("排行榜")
                    .font(.system(size: 30, weight: .bold, design: .rounded))
                    .foregroundStyle(VTheme.textPrimary)
                Text("各平台榜单前列歌曲 · 同平台内切换榜单类型")
                    .font(.system(size: 12.5))
                    .foregroundStyle(VTheme.textSecondary)
            }
            Spacer()
            if player.radioTitle != nil {
                Button {
                    player.stopRadio()
                } label: {
                    Label("退出电台", systemImage: "stop.circle")
                }
                .buttonStyle(AccentButtonStyle(prominent: false))
            }
            Button {
                let chart = ChartStation.all.randomElement() ?? ChartStation.all[0]
                store.play(chart, player: player, sources: vm.orderedSources)
            } label: {
                HStack(spacing: 7) {
                    Image(systemName: "shuffle")
                    Text("随机榜单")
                }
            }
            .buttonStyle(AccentButtonStyle())
        }
    }

    private func start(_ chart: ChartStation) {
        if player.radioTitle == chart.title {
            player.togglePlayPause()
        } else {
            store.play(chart, player: player, sources: vm.orderedSources)
        }
    }

    @MainActor
    private func load(_ chart: ChartStation, force: Bool = false) async {
        guard !loadingCharts.contains(chart.id) else { return }
        if !force, loadedCharts.contains(chart.id) { return }
        loadingCharts.insert(chart.id)
        chartErrors[chart.id] = nil
        do {
            let songs = try await RadioService.chartSongs(
                chart,
                page: 1,
                limit: previewLimit,
                sources: vm.orderedSources,
                shuffle: false,
                forceRefresh: force
            )
            songsByChart[chart.id] = songs
            loadedCharts.insert(chart.id)
        } catch {
            chartErrors[chart.id] = error.localizedDescription
        }
        loadingCharts.remove(chart.id)
    }
}

private struct ChartGroup: Identifiable {
    let platform: ChartPlatform
    let charts: [ChartStation]

    var id: String { platform.rawValue }
}

private enum ChartPlatform: String, CaseIterable {
    case kuwo
    case kugou
    case netease
    case qq
    case apple
    case spotify
    case qishui
    case audius

    var title: String {
        switch self {
        case .kuwo: return "酷我音乐"
        case .kugou: return "酷狗音乐"
        case .netease: return "网易云音乐"
        case .qq: return "QQ 音乐"
        case .apple: return "Apple Music"
        case .spotify: return "Spotify"
        case .qishui: return "汽水音乐"
        case .audius: return "Audius"
        }
    }

    var accent: Color {
        switch self {
        case .kuwo: return Color(hex: 0xFF7A45)
        case .kugou: return Color(hex: 0x4A9EFF)
        case .netease: return Color(hex: 0xF4485C)
        case .qq: return Color(hex: 0x2ECC8F)
        case .apple: return Color(hex: 0xE45C9E)
        case .spotify: return Color(hex: 0x1DB954)
        case .qishui: return Color(hex: 0x22C3D6)
        case .audius: return Color(hex: 0x9B6CFF)
        }
    }

    var symbol: String {
        switch self {
        case .kuwo: return "flame.fill"
        case .kugou: return "crown.fill"
        case .netease: return "cloud.fill"
        case .qq: return "chart.bar.fill"
        case .apple: return "apple.logo"
        case .spotify: return "music.note.list"
        case .qishui: return "drop.fill"
        case .audius: return "waveform.circle.fill"
        }
    }
}

private extension ChartStation {
    var platform: ChartPlatform {
        switch origin {
        case .kuwoBang: return .kuwo
        case .kugouRank: return .kugou
        case .neteasePlaylist: return .netease
        case .qqTopList: return .qq
        case .appleMusic: return .apple
        case .spotify: return .spotify
        case .qishuiChart: return .qishui
        case .audiusTrending: return .audius
        }
    }

    var kindLabel: String {
        switch origin {
        case .kuwoBang(let id):
            return id == 16 ? "新歌" : (id == 17 ? "飙升" : "热歌")
        case .kugouRank:
            return "TOP500"
        case .neteasePlaylist(let id):
            return id == "19723756" ? "飙升" : "热歌"
        case .qqTopList(let id):
            return id == 27 ? "新歌" : (id == 62 ? "飙升" : "热歌")
        case .appleMusic:
            return "美区"
        case .spotify(let id):
            switch id {
            case "37i9dQZEVXbMDoHDwVN2tF": return "全球"
            case "37i9dQZEVXbLRQDuF5jeBp": return "美国"
            case "37i9dQZEVXbLnolsZ8PSNw": return "英国"
            case "37i9dQZEVXbKXQ4mDTEBXq": return "日本"
            default: return "热歌"
            }
        case .qishuiChart(let id):
            switch id {
            case "7060812597884869927": return "新歌"
            case "7061475546400005410": return "欧美"
            default: return "热歌"
            }
        case .audiusTrending:
            return "趋势"
        }
    }
}

private struct ChartGroupCard: View {
    let group: ChartGroup
    let chart: ChartStation
    let songs: [Song]
    let isLoading: Bool
    let isStarting: Bool
    let error: String?
    let isActive: Bool
    let isPlaying: Bool
    let previewLimit: Int
    let rowHeight: CGFloat
    let onSelect: (ChartStation) -> Void
    let onLoad: () async -> Void
    let onRefresh: () async -> Void
    let onPlay: () -> Void
    let onPlaySong: (Int) -> Void

    private var accent: Color { group.platform.accent }
    private var contentHeight: CGFloat { CGFloat(previewLimit) * rowHeight + 10 }

    var body: some View {
        VStack(spacing: 0) {
            header
            tabBar
            Rectangle()
                .fill(accent.opacity(0.16))
                .frame(height: 1)
                .padding(.horizontal, 12)
            content
                .frame(height: contentHeight, alignment: .top)
        }
        .background(
            ZStack {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(VTheme.surface.opacity(0.86))
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [
                                accent.opacity(isActive ? 0.22 : 0.10),
                                .clear,
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
            }
        )
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(alignment: .leading) {
            Capsule()
                .fill(
                    LinearGradient(
                        colors: [accent, accent.opacity(0.25)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .frame(width: 3)
                .padding(.vertical, 14)
        }
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(
                    isActive ? accent.opacity(0.55) : accent.opacity(0.18),
                    lineWidth: 1
                )
        )
        .task(id: chart.id) { await onLoad() }
    }

    private var header: some View {
        HStack(spacing: 11) {
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(
                        isActive
                            ? AnyShapeStyle(LinearGradient(
                                colors: [accent, accent.opacity(0.65)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ))
                            : AnyShapeStyle(accent.opacity(0.16))
                    )
                    .frame(width: 38, height: 38)
                Image(systemName: isActive ? "waveform" : group.platform.symbol)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(isActive ? Color(hex: 0x04211E) : accent)
                    .symbolEffect(.variableColor.iterative, isActive: isActive && isPlaying)
            }

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(group.platform.title)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(VTheme.textPrimary)
                        .lineLimit(1)
                    Text("\(group.charts.count) 个榜单")
                        .font(.system(size: 8.5, weight: .semibold))
                        .foregroundStyle(accent)
                        .padding(.horizontal, 5)
                        .frame(height: 15)
                        .background(Capsule().fill(accent.opacity(0.14)))
                    if isActive {
                        Text("播放中")
                            .font(.system(size: 8.5, weight: .semibold))
                            .foregroundStyle(VTheme.accent)
                            .padding(.horizontal, 6)
                            .frame(height: 15)
                            .background(Capsule().fill(VTheme.accentSoft))
                    }
                }
                Text(chart.subtitle)
                    .font(.system(size: 10.5))
                    .foregroundStyle(VTheme.textSecondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 6)

            Button(action: onPlay) {
                ZStack {
                    Circle()
                        .fill(isActive ? accent.opacity(0.22) : accent.opacity(0.12))
                        .frame(width: 30, height: 30)
                    if isStarting {
                        ProgressView()
                            .controlSize(.mini)
                            .tint(accent)
                    } else {
                        Image(systemName: isActive && isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(isActive ? accent : accent.opacity(0.9))
                    }
                }
            }
            .buttonStyle(.plain)
            .help(isActive ? "暂停 / 继续「\(chart.title)」" : "从「\(chart.title)」开始播放")

            Button {
                Task { await onRefresh() }
            } label: {
                ZStack {
                    Circle()
                        .fill(Color.white.opacity(0.06))
                        .frame(width: 30, height: 30)
                    if isLoading {
                        ProgressView()
                            .controlSize(.mini)
                            .tint(VTheme.textSecondary)
                    } else {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(VTheme.textSecondary)
                    }
                }
            }
            .buttonStyle(.plain)
            .disabled(isLoading)
            .help("刷新「\(chart.title)」")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
    }

    private var tabBar: some View {
        HStack(spacing: 6) {
            ForEach(group.charts) { item in
                let isSelected = item.id == chart.id
                Button {
                    onSelect(item)
                } label: {
                    Text(item.kindLabel)
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(isSelected ? accent : VTheme.textSecondary)
                        .padding(.horizontal, 10)
                        .frame(height: 22)
                        .background(
                            Capsule()
                                .fill(isSelected ? accent.opacity(0.16) : Color.white.opacity(0.05))
                        )
                        .overlay(
                            Capsule()
                                .stroke(isSelected ? accent.opacity(0.34) : Color.clear, lineWidth: 1)
                        )
                }
                .buttonStyle(.plain)
                .help(item.title)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.bottom, 9)
    }

    @ViewBuilder
    private var content: some View {
        if let error, songs.isEmpty {
            VStack(spacing: 8) {
                Text("榜单加载失败：\(error)")
                    .font(.system(size: 10.5))
                    .foregroundStyle(VTheme.textTertiary)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                Button("重试") {
                    Task { await onRefresh() }
                }
                .buttonStyle(AccentButtonStyle(prominent: false))
                .controlSize(.small)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if songs.isEmpty {
            VStack(spacing: 8) {
                ProgressView()
                    .controlSize(.small)
                    .tint(VTheme.accent)
                Text("正在加载榜单…")
                    .font(.system(size: 10.5))
                    .foregroundStyle(VTheme.textTertiary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            VStack(spacing: 0) {
                ForEach(Array(songs.prefix(previewLimit).enumerated()), id: \.element.id) { index, song in
                    ChartSongRow(rank: index + 1, song: song, accent: accent, height: rowHeight) {
                        onPlaySong(index)
                    }
                }
            }
            .padding(.vertical, 5)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
    }
}

private struct ChartSongRow: View {
    @EnvironmentObject private var player: PlayerService
    @EnvironmentObject private var music: MusicStore
    @EnvironmentObject private var vm: AppViewModel

    let rank: Int
    let song: Song
    let accent: Color
    let height: CGFloat
    let action: () -> Void

    @State private var hovering = false

    private var rankColor: Color {
        switch rank {
        case 1: return Color(hex: 0xF6C453)
        case 2: return Color(hex: 0xCBD5E1)
        case 3: return Color(hex: 0xD08A5A)
        default: return VTheme.textTertiary
        }
    }

    var body: some View {
        HStack(spacing: 9) {
            Text(String(format: "%02d", rank))
                .font(.system(size: rank <= 3 ? 10 : 9.5, weight: rank <= 3 ? .bold : .semibold))
                .monospacedDigit()
                .foregroundStyle(rankColor)
                .frame(width: 18, alignment: .trailing)

            VStack(alignment: .leading, spacing: 1) {
                Text(song.songName)
                    .font(.system(size: 12, weight: rank == 1 ? .semibold : .medium))
                    .foregroundStyle(VTheme.textPrimary)
                    .lineLimit(1)
                Text(song.singers)
                    .font(.system(size: 10))
                    .foregroundStyle(VTheme.textSecondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 6)

            Text(song.displayDuration)
                .font(.system(size: 9.5))
                .monospacedDigit()
                .foregroundStyle(VTheme.textTertiary)

            AddSongMenu(song: song, player: player, music: music, vm: vm, iconSize: 12)

            Image(systemName: hovering ? "play.circle.fill" : "play.circle")
                .font(.system(size: 13))
                .foregroundStyle(hovering ? accent : Color.white.opacity(0.22))
                .frame(width: 16)
        }
        .padding(.horizontal, 14)
        .frame(height: height)
        .background(
            Rectangle()
                .fill(hovering ? VTheme.surfaceHover : (rank == 1 ? accent.opacity(0.05) : Color.clear))
        )
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture(perform: action)
        .help("播放「\(song.songName)」")
    }
}