import Foundation
import AppKit
import AVFoundation
import ImageIO
import MusicCore

private let libraryAudioExtensions: Set<String> = ["mp3", "flac", "m4a", "aac", "wav", "ogg", "ape"]

@MainActor
final class LibraryStore: ObservableObject {
    @Published private(set) var tracks: [LibraryTrack] = []
    @Published private(set) var isScanning = false
    @Published private(set) var lastScanDirectory: URL?
    @Published private(set) var artistAvatars: [String: URL] = [:]

    private static let coverCacheKey = "LibraryCoverURLCache"
    private static let artistAvatarCacheKey = "LibraryArtistAvatarURLCache"
    private static let songMapKey = "LibrarySongMap"
    private static let metaVersionKey = "LibraryMetaVersion"
    private static let metaVersion = 3

    private var coverCache: [String: String]
    private var songsByBase: [String: Song] = [:]
    private var songsByContent: [String: Song] = [:]
    private var baseTrackIndex: [String: Int] = [:]
    private var trackIndicesByTitle: [String: [(artists: Set<String>, index: Int)]] = [:]
    private var loadingArtistAvatars: Set<String> = []
    private var missingArtistAvatars: Set<String> = []
    private(set) var facets = LibraryFacets()

    init() {
        coverCache = UserDefaults.standard.dictionary(forKey: Self.coverCacheKey) as? [String: String] ?? [:]
        let cachedAvatars = UserDefaults.standard.dictionary(forKey: Self.artistAvatarCacheKey) as? [String: String] ?? [:]
        artistAvatars = cachedAvatars.reduce(into: [:]) { result, entry in
            if let url = URL(string: entry.value) { result[entry.key] = url }
        }

        if let data = UserDefaults.standard.data(forKey: Self.songMapKey),
           let stored = try? JSONDecoder().decode([String: Song].self, from: data) {
            songsByBase = stored
            for song in stored.values {
                let key = Self.contentKey(title: song.songName, artist: song.singers)
                if !key.isEmpty { songsByContent[key] = song }
            }
        }
    }

    func loadArtistAvatar(named name: String) async {
        let key = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard key.count >= 2,
              artistAvatars[key] == nil,
              !missingArtistAvatars.contains(key),
              !loadingArtistAvatars.contains(key) else { return }

        loadingArtistAvatars.insert(key)
        defer { loadingArtistAvatars.remove(key) }

        guard let profile = await ArtistDirectoryService.profile(named: key),
              let url = profile.avatarURL else {
            missingArtistAvatars.insert(key)
            return
        }

        artistAvatars[key] = url
        var cache = UserDefaults.standard.dictionary(forKey: Self.artistAvatarCacheKey) as? [String: String] ?? [:]
        cache[key] = url.absoluteString
        UserDefaults.standard.set(cache, forKey: Self.artistAvatarCacheKey)
    }

    var totalSizeText: String {
        let total = tracks.reduce(Int64(0)) { $0 + $1.fileSize }
        return ByteCountFormatter.string(fromByteCount: total, countStyle: .file)
    }

    func insert(file url: URL, song: Song) {
        if let cover = song.coverURL?.absoluteString {
            coverCache[url.lastPathComponent] = CoverArt.highRes(cover)
            persistCoverCache()
        }
        let size = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? NSNumber)?.int64Value ?? 0
        let track = LibraryTrack(
            id: url.path,
            url: url,
            title: song.songName,
            artist: song.singers,
            album: song.album,
            duration: song.durationSeconds.map(Double.init),
            coverURL: song.coverURL,
            artwork: nil,
            addedAt: Date(),
            fileSize: size,
            year: nil,
            genre: nil,
            tagTitle: nil,
            tagArtist: nil,
            tagAlbum: nil,
            tagYear: nil,
            tagGenre: nil
        )
        if let index = tracks.firstIndex(where: { $0.id == track.id }) {
            tracks[index] = track
        } else {
            tracks.insert(track, at: 0)
        }
        remember(song: song, fileURL: url)
        rebuildIndex()
    }

    func refresh(directory: URL, force: Bool = false) async {
        guard !isScanning else { return }
        isScanning = true
        defer { isScanning = false }

        let infos = await Self.scan(directory: directory)
        let hasCurrentMeta = UserDefaults.standard.integer(forKey: Self.metaVersionKey) >= Self.metaVersion
        if !force, directory == lastScanDirectory, !tracks.isEmpty, hasCurrentMeta,
           Set(infos.map(\.url.path)) == Set(tracks.map(\.url.path)) {
            return
        }

        var loaded: [LibraryTrack] = []
        loaded.reserveCapacity(infos.count)

        let batchSize = 6
        var start = 0
        while start < infos.count {
            let end = min(start + batchSize, infos.count)
            await withTaskGroup(of: (FileInfo, AudioTags).self) { group in
                for info in infos[start..<end] {
                    group.addTask {
                        let meta = await AudioTagReader.read(url: info.url)
                        return (info, meta)
                    }
                }
                for await pair in group {
                    loaded.append(makeTrack(info: pair.0, meta: pair.1))
                }
            }
            start = end
        }

        loaded.sort { $0.addedAt > $1.addedAt }
        tracks = loaded
        rebuildIndex()
        lastScanDirectory = directory
        UserDefaults.standard.set(Self.metaVersion, forKey: Self.metaVersionKey)
    }

    func reload(urls: [URL]) async {
        for url in urls {
            guard let info = Self.fileInfo(url: url) else { continue }
            let meta = await AudioTagReader.read(url: url)
            var track = makeTrack(info: info, meta: meta)
            if let index = tracks.firstIndex(where: { $0.id == track.id }) {
                track.addedAt = tracks[index].addedAt
                tracks[index] = track
            }
        }
        rebuildIndex()
    }

    func cacheCover(fileURL: URL, coverURL: URL) {
        coverCache[fileURL.lastPathComponent] = CoverArt.highRes(coverURL.absoluteString)
        persistCoverCache()
    }

    func contains(song: Song) -> Bool {
        track(for: song) != nil
    }

    func track(for song: Song) -> LibraryTrack? {
        guard !tracks.isEmpty else { return nil }
        let base = Self.identity(DownloadService.fileBaseName(for: song))
        if !base.isEmpty, let index = baseTrackIndex[base], tracks.indices.contains(index) {
            return tracks[index]
        }
        let title = Self.identity(song.songName)
        let artists = Self.identitySet(song.singers)
        guard !title.isEmpty, !artists.isEmpty,
              let entries = trackIndicesByTitle[title], !entries.isEmpty else { return nil }
        for entry in entries where !artists.isDisjoint(with: entry.artists) {
            if tracks.indices.contains(entry.index) { return tracks[entry.index] }
        }
        return nil
    }

    private func rebuildIndex() {
        var bases: [String: Int] = [:]
        var byTitle: [String: [(artists: Set<String>, index: Int)]] = [:]
        bases.reserveCapacity(tracks.count)
        for (index, track) in tracks.enumerated() {
            let base = Self.identity(track.url.deletingPathExtension().lastPathComponent)
            if !base.isEmpty, bases[base] == nil { bases[base] = index }
            let title = Self.identity(track.title)
            let artists = Self.identitySet(track.artist)
            guard !title.isEmpty, !artists.isEmpty else { continue }
            byTitle[title, default: []].append((artists, index))
        }
        baseTrackIndex = bases
        trackIndicesByTitle = byTitle
        rebuildFacets()
    }

    private func rebuildFacets() {
        var artists: [String: Int] = [:]
        artists.reserveCapacity(128)
        for track in tracks {
            for name in Set(track.artistNames) {
                artists[name, default: 0] += 1
            }
        }
        facets = LibraryFacets(artists: LibraryFacets.sortedByCount(artists))
    }

    private static func identitySet(_ text: String) -> Set<String> {
        var result = Set<String>()
        for part in text.split(whereSeparator: { "/、&,，;；".contains($0) }) {
            let normalized = identity(String(part))
            if !normalized.isEmpty { result.insert(normalized) }
        }
        return result
    }

    private static func identity(_ text: String) -> String {
        var scalars = String.UnicodeScalarView()
        for scalar in text.lowercased().unicodeScalars where CharacterSet.alphanumerics.contains(scalar) {
            scalars.append(scalar)
        }
        return String(scalars)
    }

    /// 内嵌封面常为 1500–3000px，`NSImage(data:)` 会在绘制时整幅解码（每张十几 MB）。
    /// 扫描阶段就按显示上限生成缩略图，单张解码内存压到 2–3MB。
    private static func downscaledArtwork(_ data: Data, maxPixel: Int = 800) -> NSImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel
        ]
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            return nil
        }
        return NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
    }

    private func makeTrack(info: FileInfo, meta: AudioTags) -> LibraryTrack {
        let fallback = Self.parseFileName(info.url)
        let title = Self.clean(meta.title) ?? fallback.title
        let artist = Self.clean(meta.artist) ?? fallback.artist
        let album = Self.clean(meta.album) ?? fallback.album
        let artwork = meta.artworkData.flatMap { Self.downscaledArtwork($0) }
        let cachedCover = coverCache[info.url.lastPathComponent].flatMap(URL.init(string:))
        return LibraryTrack(
            id: info.url.path,
            url: info.url,
            title: title,
            artist: artist,
            album: album,
            duration: meta.duration,
            coverURL: cachedCover,
            artwork: artwork,
            addedAt: info.modifiedAt,
            fileSize: info.size,
            year: meta.year,
            genre: meta.genre,
            tagTitle: Self.clean(meta.title),
            tagArtist: Self.clean(meta.artist),
            tagAlbum: Self.clean(meta.album),
            tagYear: meta.year,
            tagGenre: meta.genre
        )
    }

    private func persistCoverCache() {
        UserDefaults.standard.set(coverCache, forKey: Self.coverCacheKey)
    }

    private static func clean(_ value: String?) -> String? {
        guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
            return nil
        }
        return trimmed
    }

    private static func parseFileName(_ url: URL) -> (title: String, artist: String, album: String) {
        let base = url.deletingPathExtension().lastPathComponent
        var fields = base.split(separator: "-").map { $0.trimmingCharacters(in: .whitespaces) }
        if let last = fields.last, !last.isEmpty, last.allSatisfy(\.isNumber) {
            fields.removeLast()
        }
        guard let first = fields.first, !first.isEmpty else {
            return (base, "未知歌手", "")
        }
        let artist = fields.count > 1 && !fields[1].isEmpty ? fields[1] : "未知歌手"
        let album = fields.count > 2 ? fields[2] : ""
        return (first, artist, album)
    }

    private struct FileInfo: Sendable {
        let url: URL
        let modifiedAt: Date
        let size: Int64
    }

    private nonisolated static func fileInfo(url: URL) -> FileInfo? {
        guard libraryAudioExtensions.contains(url.pathExtension.lowercased()) else { return nil }
        let values = try? url.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey, .isRegularFileKey])
        guard values?.isRegularFile == true else { return nil }
        return FileInfo(
            url: url,
            modifiedAt: values?.contentModificationDate ?? .distantPast,
            size: Int64(values?.fileSize ?? 0)
        )
    }

    func playbackID(for song: Song) -> String {
        track(for: song)?.id ?? song.id
    }

    func playbackItems(for songs: [Song]) -> [PlaybackItem] {
        songs.map { song in
            if let track = track(for: song) { return PlaybackItem.local(track, song: song) }
            return PlaybackItem.remote(song)
        }
    }

    func playbackItems(for tracks: [LibraryTrack]) -> [PlaybackItem] {
        tracks.map { PlaybackItem.local($0, song: song(for: $0)) }
    }

    func song(for track: LibraryTrack) -> Song? {
        let base = Self.identity(track.url.deletingPathExtension().lastPathComponent)
        if !base.isEmpty, let song = songsByBase[base] { return song }
        let key = Self.contentKey(title: track.title, artist: track.artist)
        if !key.isEmpty, let song = songsByContent[key] { return song }
        return nil
    }

    func remember(songs: [Song]) {
        guard !songs.isEmpty else { return }
        var changed = false
        for song in songs {
            let base = Self.identity(DownloadService.fileBaseName(for: song))
            if !base.isEmpty, songsByBase[base] == nil {
                songsByBase[base] = song
                changed = true
            }
            let key = Self.contentKey(title: song.songName, artist: song.singers)
            if !key.isEmpty, songsByContent[key] == nil {
                songsByContent[key] = song
                changed = true
            }
        }
        if changed { persistSongMap() }
    }

    private func remember(song: Song, fileURL: URL) {
        let base = Self.identity(fileURL.deletingPathExtension().lastPathComponent)
        guard !base.isEmpty else { return }
        songsByBase[base] = song
        let key = Self.contentKey(title: song.songName, artist: song.singers)
        if !key.isEmpty { songsByContent[key] = song }
        persistSongMap()
    }

    private func persistSongMap() {
        guard let data = try? JSONEncoder().encode(songsByBase) else { return }
        UserDefaults.standard.set(data, forKey: Self.songMapKey)
    }

    private static func contentKey(title: String, artist: String) -> String {
        let normalizedTitle = identity(title)
        guard !normalizedTitle.isEmpty else { return "" }
        return "\(normalizedTitle)|\(identity(artist))"
    }

    private nonisolated static func scan(directory: URL) async -> [FileInfo] {
        await Task.detached(priority: .utility) {
            let fm = FileManager.default
            guard let entries = try? fm.contentsOfDirectory(
                at: directory,
                includingPropertiesForKeys: [.contentModificationDateKey, .fileSizeKey, .isRegularFileKey],
                options: [.skipsHiddenFiles, .skipsSubdirectoryDescendants]
            ) else { return [] }

            return entries.compactMap { Self.fileInfo(url: $0) }
        }.value
    }
}