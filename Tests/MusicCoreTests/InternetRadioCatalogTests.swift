import Foundation
import Testing
@testable import MusicCore

struct InternetRadioCatalogTests {
    @Test func searchesAndFiltersTheLocalCatalogAfterReload() async throws {
        let data = Data("""
        [
            {"stationuuid":"news","name":"北京新闻 FM | MP3","url_resolved":"http://example.test/news.mp3",
             "codec":"MP3","countrycode":"CN","state":"北京","tags":"News, Talk","lastcheckok":1,
             "geo_lat":39.90,"geo_long":116.41},
            {"stationuuid":"broken","name":"Broken","url_resolved":"https://example.test/broken.mp3",
             "codec":"MP3","lastcheckok":0},
            {"stationuuid":"jazz","name":"Café Jazz","url_resolved":"https://example.test/jazz.m3u8",
             "countrycode":"FR","state":"Paris","language":"French","tags":"Smooth Jazz","hls":1},
            {"stationuuid":"jazz","name":"Duplicate","url_resolved":"https://example.test/duplicate.mp3","codec":"MP3"},
            {"stationuuid":"unsupported","name":"OGG Radio","url_resolved":"https://example.test/radio.ogg","codec":"OGG"},
            {"stationuuid":"unavailable","name":"Unknown Stream"},
            {"stationuuid":"sport","name":"体育之声","url":"https://example.test/sports.aac",
             "codec":"AAC","countrycode":"CN","state":"上海","tags":"sports talk","geo_lat":120,"geo_long":121.47}
        ]
        """.utf8)
        let rows = try #require(JSONSerialization.jsonObject(with: data) as? [[String: Any]])
        let pages = try stride(from: 0, to: rows.count, by: 2).map { offset in
            try JSONSerialization.data(withJSONObject: Array(rows.dropFirst(offset).prefix(2)))
        }
        let catalog = try await RadioBrowserService.paginatedCatalog(pageSize: 2) { offset, limit in
            let index = offset / limit
            return pages.indices.contains(index) ? pages[index] : Data("[]".utf8)
        }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("radio-catalog.json")
        try catalog.save(to: url)
        let cached = try InternetRadioCatalog.load(from: url)

        #expect(cached.updatedAt == catalog.updatedAt)
        #expect(cached.stations.map(\.id) == ["news", "jazz", "sport"])
        #expect(cached.stations.first?.coordinates == InternetRadioStation.Coordinates(latitude: 39.90, longitude: 116.41))
        #expect(cached.stations.last?.coordinates == nil)
        let legacyStation = Data("""
        {"id":"old","name":"Old Radio","streamURL":"https://example.test/live","country":"","countryCode":"",
         "state":"","language":"","tags":[],"bitrate":0,"codec":"","clickCount":0,"votes":0,"isHLS":false}
        """.utf8)
        #expect(try JSONDecoder().decode(InternetRadioStation.self, from: legacyStation).coordinates == nil)
        #expect(cached.regions.first { $0.id == "CN" }?.states.count == 2)
        #expect(cached.matching(query: "北京 ＦＭ").map(\.id) == ["news"])
        #expect(cached.matching(query: "cafe french paris").map(\.id) == ["jazz"])
        #expect(cached.matching(query: "中国", regionID: "CN", state: "上海").map(\.id) == ["sport"])
        #expect(cached.matching(genre: .music).map(\.id) == ["jazz"])
        let news = try #require(InternetRadioGenre.categories.first { $0.id == "news" })
        let jazz = try #require(InternetRadioGenre.musicGenres.first { $0.id == "jazz" })
        #expect(cached.matching(genre: news).map(\.id) == ["news"])
        #expect(cached.matching(query: "Paris", genre: jazz).map(\.id) == ["jazz"])
        #expect(cached.matching(genre: jazz, regionID: "CN").isEmpty)
        #expect(cached.matching(genres: [news, jazz]).map(\.id) == ["news", "jazz"])
        #expect(cached.matching(query: "french", genres: [news, jazz], regionID: "FR", state: "Paris").map(\.id) == ["jazz"])

        let chinese = try #require(cached.regions.first { $0.id == "CN" })
        #expect(chinese.matches("中国"))
        #expect(chinese.matches("china"))
        #expect(chinese.matches("CN"))
        #expect(!chinese.matches("France"))

        let sport = try #require(InternetRadioGenre.categories.first { $0.id == "sports" })
        let browse = cached.browse(query: "", availableGenres: [news, sport, jazz],
                                   selectedGenres: [news, jazz], regionID: "CN")
        #expect(browse.stations.map(\.id) == ["news"])
        #expect(browse.regionCounts == ["CN": 1, "FR": 1])
        #expect(browse.genreCounts == ["news": 1, "sports": 1])
        #expect(browse.allGenresCount == 2)
        #expect(browse.allRegionsCount == 2)
        let music = cached.browse(query: "", availableGenres: [jazz], selectedGenres: [], baseGenre: .music)
        #expect(music.stations.map(\.id) == ["jazz"])
        #expect(music.regionCounts == ["FR": 1])
    }

    @Test func readsStreamTitlesWithoutMistakingStationNamesForSongs() throws {
        let block = Data("StreamTitle='O’Connor &amp; Friends - Blue Hour';StreamUrl='';".utf8) + Data([0, 0, 0])
        let raw = try #require(InternetRadioTrack.icyTitle(from: block))
        #expect(InternetRadioTrack(title: raw, stationName: "Example Radio")?.displayTitle == "O’Connor & Friends - Blue Hour")
        #expect(InternetRadioTrack(title: " Blue Hour ", artist: "O’Connor", stationName: "Example Radio")?.displayTitle == "O’Connor · Blue Hour")
        #expect(InternetRadioTrack(title: "Example Radio", stationName: "example radio") == nil)
        #expect(InternetRadioTrack.icyTitle(from: Data("StreamTitle='';".utf8)) == nil)
        #expect(InternetRadioTrack(title: "A-ha – Take on Me", stationName: "Example Radio")?.searchQuery == "A-ha Take on Me")
        #expect(InternetRadioTrack(title: "Blue Hour", artist: "O’Connor", stationName: "Example Radio")?.searchQuery == "O’Connor Blue Hour")
    }

    @Test func rejectsAnEmptyRemoteCatalog() async {
        await #expect(throws: MusicError.self) {
            try await RadioBrowserService.paginatedCatalog { _, _ in Data("[]".utf8) }
        }
    }

    @Test func retainsFavoritesAndOrdersUniqueRecentStationsAcrossReloads() throws {
        let url = try #require(URL(string: "https://example.test/live"))
        let saved = InternetRadioStation(id: "1", name: "Saved Radio", streamURL: url)
        let updated = InternetRadioStation(id: "1", name: "Updated Radio", streamURL: url)
        let other = InternetRadioStation(id: "2", name: "Other Radio", streamURL: url)
        var library = InternetRadioLibrary()
        library.toggleFavorite(saved)
        library.recordPlay(saved)
        library.recordPlay(other)
        library.recordPlay(updated)
        var reloaded = try JSONDecoder().decode(InternetRadioLibrary.self, from: JSONEncoder().encode(library))

        #expect(reloaded.favorites == [saved])
        #expect(reloaded.recent == [updated, other])
        #expect(InternetRadioCatalog(stations: [updated]).currentVersion(of: saved) == updated)
        #expect(InternetRadioCatalog(stations: []).currentVersion(of: saved) == saved)
        reloaded.toggleFavorite(updated)
        #expect(reloaded.favorites.isEmpty)
        #expect(reloaded.recent == [updated, other])
        for id in 3...103 {
            reloaded.recordPlay(InternetRadioStation(id: String(id), name: "Radio \(id)", streamURL: url))
        }
        #expect(reloaded.recent.count == 100)
        #expect(reloaded.recent.first?.id == "103")
        #expect(reloaded.recent.last?.id == "4")
    }
}
