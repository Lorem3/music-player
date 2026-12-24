import Foundation
import MusicCore

struct FavoriteEntry: Codable, Identifiable {
    var song: Song
    var addedAt: Date

    var id: String { MusicStore.key(for: song) }
}

struct HistoryEntry: Codable, Identifiable {
    var song: Song
    var playedAt: Date

    var id: String { MusicStore.key(for: song) }
}

struct UserPlaylist: Codable, Identifiable {
    var id: UUID
    var name: String
    var createdAt: Date
    var updatedAt: Date
    var songs: [Song]
}

struct AddToPlaylistRequest: Identifiable {
    let id = UUID()
    let songs: [Song]
}

@MainActor
final class MusicStore: ObservableObject {
    @Published private(set) var favorites: [FavoriteEntry] = []
    @Published private(set) var history: [HistoryEntry] = []
    @Published private(set) var playlists: [UserPlaylist] = []
    @Published var addRequest: AddToPlaylistRequest?

    private struct Payload: Codable {
        var favorites: [FavoriteEntry] = []
        var history: [HistoryEntry] = []
        var playlists: [UserPlaylist] = []
    }

    private static let historyLimit = 300
    private let fileURL: URL
    private var favoriteKeys: Set<String> = []

    init() {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser
        fileURL = support
            .appendingPathComponent("MusicDownloader", isDirectory: true)
            .appendingPathComponent("userdata.json")
        load()
    }

    nonisolated static func key(for song: Song) -> String {
        "\(song.source.rawValue)|\(song.identifier)"
    }

    var knownSongs: [Song] {
        var seen = Set<String>()
        var result: [Song] = []
        let songs = favorites.map(\.song) + history.map(\.song) + playlists.flatMap(\.songs)
        for song in songs where seen.insert(Self.key(for: song)).inserted {
            result.append(song)
        }
        return result
    }

    func isFavorite(_ song: Song) -> Bool {
        favoriteKeys.contains(Self.key(for: song))
    }

    func toggleFavorite(_ song: Song) {
        let key = Self.key(for: song)
        if let index = favorites.firstIndex(where: { $0.id == key }) {
            favorites.remove(at: index)
            favoriteKeys.remove(key)
        } else {
            favorites.insert(FavoriteEntry(song: song, addedAt: Date()), at: 0)
            favoriteKeys.insert(key)
        }
        save()
    }

    func recordPlay(_ song: Song) {
        let key = Self.key(for: song)
        history.removeAll { $0.id == key }
        history.insert(HistoryEntry(song: song, playedAt: Date()), at: 0)
        if history.count > Self.historyLimit {
            history.removeLast(history.count - Self.historyLimit)
        }
        save()
    }

    func markVIP(_ song: Song) {
        let key = Self.key(for: song)
        var changed = false
        for index in favorites.indices where favorites[index].id == key && favorites[index].song.vipOnly != true {
            favorites[index].song.vipOnly = true
            changed = true
        }
        for index in history.indices where history[index].id == key && history[index].song.vipOnly != true {
            history[index].song.vipOnly = true
            changed = true
        }
        for playlistIndex in playlists.indices {
            for songIndex in playlists[playlistIndex].songs.indices
            where Self.key(for: playlists[playlistIndex].songs[songIndex]) == key
                && playlists[playlistIndex].songs[songIndex].vipOnly != true {
                playlists[playlistIndex].songs[songIndex].vipOnly = true
                changed = true
            }
        }
        if changed { save() }
    }

    func clearHistory() {
        guard !history.isEmpty else { return }
        history = []
        save()
    }

    func requestAddToPlaylists(_ songs: [Song]) {
        guard !songs.isEmpty else { return }
        addRequest = AddToPlaylistRequest(songs: songs)
    }

    @discardableResult
    func createPlaylist(name: String, songs: [Song] = []) -> UUID {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let playlist = UserPlaylist(
            id: UUID(),
            name: trimmed.isEmpty ? "未命名歌单" : trimmed,
            createdAt: Date(),
            updatedAt: Date(),
            songs: Self.unique(songs)
        )
        playlists.insert(playlist, at: 0)
        save()
        return playlist.id
    }

    func renamePlaylist(id: UUID, to name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let index = playlists.firstIndex(where: { $0.id == id }),
              playlists[index].name != trimmed else { return }
        playlists[index].name = trimmed
        playlists[index].updatedAt = Date()
        save()
    }

    @discardableResult
    func duplicatePlaylist(id: UUID) -> UUID? {
        guard let source = playlists.first(where: { $0.id == id }) else { return nil }
        var name = "\(source.name) 副本"
        var suffix = 2
        while playlists.contains(where: { $0.name == name }) {
            name = "\(source.name) 副本 \(suffix)"
            suffix += 1
        }
        let copy = UserPlaylist(
            id: UUID(),
            name: name,
            createdAt: Date(),
            updatedAt: Date(),
            songs: source.songs
        )
        playlists.insert(copy, at: 0)
        save()
        return copy.id
    }

    func deletePlaylist(id: UUID) {
        guard playlists.contains(where: { $0.id == id }) else { return }
        playlists.removeAll { $0.id == id }
        save()
    }

    func add(_ songs: [Song], to playlistID: UUID) {
        guard let index = playlists.firstIndex(where: { $0.id == playlistID }) else { return }
        var seen = Set(playlists[index].songs.map(Self.key(for:)))
        let fresh = songs.filter { seen.insert(Self.key(for: $0)).inserted }
        guard !fresh.isEmpty else { return }
        playlists[index].songs.append(contentsOf: fresh)
        playlists[index].updatedAt = Date()
        save()
    }

    func remove(_ song: Song, from playlistID: UUID) {
        guard let index = playlists.firstIndex(where: { $0.id == playlistID }) else { return }
        let key = Self.key(for: song)
        playlists[index].songs.removeAll { Self.key(for: $0) == key }
        playlists[index].updatedAt = Date()
        save()
    }

    func replaceSongs(in playlistID: UUID, with replacements: [String: Song]) {
        guard !replacements.isEmpty,
              let index = playlists.firstIndex(where: { $0.id == playlistID }) else { return }
        var seen = Set<String>()
        var updated: [Song] = []
        for song in playlists[index].songs {
            let replacement = replacements[Self.key(for: song)] ?? song
            if seen.insert(Self.key(for: replacement)).inserted {
                updated.append(replacement)
            }
        }
        guard updated != playlists[index].songs else { return }
        playlists[index].songs = updated
        playlists[index].updatedAt = Date()
        save()
    }

    private static func unique(_ songs: [Song]) -> [Song] {
        var seen = Set<String>()
        return songs.filter { seen.insert(key(for: $0)).inserted }
    }

    private func load() {
        guard let data = try? Data(contentsOf: fileURL) else { return }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let payload = try? decoder.decode(Payload.self, from: data) else { return }
        favorites = payload.favorites
        favoriteKeys = Set(favorites.map(\.id))
        history = payload.history

        var normalized = false
        playlists = payload.playlists.map { playlist in
            var playlist = playlist
            let decoded = TextUtils.decodeHTMLEntities(playlist.name)
            if decoded != playlist.name {
                playlist.name = decoded
                normalized = true
            }
            return playlist
        }
        if normalized { save() }
    }

    private func save() {
        let payload = Payload(favorites: favorites, history: history, playlists: playlists)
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
