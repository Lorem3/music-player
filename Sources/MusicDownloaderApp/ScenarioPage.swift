import SwiftUI

struct ScenarioPage: View {
    @EnvironmentObject private var player: PlayerService
    @ObservedObject var store: RadioStore

    @State private var selectedScene: ScenarioStation?

    private let sceneColumns = [GridItem(.adaptive(minimum: 176, maximum: 232), spacing: 10)]
    private let sidebarColumns = Array(repeating: GridItem(.flexible(), spacing: 4), count: 3)
    private let sidebarWidth: CGFloat = 244

    var body: some View {
        VStack(spacing: 14) {
            header
            if let scene = selectedScene {
                detailLayout(scene)
            } else {
                gridContent
            }
        }
        .padding(.horizontal, 26)
        .padding(.top, 22)
        .padding(.bottom, 26)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .alert(
            "情景提示",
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

    private var header: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 5) {
                Text("情景电台")
                    .font(.system(size: 30, weight: .bold, design: .rounded))
                    .foregroundStyle(VTheme.textPrimary)
                Text("按场景挑选歌曲 · 播放中自动补充队列")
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
                let station = ScenarioStation.random()
                selectedScene = station
                store.play(station, player: player)
            } label: {
                HStack(spacing: 7) {
                    Image(systemName: "shuffle")
                    Text("随机情景")
                }
            }
            .buttonStyle(AccentButtonStyle())
        }
    }

    // MARK: - Card grid

    private var gridContent: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text("全部情景")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(VTheme.textPrimary)
                    Text("\(ScenarioStation.all.count) 个场景 · 每个场景持续续播")
                        .font(.system(size: 10.5))
                        .foregroundStyle(VTheme.textTertiary)
                    Spacer()
                    HStack(spacing: 4) {
                        Image(systemName: "flame.fill")
                            .font(.system(size: 8, weight: .bold))
                        Text("热门推荐")
                            .font(.system(size: 9.5, weight: .medium))
                    }
                    .foregroundStyle(VTheme.accent.opacity(0.9))
                }
                LazyVGrid(columns: sceneColumns, spacing: 6) {
                    ForEach(ScenarioStation.all) { station in
                        ScenarioListItem(
                            station: station,
                            isActive: player.radioTitle == station.title,
                            isPlaying: player.isPlaying,
                            isLoading: store.isLoading("scene:\(station.id)"),
                            isFeatured: ScenarioStation.featuredIDs.contains(station.id)
                        ) {
                            select(station)
                        }
                    }
                }
                Text("情景电台会按场景关键词跨平台检索，并在队列快播完时自动补充歌曲；解析失败的曲目会静默跳过。")
                    .font(.system(size: 10.5))
                    .foregroundStyle(VTheme.textTertiary)
                    .padding(.top, 2)
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
    }

    // MARK: - Detail

    private func detailLayout(_ scene: ScenarioStation) -> some View {
        HStack(alignment: .top, spacing: 14) {
            sceneSidebar
            sceneDetail(scene)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var sceneSidebar: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Button {
                    selectedScene = nil
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 9, weight: .bold))
                        Text("全部情景")
                            .font(.system(size: 11.5, weight: .medium))
                    }
                    .foregroundStyle(VTheme.textSecondary)
                }
                .buttonStyle(.plain)
                .help("返回情景总览")

                Spacer()

                Text("\(ScenarioStation.all.count)")
                    .font(.system(size: 9.5))
                    .foregroundStyle(VTheme.textTertiary)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)

            Rectangle().fill(VTheme.stroke).frame(height: 1)

            ScrollView {
                LazyVGrid(columns: sidebarColumns, spacing: 4) {
                    ForEach(ScenarioStation.all) { station in
                        ScenarioSidebarCell(
                            station: station,
                            isSelected: selectedScene?.id == station.id,
                            isActive: player.radioTitle == station.title,
                            isPlaying: player.isPlaying,
                            isLoading: store.isLoading("scene:\(station.id)")
                        ) {
                            select(station)
                        }
                    }
                }
                .padding(6)
            }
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


    private func sceneDetail(_ station: ScenarioStation) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 14) {
                sceneTile(station, size: 92, iconSize: 40, corner: 16)

                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 7) {
                        statusPill(station)
                        if stationIsActive(station) && player.isRefillingRadio {
                            Text("自动补歌中")
                                .font(.system(size: 9, weight: .medium))
                                .foregroundStyle(VTheme.textTertiary)
                        }
                    }

                    Text(station.title)
                        .font(.system(size: 22, weight: .bold, design: .rounded))
                        .foregroundStyle(VTheme.textPrimary)
                    Text(station.subtitle)
                        .font(.system(size: 11))
                        .foregroundStyle(VTheme.textSecondary)

                    actionBar(station)
                        .padding(.top, 3)
                }

                Spacer(minLength: 0)
            }

            songPanel(station)
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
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

    private func actionBar(_ station: ScenarioStation) -> some View {
        let isActive = stationIsActive(station)
        let isLoading = store.isLoading("scene:\(station.id)")
        return HStack(spacing: 8) {
            Button {
                if isActive {
                    player.togglePlayPause()
                } else {
                    store.play(station, player: player)
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: isActive && player.isPlaying ? "pause.fill" : "play.fill")
                    Text(isActive && player.isPlaying ? "暂停" : "播放")
                }
            }
            .buttonStyle(AccentButtonStyle())

            Button {
                store.play(station, player: player)
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "arrow.triangle.2.circlepath")
                    Text("换一批")
                }
            }
            .buttonStyle(AccentButtonStyle(prominent: false))
            .disabled(isLoading)
            .opacity(isLoading ? 0.5 : 1)
            .help("按当前场景重新检索一批歌曲")
        }
    }

    private func statusPill(_ station: ScenarioStation) -> some View {
        let isLoading = store.isLoading("scene:\(station.id)")
        let isActive = stationIsActive(station)
        let text: String
        let tint: Color
        if isLoading {
            text = "正在加载"
            tint = VTheme.textTertiary
        } else if isActive {
            text = player.isPlaying ? "正在播放" : "已暂停"
            tint = VTheme.accent
        } else {
            text = "情景电台"
            tint = VTheme.textTertiary
        }
        return Text(text)
            .font(.system(size: 9, weight: .semibold))
            .foregroundStyle(tint)
            .padding(.horizontal, 7)
            .frame(height: 18)
            .background(Capsule().fill(tint.opacity(0.12)))
    }

    private func songPanel(_ station: ScenarioStation) -> some View {
        let items = stationIsActive(station) ? player.queue : []
        let isLoading = store.isLoading("scene:\(station.id)")
        let accent = Color(hex: station.colors[0])
        return VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text("歌曲列表")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(VTheme.textPrimary)
                if isLoading {
                    Text("正在按场景检索…")
                        .font(.system(size: 9.5))
                        .foregroundStyle(accent)
                } else if !items.isEmpty {
                    Text("\(items.count) 首 · 自动续播")
                        .font(.system(size: 9.5))
                        .foregroundStyle(VTheme.textTertiary)
                }
                Spacer()
                if isLoading {
                    ProgressView()
                        .controlSize(.mini)
                        .tint(accent)
                }
            }
            .padding(.horizontal, 13)
            .padding(.vertical, 10)

            Rectangle().fill(VTheme.stroke).frame(height: 1)

            if isLoading && items.isEmpty {
                loadingState("正在检索「\(station.title)」的歌曲…")
            } else if items.isEmpty {
                emptyState(station)
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                            ScenarioSongRow(
                                index: index + 1,
                                item: item,
                                accent: accent,
                                isCurrent: player.currentItem?.id == item.id,
                                isPlaying: player.isPlaying
                            ) {
                                if player.currentItem?.id == item.id {
                                    player.togglePlayPause()
                                } else {
                                    player.play(at: index)
                                }
                            }
                        }
                    }
                    .padding(.vertical, 6)
                }
            }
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

    private func loadingState(_ text: String) -> some View {
        VStack(spacing: 10) {
            ProgressView()
                .controlSize(.small)
                .tint(VTheme.accent)
            Text(text)
                .font(.system(size: 11))
                .foregroundStyle(VTheme.textTertiary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func emptyState(_ station: ScenarioStation) -> some View {
        VStack(spacing: 10) {
            Image(systemName: station.symbol)
                .font(.system(size: 24, weight: .light))
                .foregroundStyle(VTheme.textTertiary)
            Text("「\(station.title)」还没有加载歌曲")
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(VTheme.textSecondary)
            Button("开始播放") {
                store.play(station, player: player)
            }
            .buttonStyle(AccentButtonStyle(prominent: false))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func stationIsActive(_ station: ScenarioStation) -> Bool {
        player.radioTitle == station.title
    }

    private func select(_ station: ScenarioStation) {
        selectedScene = station
        if !stationIsActive(station) {
            store.play(station, player: player)
        }
    }

    private func sceneTile(_ station: ScenarioStation, size: CGFloat, iconSize: CGFloat, corner: CGFloat) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: corner, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: station.colors.map { Color(hex: $0) },
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
            Image(systemName: station.symbol)
                .font(.system(size: iconSize, weight: .semibold))
                .foregroundStyle(Color.white.opacity(0.92))
        }
        .frame(width: size, height: size)
        .overlay(
            RoundedRectangle(cornerRadius: corner, style: .continuous)
                .stroke(Color.white.opacity(0.16), lineWidth: 1)
        )
    }
}

private struct ScenarioSongRow: View {
    @EnvironmentObject private var player: PlayerService
    @EnvironmentObject private var music: MusicStore
    @EnvironmentObject private var vm: AppViewModel

    let index: Int
    let item: PlaybackItem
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
                Text(item.title)
                    .font(.system(size: 12.5, weight: isCurrent ? .semibold : .medium))
                    .foregroundStyle(isCurrent ? accent : VTheme.textPrimary)
                    .lineLimit(1)
                Text(item.artist)
                    .font(.system(size: 10))
                    .foregroundStyle(VTheme.textSecondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            Text(item.sourceName)
                .font(.system(size: 9, weight: .medium))
                .foregroundStyle(VTheme.textTertiary)
                .padding(.horizontal, 6)
                .frame(height: 16)
                .background(Capsule().fill(Color.white.opacity(0.05)))

            Text(item.durationHint.map { formatTime($0) } ?? "--:--")
                .font(.system(size: 9.5))
                .monospacedDigit()
                .foregroundStyle(VTheme.textTertiary)
                .frame(width: 38, alignment: .trailing)

            if let song = item.song {
                AddSongMenu(song: song, player: player, music: music, vm: vm, iconSize: 12)
            }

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
        .help("播放「\(item.title)」")
    }
}

private struct ScenarioSidebarCell: View {
    let station: ScenarioStation
    let isSelected: Bool
    let isActive: Bool
    let isPlaying: Bool
    let isLoading: Bool
    let action: () -> Void

    @State private var hovering = false

    private var isHighlighted: Bool { isSelected || isActive }

    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                ZStack {
                    if isLoading {
                        ProgressView()
                            .controlSize(.mini)
                            .tint(VTheme.accent)
                    } else {
                        Image(systemName: station.symbol)
                            .font(.system(size: 17, weight: .regular))
                            .foregroundStyle(isHighlighted ? VTheme.accent : Color.white.opacity(hovering ? 0.96 : 0.72))
                            .symbolEffect(.variableColor.iterative, isActive: isActive && isPlaying)
                    }
                }
                .frame(width: 20, height: 20)

                Text(station.title)
                    .font(.system(size: 10.5, weight: isHighlighted ? .semibold : .regular))
                    .foregroundStyle(isHighlighted ? VTheme.textPrimary : VTheme.textSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.82)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 5)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(background)
            )
            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(isActive ? "「\(station.title)」正在播放" : "切换到「\(station.title)」")
    }

    private var background: Color {
        if isSelected { return VTheme.accentSoft }
        if isActive { return VTheme.accentSoft.opacity(0.45) }
        return hovering ? Color.white.opacity(0.05) : Color.clear
    }
}

private struct ScenarioListItem: View {
    let station: ScenarioStation
    let isActive: Bool
    let isPlaying: Bool
    let isLoading: Bool
    let isFeatured: Bool
    let action: () -> Void

    @State private var hovering = false

    private var isHighlighted: Bool { isActive || isFeatured }

    var body: some View {
        Button(action: action) {
            VStack(spacing: 10) {
                ZStack(alignment: .topTrailing) {
                    if isLoading {
                        ProgressView()
                            .controlSize(.mini)
                            .tint(VTheme.accent)
                    } else {
                        Image(systemName: station.symbol)
                            .font(.system(size: 25, weight: .regular))
                            .foregroundStyle(isHighlighted ? VTheme.accent : Color.white.opacity(hovering ? 0.98 : 0.8))
                            .symbolEffect(.variableColor.iterative, isActive: isActive && isPlaying)
                    }
                    if isFeatured && !isActive && !isLoading {
                        Image(systemName: "flame.fill")
                            .font(.system(size: 8, weight: .bold))
                            .foregroundStyle(VTheme.accent)
                            .offset(x: 6, y: -4)
                    }
                }
                .frame(width: 42, height: 42)

                HStack(spacing: 4) {
                    Text(station.title)
                        .font(.system(size: 12.5, weight: isHighlighted ? .semibold : .medium))
                        .foregroundStyle(titleColor)
                        .lineLimit(1)
                    if isActive && !isLoading {
                        Image(systemName: isPlaying ? "waveform" : "pause.fill")
                            .font(.system(size: 8, weight: .bold))
                            .foregroundStyle(VTheme.accent)
                    }
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(background)
            )
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.14), value: hovering)
        .help(isActive ? "「\(station.title)」正在播放" : "打开「\(station.title)」")
    }

    private var titleColor: Color {
        if isActive { return VTheme.accent }
        if isFeatured { return VTheme.textPrimary }
        return Color.white.opacity(hovering ? 0.98 : 0.86)
    }

    private var background: Color {
        if isActive { return VTheme.accentSoft }
        if isFeatured { return VTheme.accentSoft.opacity(hovering ? 0.6 : 0.4) }
        return hovering ? Color.white.opacity(0.045) : Color.clear
    }
}
