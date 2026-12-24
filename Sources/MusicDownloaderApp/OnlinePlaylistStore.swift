import Foundation
import MusicCore

@MainActor
final class OnlinePlaylistStore: ObservableObject {
    @Published private(set) var playlists: [OnlinePlaylistPlatform: [OnlinePlaylist]] = [:]
    @Published private(set) var loadingPlatforms: Set<OnlinePlaylistPlatform> = []
    @Published private(set) var errors: [OnlinePlaylistPlatform: String] = [:]
    @Published var selectedPlaylist: OnlinePlaylist?
    @Published private(set) var parsedSongs: [String: [Song]] = [:]
    @Published private(set) var favorites: [OnlinePlaylist] = []

    private var loadedPlatforms: Set<OnlinePlaylistPlatform> = []
    private let favoritesURL: URL

    init() {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser
        favoritesURL = support
            .appendingPathComponent("MusicDownloader", isDirectory: true)
            .appendingPathComponent("online_playlist_favorites.json")
        loadFavorites()
    }

    func isFavorite(_ playlist: OnlinePlaylist) -> Bool {
        favorites.contains { $0.id == playlist.id }
    }

    func toggleFavorite(_ playlist: OnlinePlaylist) {
        if let index = favorites.firstIndex(where: { $0.id == playlist.id }) {
            favorites.remove(at: index)
        } else {
            favorites.insert(playlist, at: 0)
        }
        saveFavorites()
    }

    private func loadFavorites() {
        guard let data = try? Data(contentsOf: favoritesURL),
              let list = try? JSONDecoder().decode([OnlinePlaylist].self, from: data) else { return }
        favorites = list
    }

    private func saveFavorites() {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(favorites) else { return }
        try? FileManager.default.createDirectory(
            at: favoritesURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try? data.write(to: favoritesURL, options: .atomic)
    }

    func parsedSongs(for playlist: OnlinePlaylist) -> [Song]? {
        parsedSongs[playlist.id]
    }

    func setParsedSongs(_ songs: [Song], for playlist: OnlinePlaylist) {
        parsedSongs[playlist.id] = songs
    }

    func playlists(for platform: OnlinePlaylistPlatform) -> [OnlinePlaylist] {
        playlists[platform] ?? []
    }

    func isLoading(_ platform: OnlinePlaylistPlatform) -> Bool {
        loadingPlatforms.contains(platform)
    }

    func error(for platform: OnlinePlaylistPlatform) -> String? {
        errors[platform]
    }

    func load(_ platform: OnlinePlaylistPlatform, force: Bool = false) async {
        guard !loadingPlatforms.contains(platform) else { return }
        if !force, loadedPlatforms.contains(platform) { return }
        loadingPlatforms.insert(platform)
        errors[platform] = nil
        do {
            let list = try await OnlinePlaylistService.featured(platform, limit: 30)
            playlists[platform] = list
            loadedPlatforms.insert(platform)
        } catch {
            errors[platform] = error.localizedDescription
        }
        loadingPlatforms.remove(platform)
    }

    func loadAll(force: Bool = false) async {
        await withTaskGroup(of: Void.self) { group in
            for platform in OnlinePlaylistPlatform.allCases {
                group.addTask {
                    await self.load(platform, force: force)
                }
            }
        }
    }
}