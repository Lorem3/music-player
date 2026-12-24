import Foundation
import AppKit
import MusicCore

struct PlaybackItem: Identifiable {
    let id: String
    var title: String
    var artist: String
    var album: String
    var sourceName: String
    var coverURL: URL?
    var artwork: NSImage?
    var localURL: URL?
    var song: Song?
    var durationHint: Double?
    var liveStation: InternetRadioStation? = nil
    var episode: PodcastEpisode? = nil
    var streamURL: URL? = nil
    var httpHeaders: [String: String] = [:]
    var startAt: Double? = nil

    var isLive: Bool { liveStation != nil }
    var isPodcast: Bool { episode != nil }

    var dedupeKey: String {
        if let liveStation {
            return "live|\(liveStation.id)"
        }
        if let episode {
            return "podcast|\(episode.id)"
        }
        if let song {
            return "\(song.source.rawValue)|\(song.identifier)"
        }
        if let localURL {
            return "local|\(localURL.path)"
        }
        return id
    }

    static func remote(_ song: Song) -> PlaybackItem {
        PlaybackItem(
            id: song.id,
            title: song.songName,
            artist: song.singers,
            album: song.album,
            sourceName: song.source.displayName,
            coverURL: song.coverURL,
            artwork: nil,
            localURL: nil,
            song: song,
            durationHint: song.durationSeconds.map(Double.init)
        )
    }

    static func local(_ track: LibraryTrack, song: Song? = nil) -> PlaybackItem {
        PlaybackItem(
            id: track.id,
            title: track.title,
            artist: track.artist,
            album: track.album,
            sourceName: "本地音乐",
            coverURL: track.coverURL ?? song?.coverURL,
            artwork: track.artwork,
            localURL: track.url,
            song: song,
            durationHint: track.duration
        )
    }

    static func podcast(_ episode: PodcastEpisode, localURL: URL? = nil, artwork: NSImage? = nil, startAt: Double? = nil) -> PlaybackItem {
        PlaybackItem(
            id: "podcast|\(episode.id)",
            title: episode.title,
            artist: episode.author.isEmpty ? episode.showTitle : episode.author,
            album: episode.showTitle,
            sourceName: "播客 · \(episode.source.displayName)",
            coverURL: episode.coverURL,
            artwork: artwork,
            localURL: localURL,
            song: nil,
            durationHint: episode.durationSeconds.map(Double.init),
            episode: episode,
            startAt: startAt
        )
    }

    static func liveRadio(_ station: InternetRadioStation) -> PlaybackItem {
        PlaybackItem(
            id: "live|\(station.id)",
            title: station.name,
            artist: station.detailLine,
            album: "网络电台 · 直播",
            sourceName: "网络电台",
            coverURL: station.faviconURL,
            artwork: nil,
            localURL: nil,
            song: nil,
            durationHint: nil,
            liveStation: station
        )
    }
}

enum RepeatMode: CaseIterable {
    case off
    case all
    case one

    var icon: String {
        switch self {
        case .off, .all: return "repeat"
        case .one: return "repeat.1"
        }
    }

    var label: String {
        switch self {
        case .off: return "顺序播放"
        case .all: return "列表循环"
        case .one: return "单曲循环"
        }
    }

    func next() -> RepeatMode {
        switch self {
        case .off: return .all
        case .all: return .one
        case .one: return .off
        }
    }
}

struct LyricLine: Identifiable, Equatable {
    let id = UUID()
    let time: Double
    let text: String
}

enum LyricParser {
    private static let timestampRegex = try! NSRegularExpression(
        pattern: "\\[(\\d{1,3}):(\\d{1,2})(?:[.:](\\d{1,3}))?\\]"
    )
    private static let offsetRegex = try! NSRegularExpression(
        pattern: "\\[offset:([+-]?\\d+)\\]",
        options: [.caseInsensitive]
    )

    static func parse(_ raw: String) -> [LyricLine] {
        guard !raw.isEmpty else { return [] }
        let fullRange = NSRange(raw.startIndex..<raw.endIndex, in: raw)
        var offset = 0.0
        if let match = offsetRegex.firstMatch(in: raw, range: fullRange),
           let range = Range(match.range(at: 1), in: raw),
           let value = Double(raw[range]) {
            offset = value / 1000.0
        }

        var lines: [LyricLine] = []
        for line in raw.components(separatedBy: .newlines) {
            let range = NSRange(line.startIndex..<line.endIndex, in: line)
            let matches = timestampRegex.matches(in: line, range: range)
            guard !matches.isEmpty else { continue }
            let text = timestampRegex
                .stringByReplacingMatches(in: line, range: range, withTemplate: "")
                .trimmingCharacters(in: .whitespaces)
            guard !text.isEmpty else { continue }
            for match in matches {
                guard let minuteRange = Range(match.range(at: 1), in: line),
                      let secondRange = Range(match.range(at: 2), in: line),
                      let minutes = Double(line[minuteRange]),
                      let seconds = Double(line[secondRange]) else { continue }
                var fraction = 0.0
                if match.range(at: 3).location != NSNotFound,
                   let fractionRange = Range(match.range(at: 3), in: line),
                   let value = Double(line[fractionRange]) {
                    switch match.range(at: 3).length {
                    case 1: fraction = value / 10.0
                    case 2: fraction = value / 100.0
                    default: fraction = value / 1000.0
                    }
                }
                let time = minutes * 60 + seconds + fraction + offset
                if time >= 0 {
                    lines.append(LyricLine(time: time, text: text))
                }
            }
        }
        return lines.sorted { $0.time < $1.time }
    }
}

struct LibraryFacetOption: Identifiable, Equatable {
    let label: String
    let count: Int
    var id: String { label }
}

struct LibraryFacets: Equatable {
    var artists: [LibraryFacetOption] = []

    static func sortedByCount(_ counts: [String: Int]) -> [LibraryFacetOption] {
        counts
            .map { LibraryFacetOption(label: $0.key, count: $0.value) }
            .sorted { lhs, rhs in
                if lhs.count != rhs.count { return lhs.count > rhs.count }
                return lhs.label.localizedStandardCompare(rhs.label) == .orderedAscending
            }
    }
}

struct LibraryTrack: Identifiable {
    let id: String
    let url: URL
    var title: String
    var artist: String
    var album: String
    var duration: Double?
    var coverURL: URL?
    var artwork: NSImage?
    var addedAt: Date
    var fileSize: Int64
    var year: Int?
    var genre: String?
    var tagTitle: String?
    var tagArtist: String?
    var tagAlbum: String?
    var tagYear: Int?
    var tagGenre: String?

    var hasArtwork: Bool { artwork != nil }
    var missingTitleTag: Bool { tagTitle == nil }
    var missingArtistTag: Bool { tagArtist == nil }
    var missingAlbumTag: Bool { tagAlbum == nil }
    var missingYearTag: Bool { tagYear == nil }
    var missingCover: Bool { artwork == nil && coverURL == nil }

    var isMetadataIncomplete: Bool {
        missingTitleTag || missingArtistTag || missingAlbumTag || missingYearTag
    }

    static let unknownAlbum = "未知专辑"
    static let unknownYear = "未知年份"
    static let unknownGenre = "未知曲风"
    static let unknownFormat = "未知格式"

    var durationText: String {
        guard let duration, duration > 0 else { return "--:--" }
        return formatTime(duration)
    }

    var artistNames: [String] {
        let names = artist
            .split(whereSeparator: { "/、&＆,，;；_".contains($0) })
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        return names.isEmpty ? ["未知歌手"] : names
    }

    var albumLabel: String {
        let trimmed = album.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != "_", trimmed != "-" else { return Self.unknownAlbum }
        if trimmed.count >= 20, trimmed.allSatisfy(\.isHexDigit) {
            return Self.unknownAlbum
        }
        return trimmed
    }

    var yearLabel: String {
        year.map(String.init) ?? Self.unknownYear
    }

    var genreLabel: String {
        guard let genre, !genre.isEmpty else { return Self.unknownGenre }
        return genre
    }

    var formatLabel: String {
        let ext = url.pathExtension.uppercased()
        return ext.isEmpty ? Self.unknownFormat : ext
    }
}