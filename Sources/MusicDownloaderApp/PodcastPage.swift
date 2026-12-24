import SwiftUI
import MusicCore

enum PodcastTab: String, CaseIterable, Identifiable {
    case discover
    case downloads
    case library

    var id: String { rawValue }

    var title: String {
        switch self {
        case .discover: return "发现"
        case .downloads: return "下载"
        case .library: return "资料库"
        }
    }

    var icon: String {
        switch self {
        case .discover: return "sparkle.magnifyingglass"
        case .downloads: return "arrow.down.circle"
        case .library: return "internaldrive"
        }
    }
}

private enum PodcastListTab: Hashable {
    case subscriptions
    case hot
    case source(PodcastSource)
}

private extension PodcastSource {
    var shortTitle: String {
        switch self {
        case .apple: return "Apple"
        case .ximalaya: return "喜马拉雅"
        case .lizhi: return "荔枝"
        case .lanting: return "懒人听书"
        case .rss: return "RSS"
        }
    }
}

struct PodcastPage: View {
    @EnvironmentObject private var vm: AppViewModel
    @EnvironmentObject private var player: PlayerService
    @ObservedObject var store: PodcastStore
    @ObservedObject var downloads: PodcastDownloadManager
    @ObservedObject var library: PodcastLibraryStore
    var directory: URL
    var onOpenDirectory: () -> Void

    @State private var tab: PodcastTab = .discover
    @State private var listTab: PodcastListTab = .subscriptions
    @State private var source: PodcastSource = .apple
    @State private var keyword = ""
    @State private var linkInput = ""
    @State private var resultsBySource: [PodcastSource: [PodcastShow]] = [:]
    @State private var recommendationsBySource: [PodcastSource: [PodcastShow]] = [:]
    @State private var recommendationLoading: Set<PodcastSource> = []
    @State private var activeShow: PodcastShow?
    @State private var activeEpisodes: [PodcastEpisode] = []
    @State private var isSearching = false
    @State private var isLoadingEpisodes = false
    @State private var message: String?
    @State private var messageTask: Task<Void, Never>?
    @State private var isSubscribing = false
    @State private var showSubscribePopover = false
    @State private var searchGeneration = 0
    @State private var pendingDelete: PodcastLibraryItem?
    @FocusState private var linkFocused: Bool

    private var keywordIsEmpty: Bool {
        keyword.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var isRecommendationMode: Bool {
        guard case .source = listTab else { return false }
        return keywordIsEmpty
    }

    private var results: [PodcastShow] {
        if isRecommendationMode {
            return recommendationsBySource[source] ?? []
        }
        return resultsBySource[source] ?? []
    }

    private var searchableSources: [PodcastSource] {
        PodcastSource.allCases.filter(\.supportsSearch)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header
            tabBar
            Group {
                switch tab {
                case .discover: discoverView
                case .downloads: downloadsView
                case .library: libraryView
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .padding(.horizontal, 26)
        .padding(.top, 22)
        .padding(.bottom, 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .onAppear {
            Task { await library.refresh(directory: directory) }
            if activeShow == nil, let first = store.subscriptions.first?.show {
                activeShow = first
                Task { await loadEpisodes(for: first) }
            }
            if store.subscriptions.isEmpty {
                listTab = .hot
                Task { await loadHot() }
            }
        }
        .onChange(of: directory) { _, newValue in
            Task { await library.refresh(directory: newValue, force: true) }
        }
        .onChange(of: keyword) { _, newValue in
            guard newValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  case .source(let current) = listTab else { return }
            if let cached = recommendationsBySource[current] {
                applyResults(cached)
            } else {
                Task { await loadRecommendations(for: current) }
            }
        }
        .onChange(of: message) { _, newValue in
            messageTask?.cancel()
            guard let newValue else { return }
            messageTask = Task { @MainActor in
                try? await Task.sleep(nanoseconds: 4_000_000_000)
                guard !Task.isCancelled, message == newValue else { return }
                message = nil
            }
        }
        .alert("删除播客文件？", isPresented: Binding(
            get: { pendingDelete != nil },
            set: { if !$0 { pendingDelete = nil } }
        ), presenting: pendingDelete) { item in
            Button("删除", role: .destructive) {
                library.remove(item)
                pendingDelete = nil
            }
            Button("取消", role: .cancel) { pendingDelete = nil }
        } message: { item in
            Text("将从磁盘删除「\(item.title)」，该操作不可撤销。")
        }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 14) {
            VStack(alignment: .leading, spacing: 5) {
                Text("播客")
                    .font(.system(size: 30, weight: .bold, design: .rounded))
                    .foregroundStyle(VTheme.textPrimary)
                Text("免登录播客与有声书 · 订阅、在线播放、离线下载")
                    .font(.system(size: 12.5))
                    .foregroundStyle(VTheme.textSecondary)
            }
            Spacer()
            if downloads.pendingBadge > 0 {
                HStack(spacing: 6) {
                    ProgressView()
                        .controlSize(.mini)
                        .tint(VTheme.accent)
                    Text("\(downloads.pendingBadge) 个下载任务")
                        .font(.system(size: 11))
                        .foregroundStyle(VTheme.textSecondary)
                }
            }
            Button("刷新订阅") {
                Task {
                    await store.refreshAllIfNeeded(force: true)
                    await library.refresh(directory: directory, force: true)
                    vm.showToast(store.message ?? "订阅已刷新")
                }
            }
            .buttonStyle(AccentButtonStyle(prominent: false))
            .disabled(store.subscriptions.isEmpty)
            Button("打开目录") { onOpenDirectory() }
                .buttonStyle(AccentButtonStyle(prominent: false))
        }
    }

    private var tabBar: some View {
        HStack(spacing: 8) {
            ForEach(PodcastTab.allCases) { item in
                tabChip(item)
            }
            Spacer(minLength: 0)
            if let message {
                Text(message)
                    .font(.system(size: 10.5))
                    .foregroundStyle(isErrorMessage(message) ? VTheme.danger : VTheme.textTertiary)
                    .lineLimit(1)
            }
        }
    }

    private func tabChip(_ item: PodcastTab) -> some View {
        let selected = tab == item
        let badge = item == .downloads ? downloads.pendingBadge : 0
        return Button {
            withAnimation(.easeInOut(duration: 0.16)) { tab = item }
            if item == .library {
                Task { await library.refresh(directory: directory, force: true) }
            }
        } label: {
            HStack(spacing: 7) {
                Image(systemName: item.icon)
                    .font(.system(size: 11))
                Text(item.title)
                    .font(.system(size: 12.5, weight: .semibold))
                if badge > 0 {
                    Text(badge > 99 ? "99+" : "\(badge)")
                        .font(.system(size: 9, weight: .bold, design: .rounded))
                        .foregroundStyle(Color(hex: 0x04211E))
                        .padding(.horizontal, 5)
                        .frame(minWidth: 15, minHeight: 15)
                        .background(Capsule().fill(VTheme.accent))
                }
            }
            .foregroundStyle(selected ? VTheme.accent : VTheme.textSecondary)
            .padding(.horizontal, 13)
            .frame(height: 32)
            .background(
                Capsule().fill(selected ? VTheme.accentSoft : VTheme.surfaceRaised.opacity(0.7))
            )
            .overlay(
                Capsule().stroke(selected ? VTheme.accent.opacity(0.5) : VTheme.stroke, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }

    // MARK: - Discover

    private var discoverView: some View {
        VStack(spacing: 12) {
            searchCard
            contentColumns
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private var searchCard: some View {
        GlassCard(padding: 14) {
            HStack(spacing: 10) {
                HStack(spacing: 9) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 13))
                        .foregroundStyle(VTheme.textTertiary)
                    TextField("搜索播客节目，如「忽左忽右」「故事」…", text: $keyword)
                        .textFieldStyle(.plain)
                        .font(.system(size: 13))
                        .foregroundStyle(VTheme.textPrimary)
                        .onSubmit { runSearch() }
                    if isSearching {
                        ProgressView().controlSize(.mini).tint(VTheme.accent)
                    }
                }
                .padding(.horizontal, 12)
                .frame(height: 40)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(VTheme.surfaceRaised)
                )

                Button("搜索") { runSearch() }
                    .buttonStyle(AccentButtonStyle(prominent: true))
                    .disabled(isSearching || keyword.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                Button {
                    showSubscribePopover = true
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "link")
                            .font(.system(size: 11, weight: .semibold))
                        Text("订阅链接")
                    }
                }
                .buttonStyle(AccentButtonStyle(prominent: false))
                .popover(isPresented: $showSubscribePopover, arrowEdge: .bottom) {
                    subscribePopover
                }
                .help("粘贴 RSS / 专辑链接订阅")
            }
        }
    }

    private var subscribePopover: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("订阅播客链接")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(VTheme.textPrimary)
            Text("支持 RSS 地址、Apple Podcasts / 喜马拉雅专辑链接，或单集 ID。")
                .font(.system(size: 10.5))
                .foregroundStyle(VTheme.textTertiary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                Image(systemName: "link")
                    .font(.system(size: 12))
                    .foregroundStyle(VTheme.textTertiary)
                TextField("粘贴链接或单集 ID", text: $linkInput)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
                    .foregroundStyle(VTheme.textPrimary)
                    .focused($linkFocused)
                    .onSubmit { subscribeLink() }
                if isSubscribing {
                    ProgressView().controlSize(.mini).tint(VTheme.accent)
                }
            }
            .padding(.horizontal, 11)
            .frame(height: 34)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(VTheme.surfaceRaised)
            )
            HStack(spacing: 8) {
                Spacer(minLength: 0)
                Button("取消") { showSubscribePopover = false }
                    .buttonStyle(AccentButtonStyle(prominent: false))
                Button("订阅") { subscribeLink() }
                    .buttonStyle(AccentButtonStyle(prominent: true))
                    .disabled(isSubscribing || linkInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(14)
        .frame(width: 380)
        .background(VTheme.surface)
        .onAppear { linkFocused = true }
    }

    private var contentColumns: some View {
        HStack(alignment: .top, spacing: 12) {
            showList
            episodePanel
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .frame(minHeight: 460)
    }

    private var listTabTitle: String {
        switch listTab {
        case .subscriptions: return "订阅节目"
        case .hot: return "热门播客推荐"
        case .source: return isRecommendationMode ? "\(source.shortTitle) 热门推荐" : "搜索结果"
        }
    }

    private var listCount: Int {
        switch listTab {
        case .subscriptions: return store.subscriptions.count
        case .hot: return store.hotShows.count
        case .source: return results.count
        }
    }

    private var showList: some View {
        GlassCard(padding: 14) {
            VStack(alignment: .leading, spacing: 10) {
                listTabBar
                Divider().overlay(VTheme.stroke)
                HStack(spacing: 8) {
                    Text(listTabTitle)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(VTheme.textPrimary)
                    Spacer(minLength: 0)
                    if listTab == .hot || isRecommendationMode {
                        Button {
                            Task { await refreshCurrentList() }
                        } label: {
                            Image(systemName: "arrow.clockwise")
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundStyle(VTheme.textSecondary)
                        }
                        .buttonStyle(.plain)
                        .disabled(isCurrentListLoading)
                        .help(listTab == .hot ? "刷新热门榜单" : "刷新平台推荐")
                    }
                    Text("\(listCount)")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(VTheme.textTertiary)
                }
                listBody
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .frame(width: 380)
        .frame(minHeight: 460, maxHeight: .infinity)
    }

    private var listTabBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                listTabChip(.subscriptions, title: "我的订阅", badge: store.totalUnseen)
                listTabChip(.hot, title: "热门")
                ForEach(searchableSources) { item in
                    listTabChip(.source(item), title: item.shortTitle)
                }
                Spacer(minLength: 0)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func listTabChip(_ item: PodcastListTab, title: String, badge: Int = 0) -> some View {
        let selected = listTab == item
        return Button {
            selectListTab(item)
        } label: {
            HStack(spacing: 5) {
                Text(title)
                    .font(.system(size: 11.5, weight: selected ? .semibold : .regular))
                if badge > 0 {
                    Text(badge > 99 ? "99+" : "\(badge)")
                        .font(.system(size: 8.5, weight: .bold, design: .rounded))
                        .foregroundStyle(selected ? Color(hex: 0x04211E) : VTheme.accent)
                        .padding(.horizontal, 4)
                        .frame(minWidth: 13, minHeight: 13)
                        .background(
                            Capsule().fill(
                                selected
                                    ? AnyShapeStyle(Color(hex: 0x04211E).opacity(0.2))
                                    : AnyShapeStyle(VTheme.accentSoft)
                            )
                        )
                }
            }
            .foregroundStyle(selected ? Color(hex: 0x04211E) : VTheme.textSecondary)
            .padding(.horizontal, 9)
            .frame(height: 26)
            .background(
                Capsule().fill(
                    selected ? AnyShapeStyle(VTheme.accentGradient) : AnyShapeStyle(VTheme.surfaceRaised)
                )
            )
            .overlay(
                Capsule().stroke(selected ? Color.clear : VTheme.stroke, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var listBody: some View {
        switch listTab {
        case .subscriptions:
            if store.subscriptions.isEmpty {
                emptyState(
                    icon: "dot.radiowaves.left.and.right",
                    title: "还没有订阅节目",
                    caption: "搜索节目并在右侧订阅，或点击「订阅链接」粘贴 RSS 地址。"
                )
            } else {
                ScrollView {
                    LazyVStack(spacing: 6) {
                        ForEach(store.subscriptions) { subscription in
                            subscriptionRow(subscription)
                        }
                    }
                    .padding(.bottom, 4)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        case .hot:
            if store.hotShows.isEmpty {
                if store.isLoadingHot {
                    VStack(spacing: 8) {
                        ProgressView().controlSize(.small).tint(VTheme.accent)
                        Text("正在获取热门播客榜单…")
                            .font(.system(size: 11))
                            .foregroundStyle(VTheme.textTertiary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    emptyState(
                        icon: "flame",
                        title: "热门播客暂时不可用",
                        caption: "点击标题旁的刷新按钮重试，或直接搜索节目。"
                    )
                }
            } else {
                ScrollView {
                    LazyVStack(spacing: 6) {
                        ForEach(Array(store.hotShows.enumerated()), id: \.element.id) { index, show in
                            hotShowRow(show, rank: index + 1)
                        }
                    }
                    .padding(.bottom, 4)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        case .source:
            if recommendationLoading.contains(source), results.isEmpty {
                VStack(spacing: 8) {
                    ProgressView().controlSize(.small).tint(VTheme.accent)
                    Text("正在获取 \(source.displayName) 热门推荐…")
                        .font(.system(size: 11))
                        .foregroundStyle(VTheme.textTertiary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if results.isEmpty {
                emptyState(
                    icon: isRecommendationMode ? "flame" : "sparkle.magnifyingglass",
                    title: isRecommendationMode
                        ? "暂无推荐节目"
                        : (isSearching ? "正在搜索…" : "输入关键词开始搜索"),
                    caption: isRecommendationMode
                        ? source.searchHint
                        : (isSearching ? "正在从 \(source.displayName) 获取结果" : source.searchHint)
                )
            } else {
                ScrollView {
                    LazyVStack(spacing: 6) {
                        ForEach(results) { show in
                            showRow(show)
                        }
                    }
                    .padding(.bottom, 4)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private func emptyState(icon: String, title: String, caption: String) -> some View {
        VStack(spacing: 8) {
            Spacer(minLength: 0)
            Image(systemName: icon)
                .font(.system(size: 28, weight: .light))
                .foregroundStyle(VTheme.textTertiary.opacity(0.75))
            Text(title)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(VTheme.textSecondary)
            Text(caption)
                .font(.system(size: 10.5))
                .foregroundStyle(VTheme.textTertiary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 18)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func selectListTab(_ item: PodcastListTab) {
        guard listTab != item else { return }
        message = nil
        withAnimation(.easeInOut(duration: 0.15)) { listTab = item }
        if item == .hot {
            Task { await loadHot() }
            return
        }
        guard case .source(let newSource) = item else { return }
        source = newSource
        if keywordIsEmpty {
            if let cached = recommendationsBySource[newSource] {
                applyResults(cached)
            } else {
                activeShow = nil
                activeEpisodes = []
                Task { await loadRecommendations(for: newSource) }
            }
        } else if let cached = resultsBySource[newSource] {
            applyResults(cached)
        } else {
            runSearch()
        }
    }

    private func applyResults(_ found: [PodcastShow]) {
        guard let first = found.first else {
            activeShow = nil
            activeEpisodes = []
            return
        }
        guard activeShow?.id != first.id else { return }
        activeShow = first
        Task { await loadEpisodes(for: first) }
    }

    private func showRow(_ show: PodcastShow) -> some View {
        let selected = activeShow?.id == show.id
        let subscribed = store.isSubscribed(show)
        return Button {
            message = nil
            activeShow = show
            Task { await loadEpisodes(for: show) }
        } label: {
            HStack(spacing: 10) {
                CoverArtView(url: show.coverURL, size: 46, radius: 8)
                VStack(alignment: .leading, spacing: 3) {
                    Text(show.title)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(VTheme.textPrimary)
                        .lineLimit(1)
                    Text(show.author.isEmpty ? show.source.displayName : show.author)
                        .font(.system(size: 10))
                        .foregroundStyle(VTheme.textTertiary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
                if subscribed {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(VTheme.accent)
                }
            }
            .padding(7)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(selected ? VTheme.accentSoft : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func hotShowRow(_ show: PodcastShow, rank: Int) -> some View {
        let selected = activeShow?.id == show.id
        let subscribed = store.isSubscribed(show)
        return Button {
            message = nil
            activeShow = show
            Task { await loadEpisodes(for: show) }
        } label: {
            HStack(spacing: 10) {
                Text("\(rank)")
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                    .foregroundStyle(rank <= 3 ? VTheme.accent : VTheme.textTertiary)
                    .frame(minWidth: 20, alignment: .trailing)
                CoverArtView(url: show.coverURL, size: 46, radius: 8)
                VStack(alignment: .leading, spacing: 3) {
                    Text(show.title)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(VTheme.textPrimary)
                        .lineLimit(1)
                    Text(show.author.isEmpty ? show.source.displayName : show.author)
                        .font(.system(size: 10))
                        .foregroundStyle(VTheme.textTertiary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
                if subscribed {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(VTheme.accent)
                }
            }
            .padding(7)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(selected ? VTheme.accentSoft : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func subscriptionRow(_ subscription: PodcastSubscription) -> some View {
        let selected = activeShow?.id == subscription.show.id
        let unseen = store.unseenCount(showID: subscription.show.showID)
        return Button {
            message = nil
            activeShow = subscription.show
            Task { await loadEpisodes(for: subscription.show) }
        } label: {
            HStack(spacing: 10) {
                CoverArtView(url: subscription.show.coverURL, size: 46, radius: 8)
                VStack(alignment: .leading, spacing: 3) {
                    Text(subscription.show.title)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(VTheme.textPrimary)
                        .lineLimit(1)
                    Text("\(subscription.episodes.count) 集 · \(subscription.show.author)")
                        .font(.system(size: 10))
                        .foregroundStyle(VTheme.textTertiary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
                if store.refreshingShowIDs.contains(subscription.show.showID) {
                    ProgressView().controlSize(.mini).tint(VTheme.accent)
                } else if unseen > 0 {
                    Text("\(unseen)")
                        .font(.system(size: 9, weight: .bold, design: .rounded))
                        .foregroundStyle(Color(hex: 0x04211E))
                        .padding(.horizontal, 5)
                        .frame(minWidth: 15, minHeight: 15)
                        .background(Capsule().fill(VTheme.accent))
                }
            }
            .padding(7)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(selected ? VTheme.accentSoft : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var episodePanel: some View {
        GlassCard(padding: 14) {
            VStack(alignment: .leading, spacing: 10) {
                if let show = activeShow {
                    HStack(spacing: 12) {
                        CoverArtView(url: show.coverURL, size: 58, radius: 10)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(show.title)
                                .font(.system(size: 15, weight: .bold))
                                .foregroundStyle(VTheme.textPrimary)
                                .lineLimit(1)
                            Text(show.author.isEmpty ? show.source.displayName : show.author)
                                .font(.system(size: 11))
                                .foregroundStyle(VTheme.textSecondary)
                            if !show.summary.isEmpty {
                                Text(show.summary)
                                    .font(.system(size: 10))
                                    .foregroundStyle(VTheme.textTertiary)
                                    .lineLimit(2)
                            }
                        }
                        Spacer(minLength: 0)
                        if store.isSubscribed(show) {
                            Button("取消订阅") {
                                store.unsubscribe(showID: show.showID)
                                message = "已取消订阅"
                            }
                            .buttonStyle(AccentButtonStyle(prominent: false))
                            Button("刷新") {
                                Task {
                                    let added = await store.refresh(showID: show.showID)
                                    activeEpisodes = store.episodes(showID: show.showID)
                                    message = added > 0 ? "新增 \(added) 集" : "已是最新"
                                }
                            }
                            .buttonStyle(AccentButtonStyle(prominent: false))
                        } else {
                            Button("订阅") { subscribe(show) }
                                .buttonStyle(AccentButtonStyle(prominent: true))
                                .disabled(isLoadingEpisodes)
                        }
                    }

                    Divider().overlay(VTheme.stroke)

                    HStack(spacing: 8) {
                        Text("\(activeEpisodes.count) 集")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(VTheme.textTertiary)
                        Spacer()
                        if activeEpisodes.contains(where: { $0.isFree }) {
                            Button("下载全部免费单集") {
                                let added = downloads.enqueue(
                                    activeEpisodes.filter(\.isFree),
                                    showTitle: show.title,
                                    directory: vm.podcastDirectory
                                )
                                vm.showToast(added > 0 ? "已加入 \(added) 个播客下载任务" : "没有新增下载任务")
                            }
                            .buttonStyle(AccentButtonStyle(prominent: false))
                        }
                    }

                    if isLoadingEpisodes {
                        HStack(spacing: 8) {
                            ProgressView().controlSize(.small).tint(VTheme.accent)
                            Text("正在加载单集…")
                                .font(.system(size: 11))
                                .foregroundStyle(VTheme.textTertiary)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else if activeEpisodes.isEmpty {
                        emptyState(
                            icon: "waveform.slash",
                            title: "没有可播放的单集",
                            caption: "该节目可能没有公开 RSS，或仅包含会员内容。"
                        )
                    } else {
                        ScrollView {
                            LazyVStack(spacing: 4) {
                                ForEach(Array(activeEpisodes.enumerated()), id: \.element.id) { index, episode in
                                    episodeRow(episode, index: index, show: show)
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                } else {
                    VStack(spacing: 10) {
                        Image(systemName: "mic.circle")
                            .font(.system(size: 40, weight: .light))
                            .foregroundStyle(VTheme.textTertiary)
                        Text("选择左侧节目查看单集")
                            .font(.system(size: 12))
                            .foregroundStyle(VTheme.textTertiary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func episodeRow(_ episode: PodcastEpisode, index: Int, show: PodcastShow) -> some View {
        let progress = store.progress(for: episode)
        let playing = player.currentItem?.episode?.id == episode.id
        return HStack(spacing: 10) {
            Button {
                play(episode, show: show, episodes: activeEpisodes, index: index)
            } label: {
                Image(systemName: playing && player.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                    .font(.system(size: 21))
                    .foregroundStyle(playing ? VTheme.accent : VTheme.textSecondary)
            }
            .buttonStyle(.plain)
            .help(playing ? "暂停/继续" : "播放")

            VStack(alignment: .leading, spacing: 3) {
                Text(episode.title)
                    .font(.system(size: 12, weight: playing ? .semibold : .regular))
                    .foregroundStyle(VTheme.textPrimary)
                    .lineLimit(2)
                HStack(spacing: 8) {
                    if !episode.publishedText.isEmpty {
                        Text(episode.publishedText)
                    }
                    Text(episode.displayDuration)
                    if episode.isFree {
                        Text("免费")
                            .foregroundStyle(VTheme.accent)
                    } else {
                        Text("会员")
                            .foregroundStyle(VTheme.warning)
                    }
                    if let progress, progress.position > 5, !progress.finished {
                        Text("上次 \(timeText(progress.position))")
                            .foregroundStyle(VTheme.accent)
                    }
                }
                .font(.system(size: 9.5))
                .foregroundStyle(VTheme.textTertiary)
                if let progress, progress.fraction > 0, !progress.finished {
                    ProgressView(value: progress.fraction)
                        .progressViewStyle(.linear)
                        .tint(VTheme.accent)
                        .frame(height: 2)
                }
            }
            Spacer(minLength: 0)
            if let progress, progress.finished {
                Image(systemName: "checkmark.circle")
                    .font(.system(size: 11))
                    .foregroundStyle(VTheme.accent.opacity(0.7))
            }
            Button {
                download(episode, show: show)
            } label: {
                Image(systemName: "arrow.down.circle")
                    .font(.system(size: 16))
                    .foregroundStyle(episode.isFree ? VTheme.textSecondary : VTheme.textTertiary)
            }
            .buttonStyle(.plain)
            .disabled(!episode.isFree)
            .help(episode.isFree ? "下载到播客目录" : "会员单集不提供下载")
        }
        .padding(.vertical, 7)
        .padding(.horizontal, 6)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(playing ? VTheme.accentSoft.opacity(0.7) : Color.clear)
        )
    }

    // MARK: - Downloads

    private var downloadsView: some View {
        GlassCard(padding: 16) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("播客下载")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(VTheme.textPrimary)
                    Text("\(downloads.tasks.count) 个任务")
                        .font(.system(size: 10.5))
                        .foregroundStyle(VTheme.textTertiary)
                    Spacer()
                    if downloads.tasks.contains(where: { $0.state == .finished || $0.state == .failed }) {
                        Button("清理已完成") { downloads.clearFinished() }
                            .buttonStyle(AccentButtonStyle(prominent: false))
                    }
                    Button("打开目录") { onOpenDirectory() }
                        .buttonStyle(AccentButtonStyle(prominent: false))
                }
                Text(directory.path)
                    .font(.system(size: 10.5))
                    .foregroundStyle(VTheme.textTertiary)
                    .lineLimit(1)
                    .truncationMode(.middle)

                if downloads.tasks.isEmpty {
                    emptyHint("还没有播客下载任务。在「发现」中搜索节目，选择单集下载。")
                        .frame(maxWidth: .infinity, minHeight: 180)
                } else {
                    ScrollView {
                        LazyVStack(spacing: 6) {
                            ForEach(downloads.tasks.sorted(by: { $0.addedAt > $1.addedAt })) { task in
                                downloadRow(task)
                            }
                        }
                    }
                }
            }
        }
    }

    private func downloadRow(_ task: PodcastDownloadTask) -> some View {
        HStack(spacing: 10) {
            CoverArtView(url: task.episode.coverURL, size: 40, radius: 7)
            VStack(alignment: .leading, spacing: 3) {
                Text(task.episode.title)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(VTheme.textPrimary)
                    .lineLimit(1)
                HStack(spacing: 8) {
                    Text(task.showTitle)
                    Text(stateText(task.state))
                        .foregroundStyle(stateColor(task.state))
                    if let message = task.message, !message.isEmpty {
                        Text(message)
                            .lineLimit(1)
                            .foregroundStyle(message.contains("失败") || message.contains("取消") ? VTheme.danger : VTheme.textTertiary)
                    }
                }
                .font(.system(size: 9.5))
                .foregroundStyle(VTheme.textTertiary)
            }
            Spacer(minLength: 0)
            switch task.state {
            case .queued, .downloading:
                ProgressView().controlSize(.mini).tint(VTheme.accent)
                Button("取消") { downloads.cancel(task.id) }
                    .buttonStyle(AccentButtonStyle(prominent: false))
            case .failed:
                Button("重试") { downloads.retry(task.id) }
                    .buttonStyle(AccentButtonStyle(prominent: false))
            case .finished:
                if let path = task.filePath {
                    Button("播放") {
                        player.setQueue(
                            items: [PlaybackItem.podcast(task.episode, localURL: URL(fileURLWithPath: path))],
                            startAt: 0
                        )
                    }
                    .buttonStyle(AccentButtonStyle(prominent: false))
                }
            }
            Button {
                downloads.remove(task.id)
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(VTheme.textTertiary)
            }
            .buttonStyle(.plain)
        }
        .padding(8)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(VTheme.surfaceRaised.opacity(0.6))
        )
    }

    private func stateText(_ state: PodcastDownloadState) -> String {
        switch state {
        case .queued: return "排队中"
        case .downloading: return "下载中"
        case .finished: return "已完成"
        case .failed: return "失败"
        }
    }

    private func stateColor(_ state: PodcastDownloadState) -> Color {
        switch state {
        case .finished: return VTheme.accent
        case .failed: return VTheme.danger
        default: return VTheme.textTertiary
        }
    }

    // MARK: - Library

    private var libraryView: some View {
        GlassCard(padding: 16) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("播客资料库")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(VTheme.textPrimary)
                    Text("\(library.items.count) 个文件")
                        .font(.system(size: 10.5))
                        .foregroundStyle(VTheme.textTertiary)
                    Spacer()
                    if library.isScanning {
                        ProgressView().controlSize(.mini).tint(VTheme.accent)
                    }
                    Button("重新扫描") {
                        Task { await library.refresh(directory: directory, force: true) }
                    }
                    .buttonStyle(AccentButtonStyle(prominent: false))
                    Button("打开目录") { onOpenDirectory() }
                        .buttonStyle(AccentButtonStyle(prominent: false))
                }
                if library.items.isEmpty {
                    emptyHint("播客目录中还没有音频文件。下载完成后会自动出现在这里。")
                        .frame(maxWidth: .infinity, minHeight: 180)
                } else {
                    ScrollView {
                        LazyVStack(spacing: 6) {
                            ForEach(library.items) { item in
                                libraryRow(item)
                            }
                        }
                    }
                }
            }
        }
    }

    private func libraryRow(_ item: PodcastLibraryItem) -> some View {
        HStack(spacing: 10) {
            CoverArtView(url: nil, image: item.artwork, size: 42, radius: 7)
            VStack(alignment: .leading, spacing: 3) {
                Text(item.title)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(VTheme.textPrimary)
                    .lineLimit(1)
                Text([item.show, item.author, item.durationText].filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.system(size: 9.5))
                    .foregroundStyle(VTheme.textTertiary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            Button {
                playLibraryItem(item)
            } label: {
                Image(systemName: "play.circle.fill")
                    .font(.system(size: 19))
                    .foregroundStyle(VTheme.accent)
            }
            .buttonStyle(.plain)
            Button {
                NSWorkspace.shared.activateFileViewerSelecting([item.url])
            } label: {
                Image(systemName: "folder")
                    .font(.system(size: 13))
                    .foregroundStyle(VTheme.textSecondary)
            }
            .buttonStyle(.plain)
            .help("在 Finder 中显示")
            Button {
                pendingDelete = item
            } label: {
                Image(systemName: "trash")
                    .font(.system(size: 12))
                    .foregroundStyle(VTheme.textTertiary)
            }
            .buttonStyle(.plain)
            .help("删除文件")
        }
        .padding(8)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(VTheme.surfaceRaised.opacity(0.6))
        )
    }

    // MARK: - Actions

    private func runSearch() {
        let term = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty else { return }
        message = nil
        let requestedSource = source
        listTab = .source(requestedSource)
        searchGeneration += 1
        let generation = searchGeneration
        isSearching = true
        Task {
            do {
                let found = try await PodcastClient.shared.searchShows(
                    source: requestedSource,
                    keyword: term,
                    limit: 12
                )
                guard generation == searchGeneration else { return }
                isSearching = false
                resultsBySource[requestedSource] = found
                guard listTab == .source(requestedSource) else { return }
                applyResults(found)
                if found.isEmpty {
                    message = "没有找到节目，试试其他关键词。"
                }
            } catch {
                guard generation == searchGeneration else { return }
                isSearching = false
                resultsBySource[requestedSource] = []
                guard listTab == .source(requestedSource) else { return }
                activeShow = nil
                activeEpisodes = []
                message = error.localizedDescription
            }
        }
    }

    private func subscribeLink() {
        let value = linkInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty, !isSubscribing else { return }
        isSubscribing = true
        message = nil
        Task {
            do {
                let show = try await store.subscribe(urlString: value)
                isSubscribing = false
                linkInput = ""
                showSubscribePopover = false
                listTab = .subscriptions
                activeShow = show
                activeEpisodes = store.episodes(showID: show.showID)
                vm.showToast("已订阅「\(show.title)」，共 \(activeEpisodes.count) 集")
            } catch {
                isSubscribing = false
                message = error.localizedDescription
            }
        }
    }

    private func subscribe(_ show: PodcastShow) {
        guard !isSubscribing else { return }
        isSubscribing = true
        Task {
            let subscribed = await store.toggleSubscription(show)
            isSubscribing = false
            message = subscribed ? "已订阅「\(show.title)」" : "已取消订阅"
            if subscribed {
                activeEpisodes = store.episodes(showID: show.showID)
            }
        }
    }

    private var isCurrentListLoading: Bool {
        if listTab == .hot {
            return store.isLoadingHot
        }
        return recommendationLoading.contains(source)
    }

    private func refreshCurrentList() async {
        if listTab == .hot {
            await loadHot(force: true)
        } else if case .source(let current) = listTab {
            await loadRecommendations(for: current, force: true)
        }
    }

    private func loadRecommendations(for newSource: PodcastSource, force: Bool = false) async {
        guard newSource != .rss else { return }
        if !force, recommendationsBySource[newSource] != nil {
            if keywordIsEmpty, case .source(let current) = listTab, current == newSource {
                applyResults(recommendationsBySource[newSource] ?? [])
            }
            return
        }
        guard recommendationLoading.insert(newSource).inserted else { return }
        defer { recommendationLoading.remove(newSource) }
        do {
            let shows = try await PodcastClient.shared.recommendedShows(source: newSource, limit: 18)
            recommendationsBySource[newSource] = shows
            guard keywordIsEmpty, case .source(let current) = listTab, current == newSource else { return }
            applyResults(shows)
        } catch {
            if recommendationsBySource[newSource] == nil {
                recommendationsBySource[newSource] = []
            }
            guard case .source(let current) = listTab, current == newSource else { return }
            message = error.localizedDescription
        }
    }

    private func loadHot(force: Bool = false) async {
        await store.loadHotShows(force: force)
        if activeShow == nil, let first = store.hotShows.first {
            activeShow = first
            await loadEpisodes(for: first)
        }
    }

    private func loadEpisodes(for show: PodcastShow) async {
        if let subscription = store.subscription(showID: show.showID) {
            activeEpisodes = subscription.episodes
            store.markSeen(showID: show.showID)
            if activeEpisodes.isEmpty {
                _ = await store.refresh(showID: show.showID)
                activeEpisodes = store.episodes(showID: show.showID)
            }
            return
        }
        isLoadingEpisodes = true
        defer { isLoadingEpisodes = false }
        do {
            activeEpisodes = try await PodcastClient.shared.episodes(show: show)
        } catch {
            activeEpisodes = []
            message = error.localizedDescription
        }
    }

    private func play(_ episode: PodcastEpisode, show: PodcastShow, episodes: [PodcastEpisode], index: Int) {
        if player.currentItem?.episode?.id == episode.id {
            player.togglePlayPause()
            return
        }
        store.recordPlay(episode)
        store.markSeen(showID: show.showID)
        player.setQueue(
            episodes: episodes,
            startAt: index,
            progress: { [weak store] item in store?.progress(for: item)?.position }
        )
    }

    private func download(_ episode: PodcastEpisode, show: PodcastShow) {
        let added = downloads.enqueue(episode, showTitle: show.title, directory: vm.podcastDirectory)
        vm.showToast(added ? "已加入播客下载：\(episode.title)" : "该单集已在下载任务中")
    }

    private func playLibraryItem(_ item: PodcastLibraryItem) {
        let episode = PodcastEpisode(
            showID: "local-\(item.id)",
            showTitle: item.show,
            source: .rss,
            guid: item.id,
            title: item.title,
            author: item.author
        )
        player.setQueue(
            items: [PlaybackItem.podcast(episode, localURL: item.url, artwork: item.artwork)],
            startAt: 0
        )
    }

    private func timeText(_ seconds: Double) -> String {
        let total = Int(seconds)
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        return hours > 0 ? String(format: "%d:%02d:%02d", hours, minutes, total % 60)
            : String(format: "%d:%02d", minutes, total % 60)
    }

    private func emptyHint(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 11))
            .foregroundStyle(VTheme.textTertiary)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 24)
    }

    private func isErrorMessage(_ text: String) -> Bool {
        ["失败", "错误", "没有", "无法", "拦截", "登录", "异常", "越界", "缺少"]
            .contains { text.contains($0) }
    }
}