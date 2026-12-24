import Foundation
import MusicCore

struct PodcastSubscription: Codable, Identifiable {
    var show: PodcastShow
    var episodes: [PodcastEpisode]
    var addedAt: Date
    var lastRefresh: Date?

    var id: String { show.id }
}

struct PodcastHistoryEntry: Codable, Identifiable {
    var episode: PodcastEpisode
    var playedAt: Date

    var id: String { episode.id }
}

@MainActor
final class PodcastStore: ObservableObject {
    @Published private(set) var subscriptions: [PodcastSubscription] = []
    @Published private(set) var hotShows: [PodcastShow] = []
    @Published private(set) var isLoadingHot = false
    @Published private(set) var progressByEpisode: [String: PodcastProgress] = [:]
    @Published private(set) var history: [PodcastHistoryEntry] = []
    @Published private(set) var unseenEpisodeIDs: Set<String> = []
    @Published private(set) var refreshingShowIDs: Set<String> = []
    @Published private(set) var lastRefreshAll: Date?
    @Published var message: String?

    private struct Payload: Codable {
        var subscriptions: [PodcastSubscription] = []
        var progress: [String: PodcastProgress] = [:]
        var history: [PodcastHistoryEntry] = []
        var unseen: [String] = []
        var lastRefreshAll: Date?
    }

    private static let historyLimit = 60
    private static let refreshInterval: TimeInterval = 6 * 3600
    private static let hotRefreshInterval: TimeInterval = 30 * 60
    private let fileURL: URL
    private let client = PodcastClient.shared
    private var lastProgressSave = Date.distantPast
    private var hotLoadedAt: Date?

    init() {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser
        fileURL = support
            .appendingPathComponent("MusicDownloader", isDirectory: true)
            .appendingPathComponent("podcasts.json")
        load()
    }

    var subscribedCount: Int { subscriptions.count }

    var totalUnseen: Int { unseenEpisodeIDs.count }

    var refreshableCount: Int {
        subscriptions.filter { $0.show.feedURL != nil }.count
    }

    func loadHotShows(force: Bool = false) async {
        if !force, !hotShows.isEmpty, let hotLoadedAt,
           Date().timeIntervalSince(hotLoadedAt) < Self.hotRefreshInterval {
            return
        }
        guard !isLoadingHot else { return }
        isLoadingHot = true
        defer { isLoadingHot = false }
        do {
            hotShows = try await client.hotShows(limit: 30)
            hotLoadedAt = Date()
        } catch {
            if hotShows.isEmpty {
                message = "热门播客加载失败：\(error.localizedDescription)"
            }
        }
    }

    func isSubscribed(_ show: PodcastShow) -> Bool {
        subscriptions.contains { $0.show.id == show.id }
    }

    func isSubscribed(showID: String) -> Bool {
        subscriptions.contains { $0.show.showID == showID }
    }

    func subscription(showID: String) -> PodcastSubscription? {
        subscriptions.first { $0.show.showID == showID }
    }

    func episodes(showID: String) -> [PodcastEpisode] {
        subscription(showID: showID)?.episodes ?? []
    }

    func progress(for episode: PodcastEpisode) -> PodcastProgress? {
        progressByEpisode[episode.id]
    }

    func unseenCount(showID: String) -> Int {
        guard let subscription = subscription(showID: showID) else { return 0 }
        return subscription.episodes.reduce(0) { count, episode in
            count + (unseenEpisodeIDs.contains(episode.id) ? 1 : 0)
        }
    }

    @discardableResult
    func toggleSubscription(_ show: PodcastShow) async -> Bool {
        if let index = subscriptions.firstIndex(where: { $0.show.id == show.id }) {
            subscriptions.remove(at: index)
            save()
            return false
        }
        do {
            let episodes = (try? await client.episodes(show: show)) ?? []
            var resolved = show
            if resolved.feedURL == nil {
                resolved.feedURL = episodes.first?.feedURL
            }
            addSubscription(resolved, episodes: episodes, markUnseen: false)
            return true
        }
    }

    @discardableResult
    func subscribe(urlString: String) async throws -> PodcastShow {
        let feed = try await client.subscribe(urlString: urlString)
        if let index = subscriptions.firstIndex(where: { $0.show.id == feed.show.id }) {
            subscriptions[index].show = feed.show
            subscriptions[index].episodes = feed.episodes
            subscriptions[index].lastRefresh = Date()
        } else {
            addSubscription(feed.show, episodes: feed.episodes, markUnseen: false)
        }
        save()
        return feed.show
    }

    func addSubscription(_ show: PodcastShow, episodes: [PodcastEpisode], markUnseen: Bool = false) {
        guard !subscriptions.contains(where: { $0.show.id == show.id }) else { return }
        let stamp = Date()
        var show = show
        show.addedAt = stamp
        let entry = PodcastSubscription(
            show: show,
            episodes: episodes,
            addedAt: stamp,
            lastRefresh: Date()
        )
        subscriptions.insert(entry, at: 0)
        if markUnseen {
            unseenEpisodeIDs.formUnion(episodes.map(\.id))
        }
        save()
    }

    func unsubscribe(showID: String) {
        subscriptions.removeAll { $0.show.showID == showID }
        save()
    }

    @discardableResult
    func refresh(showID: String) async -> Int {
        guard let index = subscriptions.firstIndex(where: { $0.show.showID == showID }) else { return 0 }
        guard refreshingShowIDs.insert(showID).inserted else { return 0 }
        defer { refreshingShowIDs.remove(showID) }
        do {
            let episodes = try await client.episodes(show: subscriptions[index].show)
            let existing = Set(subscriptions[index].episodes.map(\.id))
            let fresh = episodes.filter { !existing.contains($0.id) }
            subscriptions[index].episodes = merge(episodes, old: subscriptions[index].episodes)
            subscriptions[index].lastRefresh = Date()
            subscriptions[index].show.episodeCount = episodes.count
            unseenEpisodeIDs.formUnion(fresh.map(\.id))
            if !fresh.isEmpty {
                message = "\(subscriptions[index].show.title) 新增 \(fresh.count) 集"
            }
            save()
            return fresh.count
        } catch {
            message = "刷新 \(subscriptions[index].show.title) 失败：\(error.localizedDescription)"
            return 0
        }
    }

    func refreshAllIfNeeded(force: Bool = false) async {
        guard !subscriptions.isEmpty else { return }
        if !force, let lastRefreshAll, Date().timeIntervalSince(lastRefreshAll) < Self.refreshInterval {
            return
        }
        for subscription in subscriptions {
            if !force, let last = subscription.lastRefresh,
               Date().timeIntervalSince(last) < Self.refreshInterval {
                continue
            }
            _ = await refresh(showID: subscription.show.showID)
        }
        lastRefreshAll = Date()
        save()
    }

    func markSeen(showID: String) {
        guard let subscription = subscription(showID: showID) else { return }
        let ids = subscription.episodes.map(\.id)
        let before = unseenEpisodeIDs.count
        unseenEpisodeIDs.subtract(ids)
        if unseenEpisodeIDs.count != before { save() }
    }

    func recordProgress(_ episode: PodcastEpisode, position: Double, duration: Double) {
        guard position.isFinite, position >= 0 else { return }
        let finished = duration > 0 && position / duration >= 0.95
        let progress = PodcastProgress(
            episodeID: episode.id,
            position: finished ? 0 : position,
            duration: max(0, duration),
            updatedAt: Date(),
            finished: finished
        )
        progressByEpisode[episode.id] = progress
        unseenEpisodeIDs.remove(episode.id)
        if finished || Date().timeIntervalSince(lastProgressSave) >= 10 {
            lastProgressSave = Date()
            save()
        }
    }

    func recordPlay(_ episode: PodcastEpisode) {
        history.removeAll { $0.id == episode.id }
        history.insert(PodcastHistoryEntry(episode: episode, playedAt: Date()), at: 0)
        if history.count > Self.historyLimit {
            history.removeLast(history.count - Self.historyLimit)
        }
        save()
    }

    func clearHistory() {
        history = []
        save()
    }

    func removeProgress(episodeID: String) {
        progressByEpisode.removeValue(forKey: episodeID)
        save()
    }

    private func merge(_ new: [PodcastEpisode], old: [PodcastEpisode]) -> [PodcastEpisode] {
        var seen = Set<String>()
        var merged: [PodcastEpisode] = []
        for episode in new + old {
            guard seen.insert(episode.id).inserted else { continue }
            merged.append(episode)
        }
        return merged.sorted { lhs, rhs in
            (lhs.publishedAt ?? .distantPast) > (rhs.publishedAt ?? .distantPast)
        }
    }

    private func load() {
        guard let data = try? Data(contentsOf: fileURL) else { return }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let payload = try? decoder.decode(Payload.self, from: data) else { return }
        subscriptions = payload.subscriptions
        progressByEpisode = payload.progress
        history = payload.history
        unseenEpisodeIDs = Set(payload.unseen)
        lastRefreshAll = payload.lastRefreshAll
    }

    private func save() {
        let payload = Payload(
            subscriptions: subscriptions,
            progress: progressByEpisode,
            history: history,
            unseen: Array(unseenEpisodeIDs),
            lastRefreshAll: lastRefreshAll
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(payload) else { return }
        try? FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try? data.write(to: fileURL, options: .atomic)
    }
}