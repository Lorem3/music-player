import SwiftUI
import MusicCore

struct RadioPage: View {
    private enum Section: String, CaseIterable, Identifiable {
        case categories = "电台分类"
        case music = "音乐电台"
        case regions = "国家电台"
        case favorites = "收藏电台"
        case recent = "最近收听"

        var id: Self { self }

        var showsDirectStationResults: Bool {
            switch self {
            case .regions, .favorites, .recent: return true
            case .categories, .music: return false
            }
        }

        var shortTitle: String {
            switch self {
            case .categories: return "分类"
            case .music: return "音乐"
            case .regions: return "国家"
            case .favorites: return "收藏"
            case .recent: return "最近"
            }
        }

        var symbol: String {
            switch self {
            case .categories: return "square.grid.2x2"
            case .music: return "music.note.list"
            case .regions: return "globe"
            case .favorites: return "heart"
            case .recent: return "clock"
            }
        }

        var planet: RadioFilterPlanet.Kind {
            switch self {
            case .categories: return .galaxy
            case .music: return .saturn
            case .regions: return .sun
            case .favorites: return .moon
            case .recent: return .earth
            }
        }
    }

    private struct Filters: Equatable {
        var section = Section.categories
        var query = ""
        var categories: Set<String> = []
        var musicGenres: Set<String> = []
        var regionID: String?
    }

    private enum MapFilterPanel {
        case filters, countries, stations
    }

    @EnvironmentObject private var player: PlayerService
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject var store: RadioStore
    let onSearchTrack: (InternetRadioTrack) -> Void
    @State private var filters = Filters()
    @State private var results: [InternetRadioStation] = []
    @State private var regionCounts: [String: Int] = [:]
    @State private var genreCounts: [String: Int] = [:]
    @State private var allGenresCount = 0
    @State private var allRegionsCount = 0
    @State private var visibleCount = 60
    @State private var showsGlobe = true
    @State private var showsGenres = false
    @State private var showsMapFilters = false
    @State private var mapFilterPanel = MapFilterPanel.filters
    @State private var orbitStep = 0
    @State private var orbitDrag: CGFloat = 0
    @State private var showsListRegions = false
    @State private var showsMapSearch = false
    @State private var focusedStationID: String?
    @State private var cameraRegion: String?
    @State private var cameraStation: InternetRadioStation?
    @State private var cameraZoom: Double?
    @State private var mapCountry: String?
    @State private var mapStations: [InternetRadioStation] = []
    @State private var mapStationPage = 0
    @State private var pendingRandomCountry: String?
    @State private var focusRevision = 0
    @State private var particleMode = RadioParticleMode.globe
    @FocusState private var searchFocused: Bool

    private let stationColumns = [GridItem(.adaptive(minimum: 255), spacing: 12)]
    private let pageSize = 60
    private let globeTopInset: CGFloat = 19
    private let orbitStepWidth: CGFloat = 52

    var body: some View {
        Group {
            if showsGlobe {
                GeometryReader { geometry in globePage(height: geometry.size.height) }
            } else {
                listPage
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear { store.loadCatalog() }
        .onChange(of: filters, initial: true) { updateResults() }
        .onChange(of: store.catalog?.updatedAt) { updateResults() }
        .onChange(of: playingStation?.id) { previous, _ in
            if let previous, cameraStation?.id == previous, let playingStation {
                focusStation(playingStation)
            }
        }
        .onChange(of: store.library.favorites) {
            if filters.section == .favorites { updateResults(resetLimit: false) }
        }
        .onChange(of: store.library.recent) {
            if filters.section == .recent { updateResults(resetLimit: false) }
        }
        .onChange(of: showsMapFilters) {
            if !showsMapFilters { mapFilterPanel = .filters }
        }
        .onChange(of: searchFocused) {
            if !searchFocused { showsMapSearch = false }
        }
        .alert("电台提示", isPresented: Binding(
            get: { store.errorMessage != nil },
            set: { if !$0 { store.errorMessage = nil } }
        )) {
            Button("好", role: .cancel) {}
        } message: {
            Text(store.errorMessage ?? "")
        }
    }

    private var listPage: some View {
        VStack(alignment: .leading, spacing: 18) {
            header
            if playingStation != nil, let track = player.liveRadioTrack {
                currentTrackRow(track)
            }
            HStack(alignment: .top, spacing: 19) {
                navigation
                VStack(alignment: .leading, spacing: 12) {
                    searchField()
                    if isCatalogSection { filterBar }
                    ScrollViewReader { proxy in
                        ScrollView {
                            VStack(alignment: .leading, spacing: 14) { resultsContent }
                                .id("radioResults")
                                .padding(.bottom, 22)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .onChange(of: filters) { proxy.scrollTo("radioResults", anchor: .top) }
                    }
                }
            }
        }
        .padding(.horizontal, 26)
        .padding(.top, 22)
    }

    private func globePage(height: CGFloat) -> some View {
        let aboveControls = max(0, height - RadioGlobeView.bottomControlsClearance(for: particleMode))
        return ZStack(alignment: .topLeading) {
            RadioGlobeView(
                regionCounts: regionCounts,
                regionNames: Dictionary(uniqueKeysWithValues: (store.catalog?.regions ?? []).map { ($0.id, $0.title) }),
                selectedRegion: mapCountry ?? filters.regionID ?? cameraRegion,
                stationMarkers: mappedStations,
                focusedRegion: cameraRegion,
                focusedStation: cameraStation,
                focusZoom: cameraZoom,
                focusRevision: focusRevision,
                playingStation: playingStation,
                playingTrack: player.liveRadioTrack?.displayTitle,
                isPlaying: player.isPlaying,
                mode: $particleMode,
                onSelectRegion: selectMarker,
                onPlayStation: playMarker,
                onResetMap: resetGlobeMap,
                readSpectrum: player.currentRadioSpectrum
            )

            if showsMapFilters {
                Color.clear
                    .frame(height: aboveControls)
                    .contentShape(Rectangle())
                    .onTapGesture { showsMapFilters = false }
                    .accessibilityHidden(true)
            }

            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top, spacing: 12) {
                    VStack(alignment: .leading, spacing: 7) {
                        mapHeading
                        if particleMode == .globe, mapCountry != nil { mapMarkerPages }
                    }
                    Spacer(minLength: 10)
                    VStack(alignment: .trailing, spacing: 7) {
                        HStack(spacing: 3) {
                            mapSearchControl
                            Button {
                                searchFocused = false
                                showsMapFilters.toggle()
                            } label: {
                                HStack(spacing: 5) {
                                    RadioOrbitNode(selected: showsMapFilters || hasMapFilters)
                                    Text("筛选")
                                }
                            }
                            .buttonStyle(RadioOverlayButtonStyle(active: showsMapFilters || hasMapFilters))
                            .accessibilityAddTraits(showsMapFilters ? .isSelected : [])
                            Button {
                                searchFocused = false
                                showsMapFilters = false
                                showsGlobe = false
                            } label: { Label("列表", systemImage: "list.bullet") }
                            .buttonStyle(RadioOverlayButtonStyle())
                            .accessibilityLabel("切换为列表")
                        }
                        if showsMapFilters {
                            mapFilters
                                .background { RadioFilterAtmosphere() }
                                .onExitCommand { showsMapFilters = false }
                        } else if searchFocused, !filters.query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            searchMatches
                        }
                    }
                    .frame(maxHeight: showsMapFilters
                           ? max(0, aboveControls - globeTopInset)
                           : nil, alignment: .topTrailing)
                }
                if let message = store.catalogMessage, isCatalogSection {
                    Label(message, systemImage: "exclamationmark.circle")
                        .font(.system(size: 11))
                        .foregroundStyle(Color(hex: 0xD3DDEA))
                }
            }
            .padding(.horizontal, 25)
            .padding(.top, globeTopInset)
            .zIndex(1)

            VStack {
                Spacer()
                HStack(alignment: .bottom) {
                    mapStationControls
                    Spacer(minLength: 0)
                }
            }
            .padding(.horizontal, 26)
            .padding(.bottom, 24)
        }
        .clipped()
    }

    private var mapSearchControl: some View {
        let expanded = showsMapSearch || searchFocused || !filters.query.isEmpty
        return ZStack(alignment: .trailing) {
            searchField(onGlobe: true)
                .frame(width: 190)
                .opacity(expanded ? 1 : 0)
                .allowsHitTesting(expanded)
                .accessibilityHidden(!expanded)
            if !expanded {
                Button {
                    showsMapFilters = false
                    showsMapSearch = true
                    searchFocused = true
                } label: {
                    Image(systemName: "magnifyingglass")
                }
                .buttonStyle(RadioOverlayButtonStyle())
                .accessibilityLabel("搜索电台")
                .help("搜索电台")
            }
        }
        .frame(width: expanded ? 190 : 34, height: 34, alignment: .trailing)
        .clipped()
    }

    private var mapHeading: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Image(systemName: "dot.radiowaves.left.and.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color(hex: 0x83C9CB))
                    .accessibilityHidden(true)
                Text("网络电台")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(Color(hex: 0xEDF4FF))
                if store.isLoadingCatalog { ProgressView().controlSize(.mini) }
            }
            Text("\(resultsTitle)  ·  \(results.count.formatted()) 个电台")
                .font(.system(size: 11))
                .foregroundStyle(Color(hex: 0xA8B8CC))
                .lineLimit(1)
        }
        .allowsHitTesting(false)
    }

    private var mappedStations: ArraySlice<InternetRadioStation> {
        mapStations.dropFirst(mapStationPage * pageSize).prefix(pageSize)
    }

    private var mapMarkerPages: some View {
        let pageCount = (mapStations.count + pageSize - 1) / pageSize
        return HStack(spacing: 4) {
            if pageCount > 1 {
                mapIcon("上一页电台标记", symbol: "chevron.left", disabled: mapStationPage == 0) {
                    mapStationPage -= 1
                }
                Text("标记 \(mapStationPage + 1)/\(pageCount)")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(VTheme.textSecondary)
                mapIcon("下一页电台标记", symbol: "chevron.right", disabled: mapStationPage + 1 >= pageCount) {
                    mapStationPage += 1
                }
            }
            if mappedStations.contains(where: { $0.coordinates == nil }) {
                Text("部分电台为近似位置")
                    .font(.system(size: 10))
                    .foregroundStyle(VTheme.textSecondary)
            }
        }
    }

    @ViewBuilder private var mapFilters: some View {
        switch mapFilterPanel {
        case .countries:
            RadioRegionPanel(regions: store.catalog?.regions ?? [], counts: regionCounts, total: allRegionsCount,
                             selection: filters.regionID, orbital: true,
                             back: { mapFilterPanel = .filters }) { code in
                selectRegion(code)
                mapFilterPanel = filters.section.showsDirectStationResults ? .filters : .stations
            }
        case .stations:
            mapStationResults
        case .filters:
            VStack(alignment: .leading, spacing: 13) {
                HStack {
                    Text("筛选电台").font(.system(size: 15, weight: .semibold))
                    Spacer()
                    Button {
                        store.loadCatalog(refresh: true)
                        showsMapFilters = false
                    } label: { Image(systemName: "arrow.clockwise") }
                        .buttonStyle(RadioOverlayButtonStyle(compact: true))
                        .accessibilityLabel("更新目录")
                        .help("更新目录")
                        .disabled(store.isLoadingCatalog)
                    Button { showsMapFilters = false } label: { Image(systemName: "xmark") }
                        .buttonStyle(RadioOverlayButtonStyle(compact: true))
                        .accessibilityLabel("关闭筛选")
                }

                mapFilterTabs

                if !filters.section.showsDirectStationResults {
                    Button {
                        mapFilterPanel = .stations
                    } label: {
                        HStack(spacing: 7) {
                            Image(systemName: "list.bullet").foregroundStyle(VTheme.accent)
                            Text("查看电台")
                            Spacer(minLength: 2)
                            RadioFacetCount(count: results.count, selected: true)
                            Image(systemName: "chevron.right")
                                .font(.system(size: 9, weight: .semibold))
                        }
                        .padding(.horizontal, 9)
                        .frame(height: 30)
                        .contentShape(Rectangle())
                    }
                    .font(.system(size: 12, weight: .medium))
                    .buttonStyle(RadioOrbitRowStyle(selected: false))
                    .accessibilityLabel("查看 \(results.count.formatted()) 个匹配电台")
                }

                if isCatalogSection {
                    regionButton(expands: true) { mapFilterPanel = .countries }
                    if filters.section != .regions {
                        RadioGenrePicker(genres: availableGenres, counts: genreCounts, total: allGenresCount,
                                         selection: genreSelection, orbital: true) {
                            mapFilterPanel = .stations
                        }
                    }
                }

                if filters.section.showsDirectStationResults {
                    HStack(spacing: 6) {
                        Text(resultsTitle)
                            .font(.system(size: 11))
                            .foregroundStyle(VTheme.textSecondary)
                        Spacer(minLength: 4)
                        RadioFacetCount(count: results.count, selected: true)
                    }
                    mapStationList
                        .id(filters.section)
                }
            }
            .padding(.vertical, 12)
            .padding(.leading, 24)
            .padding(.trailing, 13)
            .frame(width: RadioFilterLayout.width)
        }
    }

    private var mapStationResults: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Button { mapFilterPanel = .filters } label: { Image(systemName: "chevron.left") }
                    .buttonStyle(RadioOverlayButtonStyle(compact: true))
                    .accessibilityLabel("返回筛选")
                Text("匹配电台")
                    .font(.system(size: 15, weight: .semibold))
                Spacer(minLength: 4)
                RadioFacetCount(count: results.count, selected: true)
                Button { showsMapFilters = false } label: { Image(systemName: "xmark") }
                    .buttonStyle(RadioOverlayButtonStyle(compact: true))
                    .accessibilityLabel("关闭筛选")
            }

            Text(resultsTitle)
                .font(.system(size: 11))
                .foregroundStyle(VTheme.textSecondary)

            mapStationList
        }
        .padding(.vertical, 12)
        .padding(.leading, 24)
        .padding(.trailing, 13)
        .frame(width: RadioFilterLayout.width)
    }

    @ViewBuilder private var mapStationList: some View {
        if results.isEmpty {
            Text(emptyTitle)
                .font(.system(size: 12))
                .foregroundStyle(VTheme.textSecondary)
                .padding(.vertical, 8)
        } else {
            RadioFilterList(maxHeight: CGFloat(min(visibleCount, results.count) * 40)) {
                LazyVStack(spacing: 2) {
                    ForEach(results.prefix(visibleCount)) { station in
                        let playing = player.isPlaying && playingStation?.id == station.id
                        Button {
                            guard let index = results.firstIndex(where: { $0.id == station.id }) else { return }
                            start(at: index)
                            showsMapFilters = false
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: playing ? "pause.fill" : "play.fill")
                                    .font(.system(size: 9, weight: .semibold))
                                    .foregroundStyle(VTheme.accent)
                                    .accessibilityHidden(true)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(station.name)
                                        .font(.system(size: 12, weight: .medium))
                                        .foregroundStyle(VTheme.textPrimary)
                                    if !station.countryLabel.isEmpty {
                                        Text(station.countryLabel)
                                            .font(.system(size: 10))
                                            .foregroundStyle(VTheme.textSecondary)
                                    }
                                }
                                .lineLimit(1)
                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, 8)
                            .frame(height: 38)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(RadioOrbitRowStyle(selected: playing))
                        .accessibilityLabel("\(playing ? "暂停" : "播放")\(station.name)")
                        .accessibilityHint(station.countryLabel)
                        .help(station.name)
                    }
                    if visibleCount < results.count {
                        Color.clear.frame(height: 1)
                            .onAppear { visibleCount += pageSize }
                            .accessibilityHidden(true)
                    }
                }
            }
        }
    }

    private var mapFilterTabs: some View {
        let sections = Section.allCases
        return RadioFilterOrbitLayout(position: CGFloat(orbitStep) + orbitDrag) {
            ForEach(Array(sections.enumerated()), id: \.element) { index, section in
                let selected = filters.section == section
                Button {
                    let turns = (Double(orbitStep - index) / Double(sections.count)).rounded()
                    selectOrbitStep(index + Int(turns) * sections.count)
                } label: {
                    VStack(spacing: 3) {
                        RadioFilterPlanet(kind: section.planet, selected: selected)
                        Text(section.shortTitle)
                            .font(.system(size: 11, weight: selected ? .semibold : .medium))
                            .foregroundStyle(selected ? Color(hex: 0xFFE2AE) : Color(hex: 0xBCCDDC))
                    }
                    .frame(width: 34, height: 36)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(section.rawValue)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .background {
            Ellipse()
                .stroke(LinearGradient(colors: [Color(hex: 0x8DE9DD, alpha: 0.28), Color(hex: 0xABC5DC, alpha: 0.50)],
                                       startPoint: .bottom, endPoint: .top),
                        style: StrokeStyle(lineWidth: 0.7, lineCap: .round, dash: [1.2, 2.7]))
                .frame(height: RadioFilterOrbitLayout.trackHeight)
                .padding(.horizontal, RadioFilterOrbitLayout.trackInset)
                .offset(y: -8)
                .accessibilityHidden(true)
        }
        .contentShape(Rectangle())
        .coordinateSpace(name: "radioFilterOrbit")
        .simultaneousGesture(DragGesture(minimumDistance: 7, coordinateSpace: .named("radioFilterOrbit"))
            .onChanged { orbitDrag = orbitSteps(for: $0) }
            .onEnded { selectOrbitStep(orbitStep + Int(orbitSteps(for: $0).rounded())) })
        .background {
            RadioFilterOrbitScroll { movement in
                switch movement {
                case .drag(let delta): orbitDrag -= delta / orbitStepWidth
                case .end: selectOrbitStep(orbitStep + Int(orbitDrag.rounded()))
                case .step(let delta): selectOrbitStep(orbitStep + delta)
                }
            }
            .allowsHitTesting(false)
        }
        .onAppear {
            orbitStep = sections.firstIndex(of: filters.section) ?? 0
            orbitDrag = 0
        }
        .help("拖动星轨或点击星球切换筛选")
    }

    private func orbitSteps(for drag: DragGesture.Value) -> CGFloat {
        let lowerArc = drag.startLocation.y > RadioFilterOrbitLayout.height / 2 + 5
        return drag.translation.width / orbitStepWidth * (lowerArc ? 1 : -1)
    }

    private func selectOrbitStep(_ step: Int) {
        let sections = Section.allCases
        let index = (step % sections.count + sections.count) % sections.count
        filters.section = sections[index]
        withAnimation(reduceMotion ? nil : .spring(response: 0.35, dampingFraction: 0.79)) {
            orbitStep = step
            orbitDrag = 0
        }
    }

    private var hasMapFilters: Bool {
        filters.section != .categories || !selectedGenres.isEmpty || filters.regionID != nil
    }

    private var searchMatches: some View {
        VStack(alignment: .leading, spacing: 3) {
            if results.isEmpty {
                Text("未找到匹配的电台")
                    .font(.system(size: 12))
                    .foregroundStyle(VTheme.textSecondary)
                    .padding(8)
            } else {
                ForEach(results.prefix(5)) { station in
                    Button {
                        focusStation(station)
                        searchFocused = false
                    } label: {
                        HStack(spacing: 8) {
                            Text(station.name).lineLimit(1)
                            Spacer(minLength: 4)
                            Text(station.countryLabel)
                                .font(.system(size: 10))
                                .foregroundStyle(Color(hex: 0xAABAD1))
                                .lineLimit(1)
                        }
                        .padding(.horizontal, 8)
                        .frame(height: 27)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(RadioOverlayButtonStyle(compact: true))
                }
                if results.count > 5 {
                    Button("查看全部匹配结果") {
                        searchFocused = false
                        showsGlobe = false
                    }
                    .buttonStyle(.link)
                    .padding(6)
                }
            }
        }
        .font(.system(size: 12))
        .foregroundStyle(Color(hex: 0xEDF4FF))
        .padding(7)
        .frame(width: 292)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12))
    }

    private var focusedIndex: Int? {
        if let focusedStationID, let index = results.firstIndex(where: { $0.id == focusedStationID }) {
            return index
        }
        if let playingID = player.currentItem?.liveStation?.id,
           player.radioTitle != nil, let index = results.firstIndex(where: { $0.id == playingID }) {
            return index
        }
        return results.indices.first
    }

    private var playingStation: InternetRadioStation? {
        guard player.radioTitle != nil, let station = player.currentItem?.liveStation else { return nil }
        return store.catalog?.currentVersion(of: station) ?? station
    }

    private var mapStationControls: some View {
        VStack(alignment: .leading, spacing: 9) {
            if let index = focusedIndex {
                let station = results[index]
                let playing = player.radioTitle != nil && player.currentItem?.liveStation?.id == station.id && player.isPlaying
                let favorite = store.library.favorites.contains { $0.id == station.id }
                VStack(alignment: .leading, spacing: 5) {
                    if playing {
                        Label("正在播放", systemImage: "waveform")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(Color(hex: 0x91DAD2))
                    }
                    Text(station.name)
                        .font(.system(size: 26, weight: .semibold))
                        .foregroundStyle(Color(hex: 0xEDF3FC))
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .help(station.name)
                    Text(station.detailLine)
                        .font(.system(size: 11))
                        .foregroundStyle(Color(hex: 0xB1C0D2))
                        .lineLimit(1)
                }
                .frame(maxWidth: 370, alignment: .leading)

                HStack(spacing: 3) {
                    Button { start(at: index) } label: {
                        Image(systemName: playing ? "pause.fill" : "play.fill")
                    }
                    .buttonStyle(RadioOverlayButtonStyle(primary: true))
                    .accessibilityLabel(playing ? "暂停电台" : "播放电台")
                    .help(playing ? "暂停电台" : "播放电台")
                    mapIcon("上一电台", symbol: "backward.end.fill", disabled: results.count < 2) { stepStation(-1) }
                    mapIcon("下一电台", symbol: "forward.end.fill", disabled: results.count < 2) { stepStation(1) }
                    mapIcon(favorite ? "取消收藏" : "收藏电台", symbol: favorite ? "heart.fill" : "heart", active: favorite) {
                        store.toggleFavorite(station)
                    }
                    mapIcon("随机电台", symbol: "shuffle", disabled: results.count < 2) {
                        if results.count > 1 { stepStation(Int.random(in: 1..<results.count), tune: true) }
                    }
                }
            } else {
                Text(emptyTitle)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Color(hex: 0xEFF5FF))
                Text(emptyDetail)
                    .font(.system(size: 11))
                    .foregroundStyle(Color(hex: 0xB2C3D8))
            }
            if playingStation != nil, let track = player.liveRadioTrack {
                currentTrackRow(track)
            }
            if let playingStation, RadioGlobeView.vector(for: playingStation) != nil {
                Button {
                    particleMode = .globe
                    searchFocused = false
                    showsMapFilters = false
                    focusStation(playingStation)
                } label: {
                    Label("定位当前电台", systemImage: "location")
                }
                .buttonStyle(RadioOverlayButtonStyle(compact: true))
                .help("定位当前电台")
            }
        }
    }

    private func currentTrackRow(_ track: InternetRadioTrack) -> some View {
        HStack(spacing: 7) {
            Label("此刻", systemImage: "music.note")
                .foregroundStyle(Color(hex: 0x9ADFD8))
            Text(track.displayTitle)
                .foregroundStyle(VTheme.textPrimary)
                .lineLimit(1)
                .help(track.displayTitle)
                .accessibilityLabel("此刻歌曲，\(track.displayTitle)")
            Button { onSearchTrack(track) } label: {
                Label("搜索下载", systemImage: "magnifyingglass")
                    .fixedSize()
            }
            .buttonStyle(RadioOverlayButtonStyle(active: true))
            .help("搜索歌曲版本并下载到本地")
        }
        .font(.system(size: 12, weight: .medium))
        .frame(maxWidth: 390, alignment: .leading)
    }

    private func mapIcon(_ title: String, symbol: String, active: Bool = false, disabled: Bool = false,
                         action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
        }
        .buttonStyle(RadioOverlayButtonStyle(active: active))
        .disabled(disabled)
        .accessibilityLabel(title)
        .help(title)
    }

    private func focusStation(_ station: InternetRadioStation, zoom: Double? = nil) {
        focusedStationID = station.id
        cameraStation = station
        cameraRegion = station.countryCode.isEmpty ? nil : station.countryCode
        cameraZoom = zoom
        focusRevision += 1
    }

    private func stepStation(_ delta: Int, tune: Bool = false) {
        guard let index = focusedIndex, results.count > 1 else { return }
        let next = (index + delta + results.count) % results.count
        if tune || (player.isLiveRadio && player.radioTitle != nil && player.isPlaying) {
            start(at: next)
        } else {
            focusStation(results[next])
        }
    }

    private func selectMarker(_ code: String, random: Bool) {
        searchFocused = false
        showsMapFilters = false
        focusedStationID = nil
        if mapCountry != code { mapStationPage = 0 }
        mapCountry = code
        cameraStation = nil
        cameraRegion = code
        cameraZoom = 1.85
        focusRevision += 1
        pendingRandomCountry = random ? code : nil
        if isCatalogSection, filters.regionID != code {
            filters.regionID = code
        } else {
            updateMapStations()
        }
    }

    private func resetGlobeMap() {
        if let mapCountry, filters.regionID == mapCountry { filters.regionID = nil }
        mapCountry = nil
        mapStations = []
        mapStationPage = 0
        pendingRandomCountry = nil
        cameraRegion = nil
        cameraStation = nil
        cameraZoom = nil
    }

    private func playMarker(_ station: InternetRadioStation) {
        guard let index = mapStations.firstIndex(where: { $0.id == station.id }) else { return }
        start(at: index, in: mapStations, toggleCurrent: false)
    }

    private func updateMapStations() {
        guard let mapCountry else { return }
        if isCatalogSection {
            mapStations = filters.regionID == mapCountry ? results : []
        } else {
            mapStations = results.filter { $0.countryCode == mapCountry }
        }
        mapStationPage = min(mapStationPage, max(0, mapStations.count - 1) / pageSize)
        if pendingRandomCountry == mapCountry {
            pendingRandomCountry = nil
            let current = playingStation?.id
            let indices = mapStations.indices.filter { mapStations[$0].id != current }
            guard let index = indices.randomElement() ?? mapStations.indices.first else { return }
            mapStationPage = index / pageSize
            start(at: index, in: mapStations, toggleCurrent: false, zoom: 2.65)
        }
    }

    private var header: some View {
        HStack(spacing: 9) {
            VStack(alignment: .leading, spacing: 5) {
                Text("网络电台")
                    .font(.system(size: 30, weight: .bold, design: .rounded))
                    .foregroundStyle(VTheme.textPrimary)
                Text("Radio Browser 直播目录")
                    .font(.system(size: 12.5))
                    .foregroundStyle(VTheme.textSecondary)
            }

            Spacer()

            Button {
                searchFocused = false
                particleMode = .globe
                showsGlobe = true
            } label: {
                Label("地球视图", systemImage: "globe")
            }
            .buttonStyle(AccentButtonStyle(prominent: false))

            if player.radioTitle != nil {
                Button { player.stopRadio() } label: {
                    Label("退出电台", systemImage: "stop.circle")
                }
                .buttonStyle(AccentButtonStyle(prominent: false))
            }
            Button { store.loadCatalog(refresh: true) } label: {
                if store.isLoadingCatalog {
                    HStack(spacing: 7) {
                        ProgressView().controlSize(.mini)
                        Text(store.catalog == nil ? "载入目录" : "更新目录")
                    }
                } else {
                    Label("更新目录", systemImage: "arrow.clockwise")
                }
            }
            .buttonStyle(AccentButtonStyle(prominent: false))
            .disabled(store.isLoadingCatalog)
            .help(store.catalog.map { "上次更新 \($0.updatedAt.formatted(date: .abbreviated, time: .shortened))" } ?? "下载电台目录")
            Button {
                if let index = results.prefix(visibleCount).indices.randomElement() { start(at: index) }
            } label: {
                Label("随机电台", systemImage: "shuffle")
            }
            .buttonStyle(AccentButtonStyle())
            .disabled(results.isEmpty)
        }
    }

    private var navigation: some View {
        VStack(spacing: 4) {
            ForEach(Section.allCases) { section in
                let selected = filters.section == section
                Button {
                    filters.section = section
                } label: {
                    HStack(spacing: 10) {
                        RadioFilterPlanet(kind: section.planet, selected: selected)
                        Text(section.rawValue)
                            .font(.system(size: 13, weight: selected ? .semibold : .medium))
                        Spacer(minLength: 0)
                    }
                    .foregroundStyle(selected ? VTheme.accent : VTheme.textSecondary)
                    .padding(.horizontal, 11)
                    .frame(height: 39)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(6)
        .frame(width: 136)
        .background(VTheme.surface.opacity(0.6), in: RoundedRectangle(cornerRadius: 13))
        .overlay(RoundedRectangle(cornerRadius: 13).stroke(VTheme.stroke))
    }

    private func searchField(onGlobe: Bool = false) -> some View {
        HStack(spacing: 9) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(searchFocused ? VTheme.accent : VTheme.textTertiary)
                .accessibilityHidden(true)
            TextField(onGlobe ? "搜索电台" : "搜索电台名称、地区或标签", text: $filters.query)
                .textFieldStyle(.plain)
                .foregroundStyle(VTheme.textPrimary)
                .focused($searchFocused)
                .accessibilityLabel("搜索电台")
                .onSubmit {
                    if showsGlobe, let station = results.first { focusStation(station) }
                    searchFocused = false
                }
                .onExitCommand {
                    searchFocused = false
                    showsMapSearch = false
                }
            if !filters.query.isEmpty {
                Button {
                    filters.query = ""
                    searchFocused = true
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(VTheme.textSecondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("清除电台搜索")
            }
        }
        .font(.system(size: 13))
        .padding(.horizontal, 12)
        .frame(height: onGlobe ? 34 : 38)
        .background {
            if onGlobe {
                Capsule().fill(Color(hex: 0x091522, alpha: 0.55))
            } else {
                RoundedRectangle(cornerRadius: 10).fill(.regularMaterial)
            }
        }
        .overlay {
            if onGlobe {
                Capsule().strokeBorder(.white.opacity(searchFocused ? 0.27 : 0.08))
            } else {
                RoundedRectangle(cornerRadius: 10).stroke(searchFocused ? VTheme.accent.opacity(0.55) : .white.opacity(0.13))
            }
        }
    }

    @ViewBuilder private var resultsContent: some View {
        if let message = store.catalogMessage, isCatalogSection {
            Label(message, systemImage: "info.circle")
                .font(.system(size: 12))
                .foregroundStyle(VTheme.textSecondary)
        }
        if results.isEmpty {
            ContentUnavailableView(
                emptyTitle,
                systemImage: filters.query.isEmpty ? filters.section.symbol : "magnifyingglass",
                description: Text(emptyDetail)
            )
            .frame(maxWidth: .infinity, minHeight: 230)
        } else {
            HStack(spacing: 8) {
                Text(resultsTitle)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(VTheme.textPrimary)
                    .lineLimit(1)
                Text("\(results.count.formatted()) 个电台")
                    .font(.system(size: 11))
                    .foregroundStyle(VTheme.textSecondary)
                    .fixedSize()
            }
            let favoriteIDs = Set(store.library.favorites.map(\.id))
            LazyVGrid(columns: stationColumns, spacing: 12) {
                ForEach(Array(results.prefix(visibleCount).enumerated()), id: \.element.id) { index, station in
                    let active = player.radioTitle != nil && player.currentItem?.liveStation?.id == station.id
                    LiveStationCard(
                        station: station,
                        isActive: active,
                        isPlaying: player.isPlaying,
                        isFavorite: favoriteIDs.contains(station.id),
                        trackTitle: active ? player.liveRadioTrack?.displayTitle : nil,
                        action: { start(at: index) },
                        toggleFavorite: { store.toggleFavorite(station) }
                    )
                }
            }
            if visibleCount < results.count {
                Button("显示更多电台") { visibleCount += pageSize }
                    .buttonStyle(AccentButtonStyle(prominent: false))
                    .frame(maxWidth: .infinity)
            }
        }
    }

    private var filterBar: some View {
        HStack(spacing: 10) {
            if filters.section != .regions {
                Button {
                    showsGenres.toggle()
                } label: {
                    Label(genreSelection.wrappedValue.isEmpty ? "分类筛选" : "分类筛选（\(genreSelection.wrappedValue.count)）",
                          systemImage: "line.3.horizontal.decrease")
                }
                .buttonStyle(AccentButtonStyle(prominent: false))
                .popover(isPresented: $showsGenres, arrowEdge: .bottom) {
                    RadioGenrePicker(genres: availableGenres, counts: genreCounts, total: allGenresCount,
                                     selection: genreSelection)
                        .padding(14)
                        .frame(width: RadioFilterLayout.width)
                }
            }
            regionButton(expands: false) { showsListRegions = true }
                .popover(isPresented: $showsListRegions, arrowEdge: .bottom) {
                    RadioRegionPanel(regions: store.catalog?.regions ?? [], counts: regionCounts, total: allRegionsCount,
                                     selection: filters.regionID) { code in
                        selectRegion(code)
                        showsListRegions = false
                    }
                }
            Spacer(minLength: 0)
        }
    }

    private func regionButton(expands: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 7) {
                Image(systemName: "globe").foregroundStyle(VTheme.accent)
                Text(selectedRegion?.title ?? "全球")
                    .lineLimit(1)
                if expands { Spacer(minLength: 2) }
                if let region = filters.regionID { RadioFacetCount(count: regionCounts[region, default: 0], selected: true) }
                Image(systemName: expands ? "chevron.right" : "chevron.down")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(VTheme.textSecondary)
            }
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(VTheme.textPrimary)
            .padding(.horizontal, 9)
            .frame(height: 33)
            .background(expands ? .clear : VTheme.surfaceRaised, in: RoundedRectangle(cornerRadius: 8))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("国家，\(selectedRegion?.title ?? "全球")")
        .disabled(store.catalog?.regions.isEmpty != false)
    }

    private var availableGenres: [InternetRadioGenre] {
        switch filters.section {
        case .categories: return InternetRadioGenre.categories
        case .music: return InternetRadioGenre.musicGenres
        case .regions, .favorites, .recent: return []
        }
    }

    private var genreSelection: Binding<Set<String>> {
        filters.section == .music ? $filters.musicGenres : $filters.categories
    }

    private var isCatalogSection: Bool {
        filters.section != .favorites && filters.section != .recent
    }

    private var selectedRegion: InternetRadioCatalog.Region? {
        store.catalog?.regions.first { $0.id == filters.regionID }
    }

    private var selectedGenres: [InternetRadioGenre] {
        switch filters.section {
        case .categories: return InternetRadioGenre.categories.filter { filters.categories.contains($0.id) }
        case .music: return InternetRadioGenre.musicGenres.filter { filters.musicGenres.contains($0.id) }
        case .regions, .favorites, .recent: return []
        }
    }

    private var resultsTitle: String {
        let genreTitle = selectedGenres.map(\.title).joined(separator: "、")
        let title: String
        switch filters.section {
        case .categories: title = genreTitle.isEmpty ? "全部电台" : genreTitle
        case .music: title = genreTitle.isEmpty ? "全部音乐" : genreTitle
        case .regions: return selectedRegion?.title ?? "全球电台"
        case .favorites, .recent: return filters.section.rawValue
        }
        if let region = selectedRegion?.title { return "\(region) · \(title)" }
        return title
    }

    private var emptyTitle: String {
        if isCatalogSection, store.catalog == nil {
            return store.isLoadingCatalog ? "正在载入电台目录" : "暂无电台目录"
        }
        if !filters.query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return "未找到匹配的电台" }
        switch filters.section {
        case .favorites: return "还没有收藏电台"
        case .recent: return "还没有收听记录"
        default: return "这个筛选下暂无电台"
        }
    }

    private var emptyDetail: String {
        if isCatalogSection, store.catalog == nil {
            return store.isLoadingCatalog ? "首次载入后可在本地搜索和筛选。" : "点击「更新目录」重试。"
        }
        if !filters.query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return "试试其他关键词或切换筛选。" }
        switch filters.section {
        case .favorites: return "点击电台旁的爱心即可收藏。"
        case .recent: return "开始收听后，电台会出现在这里。"
        default: return "请选择其他分类或国家。"
        }
    }

    private func updateResults(resetLimit: Bool = true) {
        if resetLimit { visibleCount = pageSize }
        switch filters.section {
        case .categories, .music, .regions:
            let browse = store.catalog?.browse(query: filters.query, availableGenres: availableGenres,
                                               selectedGenres: selectedGenres,
                                               baseGenre: filters.section == .music ? .music : nil,
                                               regionID: filters.regionID)
            results = browse?.stations ?? []
            regionCounts = browse?.regionCounts ?? [:]
            genreCounts = browse?.genreCounts ?? [:]
            allGenresCount = browse?.allGenresCount ?? 0
            allRegionsCount = browse?.allRegionsCount ?? 0
        case .favorites, .recent:
            let saved = filters.section == .favorites ? store.library.favorites : store.library.recent
            let stations = saved.map { store.catalog?.currentVersion(of: $0) ?? $0 }
            results = InternetRadioCatalog(stations: stations).matching(query: filters.query)
            regionCounts = results.reduce(into: [:]) { counts, station in
                if !station.countryCode.isEmpty { counts[station.countryCode, default: 0] += 1 }
            }
        }
        updateMapStations()
    }

    private func selectRegion(_ region: String?) {
        if mapCountry != region {
            mapCountry = nil
            mapStations = []
            mapStationPage = 0
            pendingRandomCountry = nil
        }
        filters.regionID = region
        cameraStation = nil
        cameraRegion = region
        cameraZoom = nil
        focusRevision += 1
    }

    private func start(at index: Int) {
        start(at: index, in: results)
    }

    private func start(at index: Int, in stations: [InternetRadioStation], toggleCurrent: Bool = true,
                       zoom: Double? = nil) {
        guard stations.indices.contains(index) else { return }
        if showsGlobe { focusStation(stations[index], zoom: zoom) }
        if player.radioTitle != nil, player.currentItem?.liveStation?.id == stations[index].id {
            if toggleCurrent || !player.isPlaying { player.togglePlayPause() }
            return
        }
        let offset = index / pageSize * pageSize
        let queue = Array(stations.dropFirst(offset).prefix(pageSize))
        store.play(queue, startAt: index - offset, title: resultsTitle, player: player)
    }
}

struct RadioOverlayButtonStyle: ButtonStyle {
    var active = false
    var primary = false
    var compact = false

    func makeBody(configuration: Configuration) -> some View {
        OverlayLabel(configuration: configuration, style: self)
    }

    private struct OverlayLabel: View {
        let configuration: Configuration
        let style: RadioOverlayButtonStyle
        @Environment(\.isEnabled) private var isEnabled
        @Environment(\.isFocused) private var isFocused
        @State private var isHovering = false

        var body: some View {
            let accent = Color(hex: 0x9ADFD8)
            let highlighted = isEnabled && (isHovering || isFocused || configuration.isPressed)
            let foreground = style.primary || style.active ? accent : Color(hex: 0xC2CFDE)
            configuration.label
                .font(.system(size: style.primary ? 14 : 12, weight: style.primary ? .semibold : .medium))
                .foregroundStyle(highlighted && !style.primary ? Color.white : foreground)
                .opacity(isEnabled ? 1 : 0.34)
                .padding(.horizontal, style.compact ? 0 : 8)
                .frame(minWidth: style.primary ? 42 : 32, minHeight: style.primary ? 42 : (style.compact ? 28 : 34))
                .background {
                    Capsule().fill(
                        (style.primary ? accent : Color.white)
                            .opacity(configuration.isPressed ? 0.18 : (highlighted ? 0.11 : (style.primary ? 0.06 : 0)))
                    )
                }
                .overlay {
                    Capsule().strokeBorder(
                        (style.primary ? accent : Color.white)
                            .opacity(isFocused ? 0.58 : (style.primary ? 0.42 : 0))
                    )
                }
                .contentShape(Rectangle())
                .onHover { isHovering = $0 }
        }
    }
}

private struct LiveStationCard: View {
    let station: InternetRadioStation
    let isActive: Bool
    let isPlaying: Bool
    let isFavorite: Bool
    let trackTitle: String?
    let action: () -> Void
    let toggleFavorite: () -> Void

    var body: some View {
        HStack(spacing: 5) {
            Button(action: action) {
                HStack(spacing: 9) {
                    Image(systemName: playbackSymbol)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(isActive ? Color(hex: 0x04211E) : VTheme.accent)
                        .frame(width: 38, height: 38)
                        .background(
                            isActive ? AnyShapeStyle(VTheme.accentGradient) : AnyShapeStyle(VTheme.surfaceRaised),
                            in: RoundedRectangle(cornerRadius: 9)
                        )
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(station.name)
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(VTheme.textPrimary)
                            .lineLimit(1)
                        Text(station.detailLine)
                            .font(.system(size: 10.5))
                            .foregroundStyle(VTheme.textSecondary)
                            .lineLimit(1)
                        if let trackTitle {
                            Text(trackTitle)
                                .font(.system(size: 10))
                                .foregroundStyle(VTheme.accent)
                                .lineLimit(1)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(isActive && isPlaying ? "暂停" : "播放")\(station.name)")
            .help(station.name)

            Button(action: toggleFavorite) {
                Image(systemName: isFavorite ? "heart.fill" : "heart")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(isFavorite ? VTheme.accent : VTheme.textSecondary)
                    .frame(width: 30, height: 34)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(isFavorite ? "取消收藏" : "收藏")\(station.name)")
            .help(isFavorite ? "取消收藏" : "收藏电台")
        }
        .padding(.horizontal, 10)
        .frame(height: 60)
        .background(isActive ? VTheme.accentSoft.opacity(0.65) : VTheme.surface, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(isActive ? VTheme.accent.opacity(0.45) : VTheme.stroke))
    }

    private var playbackSymbol: String {
        if isActive { return isPlaying ? "pause.fill" : "play.fill" }
        return "dot.radiowaves.left.and.right"
    }
}
