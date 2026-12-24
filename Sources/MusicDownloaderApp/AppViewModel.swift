import SwiftUI
import AppKit
import MusicCore

struct AppAlert: Identifiable {
    let id = UUID()
    var title: String
    var message: String
}

struct DownloadCue: Equatable {
    let id = UUID()
    let added: Int
}

enum SearchTab: String, CaseIterable, Identifiable {
    case songs = "歌曲"
    case playlists = "歌单"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .songs: return "music.note"
        case .playlists: return "music.note.list"
        }
    }
}

@MainActor
final class AppViewModel: ObservableObject {
    @Published var sources: Set<MusicSource> = AppPreferences.enabledSources {
        didSet { AppPreferences.enabledSources = sources }
    }
    @Published var perSourceLimit: Int = AppPreferences.perSourceLimit {
        didSet { AppPreferences.perSourceLimit = perSourceLimit }
    }
    @Published var saveDirectory: URL = AppPreferences.saveDirectory {
        didSet { AppPreferences.saveDirectory = saveDirectory }
    }
    @Published var autoEmbedTags: Bool = AppPreferences.autoEmbedTags {
        didSet { AppPreferences.autoEmbedTags = autoEmbedTags }
    }
    @Published var embedLyrics: Bool = AppPreferences.embedLyrics {
        didSet { AppPreferences.embedLyrics = embedLyrics }
    }
    @Published var crossSourceFallback: Bool = AppPreferences.crossSourceFallback {
        didSet { AppPreferences.crossSourceFallback = crossSourceFallback }
    }
    @Published var preferLossless: Bool = AppPreferences.preferLossless {
        didSet { AppPreferences.preferLossless = preferLossless }
    }
    @Published var podcastDirectory: URL = AppPreferences.podcastDirectory {
        didSet { AppPreferences.podcastDirectory = podcastDirectory }
    }
    @Published var podcastAutoRefresh: Bool = AppPreferences.podcastAutoRefresh {
        didSet { AppPreferences.podcastAutoRefresh = podcastAutoRefresh }
    }
    @Published var searchTab: SearchTab = .songs
    @Published var keyword: String = ""
    @Published var searchSource: MusicSource? = AppPreferences.searchSource

    @Published var songs: [Song] = []
    @Published var playlistResults: [OnlinePlaylist] = []
    @Published var playlistSearchFailures: [OnlinePlaylistPlatform: String] = [:]
    @Published var sortOrder: [KeyPathComparator<Song>] = []
    @Published var selection: Set<String> = []
    @Published var checkedIDs: Set<String> = []

    @Published var isSearching = false
    @Published var busyMessage = ""
    @Published var busyDetail = ""

    @Published var alert: AppAlert?
    @Published var toast: String?
    @Published var downloadCue: DownloadCue?
    @Published private(set) var downloadPulse = 0

    @Published var qishuiAccount: QishuiAccount?
    @Published var isQishuiChecking = false

    let downloads = DownloadManager()
    weak var playlistTasks: PlaylistTaskCenter?

    private var searchTask: Task<Void, Never>?
    private var toastTask: Task<Void, Never>?
    private var downloadCueTask: Task<Void, Never>?
    private var searchGeneration = 0
    private var songQuery = ""
    private var playlistQuery = ""

    var sortedSongs: [Song] {
        sortOrder.isEmpty ? songs : songs.sorted(using: sortOrder)
    }

    var isBusy: Bool { isSearching }

    var checkedSongs: [Song] {
        songs.filter { checkedIDs.contains($0.id) }
    }

    var checkedCount: Int { checkedSongs.count }

    var orderedSources: [MusicSource] {
        MusicSource.allCases
            .filter { sources.contains($0) }
            .sorted { $0.sortIndex < $1.sortIndex }
    }

    /// 选中的单一音源在设置里被关闭时，回退到第一个已启用源。
    var activeSearchSource: MusicSource? {
        guard let searchSource else { return nil }
        if sources.contains(searchSource) { return searchSource }
        return orderedSources.first
    }

    /// 搜索结果使用的音源：单源模式下只搜该源，nil 表示全部启用源。
    func searchSources(for source: MusicSource?) -> [MusicSource] {
        guard let source else { return orderedSources }
        return sources.contains(source) ? [source] : []
    }

    func setSourceGroup(_ group: SourceGroup, enabled: Bool) {
        var next = sources
        for source in SourceCatalog.sources(in: group) {
            if enabled {
                next.insert(source)
            } else {
                next.remove(source)
            }
        }
        sources = next
    }

    func isSourceGroupFullyEnabled(_ group: SourceGroup) -> Bool {
        let members = SourceCatalog.sources(in: group)
        return !members.isEmpty && members.allSatisfy { sources.contains($0) }
    }

    func isChecked(_ id: String) -> Bool {
        checkedIDs.contains(id)
    }

    func setChecked(_ id: String, _ value: Bool) {
        if value {
            checkedIDs.insert(id)
        } else {
            checkedIDs.remove(id)
        }
    }

    func checkBinding(for id: String) -> Binding<Bool> {
        Binding(
            get: { [weak self] in self?.checkedIDs.contains(id) ?? false },
            set: { [weak self] value in self?.setChecked(id, value) }
        )
    }

    func selectAll() {
        checkedIDs = Set(songs.map(\.id))
    }

    func deselectAll() {
        checkedIDs.removeAll()
    }

    func song(withID id: String) -> Song? {
        songs.first { $0.id == id }
    }

    func chooseSaveDirectory() {
        let panel = NSOpenPanel()
        panel.title = "选择保存/导出目录"
        panel.prompt = "选择"
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = true
        panel.directoryURL = saveDirectory
        if panel.runModal() == .OK, let url = panel.url {
            saveDirectory = url
        }
    }

    func revealSaveDirectory() {
        try? FileManager.default.createDirectory(at: saveDirectory, withIntermediateDirectories: true)
        NSWorkspace.shared.activateFileViewerSelecting([saveDirectory])
    }

    func choosePodcastDirectory() {
        let panel = NSOpenPanel()
        panel.title = "选择播客保存目录"
        panel.prompt = "选择"
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = true
        panel.directoryURL = podcastDirectory
        if panel.runModal() == .OK, let url = panel.url {
            podcastDirectory = url
        }
    }

    func revealPodcastDirectory() {
        try? FileManager.default.createDirectory(at: podcastDirectory, withIntermediateDirectories: true)
        NSWorkspace.shared.activateFileViewerSelecting([podcastDirectory])
    }

    func beginSearch() {
        let trimmed = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            alert = AppAlert(title: "提示", message: "请输入你要搜索的关键词。")
            return
        }
        guard !isBusy else { return }

        switch searchTab {
        case .songs:
            guard !sources.isEmpty else {
                alert = AppAlert(title: "提示", message: "请至少选择一个音乐来源！")
                return
            }
            songQuery = trimmed
            startSongSearch(trimmed)
        case .playlists:
            playlistQuery = trimmed
            startPlaylistSearch(trimmed)
        }
    }

    func searchRadioTrack(_ track: InternetRadioTrack) {
        searchTab = .songs
        keyword = track.searchQuery
        applySearchResults([])
        startSongSearch(keyword)
    }

    /// 切换音源时即使上一次搜索还没结束也立即重启，旧请求的结果按代际丢弃。
    func selectSearchSource(_ source: MusicSource?) {
        searchSource = source
        AppPreferences.searchSource = source
        let trimmed = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, searchTab == .songs else { return }
        startSongSearch(trimmed)
    }

    private func startSongSearch(_ query: String) {
        guard !sources.isEmpty else {
            alert = AppAlert(title: "提示", message: "请至少选择一个音乐来源！")
            return
        }
        searchGeneration += 1
        let generation = searchGeneration
        searchTask?.cancel()
        songQuery = query
        isSearching = true
        busyMessage = "正在搜索音乐，请稍候…"
        busyDetail = activeSearchSource?.displayName ?? ""
        let searchSources = searchSources(for: activeSearchSource)
        searchTask = Task { [weak self] in
            await self?.runSearch(query, sources: searchSources, generation: generation)
        }
    }

    private func startPlaylistSearch(_ query: String) {
        searchGeneration += 1
        let generation = searchGeneration
        searchTask?.cancel()
        playlistQuery = query
        isSearching = true
        busyMessage = "正在搜索公开歌单，请稍候…"
        busyDetail = "网易云 · 酷我 · 酷狗"
        searchTask = Task { [weak self] in
            await self?.runPlaylistSearch(query, generation: generation)
        }
    }

    func selectSearchTab(_ tab: SearchTab) {
        guard searchTab != tab else { return }
        searchTab = tab

        let trimmed = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        switch tab {
        case .songs:
            guard !sources.isEmpty, songQuery != trimmed else { return }
            startSongSearch(trimmed)
        case .playlists:
            guard playlistQuery != trimmed else { return }
            startPlaylistSearch(trimmed)
        }
    }

    func loadResults(_ results: [Song]) {
        applySearchResults(results)
    }

    private func runSearch(_ query: String, sources: [MusicSource], generation: Int) async {
        defer { if generation == searchGeneration { isSearching = false } }
        let outcome = await SearchService.search(
            keyword: query,
            sources: sources,
            perSourceLimit: perSourceLimit
        )
        guard generation == searchGeneration else { return }
        applySearchResults(outcome.songs)
        if outcome.songs.isEmpty {
            let details = outcome.failures
                .map { "\($0.source.displayName)：\($0.message)" }
                .joined(separator: "\n")
            alert = AppAlert(
                title: "没有找到歌曲",
                message: details.isEmpty ? "请尝试更换关键词。" : "所有音乐源均未取到结果：\n\(details)"
            )
            return
        }
        var message = "已找到 \(outcome.songs.count) 首歌曲"
        if !outcome.failures.isEmpty {
            message += "，\(outcome.failures.count) 个音源未返回结果"
        }
        showToast(message)
    }

    private func runPlaylistSearch(_ query: String, generation: Int) async {
        defer { if generation == searchGeneration { isSearching = false } }
        let outcome = await OnlinePlaylistService.search(keyword: query)
        playlistResults = outcome.playlists
        playlistSearchFailures = outcome.failures
        if outcome.playlists.isEmpty {
            let details = outcome.failures
                .map { "\($0.key.shortName)：\($0.value)" }
                .joined(separator: "\n")
            alert = AppAlert(
                title: "没有找到歌单",
                message: details.isEmpty ? "请尝试更换关键词。" : "各平台均未取到结果：\n\(details)"
            )
            return
        }
        var message = "已找到 \(outcome.playlists.count) 个公开歌单"
        if !outcome.failures.isEmpty {
            message += "，\(outcome.failures.count) 个平台未返回结果"
        }
        showToast(message)
    }

    private func applySearchResults(_ results: [Song]) {
        songs = results
        selection.removeAll()
        checkedIDs.removeAll()
        sortOrder.removeAll()
    }

    func showToast(_ text: String) {
        toastTask?.cancel()
        toast = text
        toastTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 2_600_000_000)
            guard !Task.isCancelled else { return }
            self?.toast = nil
        }
    }

    func requestDownload(_ list: [Song]) {
        guard !list.isEmpty else {
            alert = AppAlert(title: "提示", message: "没有符合条件的歌曲，请检查是否已勾选！")
            return
        }
        startDownload(list)
    }

    private func flashDownloadCue(added: Int) {
        downloadCueTask?.cancel()
        downloadCue = DownloadCue(added: added)
        downloadPulse += 1
        downloadCueTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 1_400_000_000)
            guard !Task.isCancelled else { return }
            self?.downloadCue = nil
        }
    }

    var isQishuiConnected: Bool {
        QishuiAuth.isConfigured
    }

    func refreshQishuiAccount() async {
        guard QishuiAuth.isConfigured else {
            qishuiAccount = nil
            return
        }
        isQishuiChecking = true
        defer { isQishuiChecking = false }
        qishuiAccount = try? await QishuiClient().account()
    }

    func saveQishuiCookie(_ raw: String) async -> String? {
        guard let normalized = QishuiAuth.normalize(raw) else {
            return "Cookie 格式不正确：需要包含 sessionid=… 的完整 Cookie"
        }
        isQishuiChecking = true
        defer { isQishuiChecking = false }
        do {
            let account = try await QishuiClient().account(cookie: normalized)
            QishuiAuth.save(normalized)
            qishuiAccount = account
            return nil
        } catch {
            qishuiAccount = nil
            return error.localizedDescription
        }
    }

    func clearQishuiCookie() {
        QishuiAuth.clear()
        qishuiAccount = nil
    }

    func syncQishuiFromLocalApp() async -> String? {
        isQishuiChecking = true
        defer { isQishuiChecking = false }
        do {
            let outcome = try await QishuiCookieSync.refreshFromLocalApp()
            qishuiAccount = outcome.account
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    func startDownload(_ list: [Song], note: String? = nil) {
        guard !list.isEmpty else { return }
        let summary = downloads.enqueue(list, directory: saveDirectory)
        var lines: [String] = []
        if summary.added > 0 {
            lines.append("已加入 \(summary.added) 首下载任务，正在后台执行")
        }
        if summary.skippedExisting > 0 {
            lines.append("\(summary.skippedExisting) 首本地已有，直接复用本地文件")
        }
        if summary.skippedDuplicate > 0 {
            lines.append("\(summary.skippedDuplicate) 首已在下载队列中")
        }
        if lines.isEmpty {
            lines.append("所选歌曲都已在本地或下载任务中")
        }
        let message = lines.joined(separator: "；")
        if summary.added > 0 {
            flashDownloadCue(added: summary.added)
        }
        if let note {
            alert = AppAlert(
                title: summary.added > 0 ? "已加入下载队列" : "无需重复下载",
                message: message + "\n\n" + note
            )
            return
        }
        showToast(message)
    }

    func switchSourceAndDownload(
        songs: [Song],
        to source: MusicSource,
        onMatched: @escaping ([SourceSwitchPair]) -> [Song]
    ) {
        guard !isBusy else { return }
        guard !songs.isEmpty else {
            alert = AppAlert(title: "提示", message: "当前歌单没有未下载的歌曲。")
            return
        }
        if source == .qishui && !QishuiAuth.isConfigured {
            alert = AppAlert(
                title: "汽水音乐未登录",
                message: "切换线路到汽水音乐需要先登录：请到「设置 → 汽水音乐账号」粘贴登录后的 Cookie。"
            )
            return
        }

        isSearching = true
        busyMessage = "正在用\(source.displayName)重新匹配"
        busyDetail = "0/\(songs.count)"
        Task {
            let result = await SourceSwitchService.rematch(songs, to: source) { done, total in
                Task { @MainActor in
                    self.busyDetail = "\(done)/\(total) · \(source.displayName)"
                }
            }
            self.isSearching = false
            self.busyDetail = ""

            guard !result.pairs.isEmpty else {
                self.alert = AppAlert(
                    title: "未匹配到歌曲",
                    message: "未能在\(source.displayName)找到这批歌曲的可下载版本。\n请检查该线路是否可用，或尝试换一个线路。"
                )
                return
            }
            let replacementSongs = onMatched(result.pairs)
            let note = result.unmatched.isEmpty
                ? nil
                : "另有 \(result.unmatched.count) 首未能在\(source.displayName)匹配到，已保留歌单中的原记录。"
            self.startDownload(replacementSongs, note: note)
        }
    }
}
