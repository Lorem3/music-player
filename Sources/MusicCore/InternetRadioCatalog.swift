import Foundation

public struct InternetRadioCatalog: Sendable {
    public struct Region: Identifiable, Sendable {
        public let id: String
        public let title: String
        public let states: [String]

        public func matches(_ query: String) -> Bool {
            let words = InternetRadioCatalog.words(in: query)
            guard !words.isEmpty else { return true }
            let english = Locale(identifier: "en_US").localizedString(forRegionCode: id) ?? ""
            let text = InternetRadioCatalog.normalize("\(title) \(id) \(english)")
            return words.allSatisfy(text.contains)
        }
    }

    public struct BrowseResults: Sendable {
        public let stations: [InternetRadioStation]
        public let regionCounts: [String: Int]
        public let genreCounts: [String: Int]
        public let allGenresCount: Int
        public let allRegionsCount: Int
    }

    private struct Snapshot: Codable {
        let updatedAt: Date
        let stations: [InternetRadioStation]
    }

    private struct Entry: Sendable {
        let station: InternetRadioStation
        let regionID: String
        let tags: Set<String>
        let name: String
        let searchText: String
    }

    public let updatedAt: Date
    public let stations: [InternetRadioStation]
    public let regions: [Region]
    private let entries: [Entry]
    private let stationsByID: [String: InternetRadioStation]
    private static let locale = Locale(identifier: "zh_CN")

    public init(stations: [InternetRadioStation], updatedAt: Date = Date()) {
        self.stations = stations
        self.updatedAt = updatedAt
        stationsByID = Dictionary(stations.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })

        var regionNames: [String: String] = [:]
        var regionStates: [String: Set<String>] = [:]
        entries = stations.map { station in
            let regionID = station.countryCode.isEmpty ? station.country : station.countryCode
            let countryLabel = regionNames[regionID] ?? station.countryLabel
            if !regionID.isEmpty {
                regionNames[regionID] = countryLabel
                if !station.state.isEmpty {
                    regionStates[regionID, default: []].insert(station.state)
                }
            }
            let searchFields = [station.name, station.country, countryLabel, station.countryCode,
                                station.state, station.language] + station.tags
            return Entry(
                station: station,
                regionID: regionID,
                tags: Set(station.tags.map(Self.normalize)),
                name: Self.normalize(station.name),
                searchText: Self.normalize(searchFields.joined(separator: " "))
            )
        }
        regions = regionNames.map { id, title in
            Region(id: id, title: title, states: (regionStates[id] ?? []).sorted(by: Self.localizedOrder))
        }.sorted { Self.localizedOrder($0.title, $1.title) }
    }

    public func matching(
        query: String = "",
        genre: InternetRadioGenre? = nil,
        regionID: String? = nil,
        state: String? = nil
    ) -> [InternetRadioStation] {
        matching(query: query, genres: genre.map { [$0] } ?? [], regionID: regionID, state: state)
    }

    public func matching(
        query: String = "",
        genres: [InternetRadioGenre],
        regionID: String? = nil,
        state: String? = nil
    ) -> [InternetRadioStation] {
        let words = Self.words(in: query)
        guard !words.isEmpty || !genres.isEmpty || regionID != nil || state != nil else { return stations }
        let genreTags = Set(genres.flatMap(\.queryTags).map(Self.normalize))
        var nameMatches: [InternetRadioStation] = []
        var matches: [InternetRadioStation] = []
        for entry in entries {
            if let regionID, entry.regionID != regionID { continue }
            if let state, entry.station.state != state { continue }
            if !genres.isEmpty, genreTags.isDisjoint(with: entry.tags) { continue }
            guard words.allSatisfy(entry.searchText.contains) else { continue }
            if !words.isEmpty, words.allSatisfy(entry.name.contains) {
                nameMatches.append(entry.station)
            } else {
                matches.append(entry.station)
            }
        }
        return nameMatches + matches
    }

    public func browse(
        query: String,
        availableGenres: [InternetRadioGenre],
        selectedGenres: [InternetRadioGenre],
        baseGenre: InternetRadioGenre? = nil,
        regionID: String? = nil,
        state: String? = nil
    ) -> BrowseResults {
        let words = Self.words(in: query)
        let selectedTags = Set(selectedGenres.flatMap(\.queryTags).map(Self.normalize))
        let baseTags = Set((baseGenre?.queryTags ?? []).map(Self.normalize))
        var genresByTag: [String: [String]] = [:]
        for genre in availableGenres {
            for tag in Set(genre.queryTags.map(Self.normalize)) {
                genresByTag[tag, default: []].append(genre.id)
            }
        }

        var nameMatches: [InternetRadioStation] = []
        var otherMatches: [InternetRadioStation] = []
        var regionCounts: [String: Int] = [:]
        var genreCounts: [String: Int] = [:]
        var allGenresCount = 0
        var allRegionsCount = 0
        for entry in entries {
            guard words.allSatisfy(entry.searchText.contains),
                  baseGenre == nil || !baseTags.isDisjoint(with: entry.tags) else { continue }
            let matchesPlace = (regionID == nil || regionID == entry.regionID)
                && (state == nil || state == entry.station.state)
            if matchesPlace {
                allGenresCount += 1
                if !genresByTag.isEmpty {
                    let genreIDs = Set(entry.tags.flatMap { genresByTag[$0] ?? [] })
                    for genreID in genreIDs { genreCounts[genreID, default: 0] += 1 }
                }
            }
            guard selectedGenres.isEmpty || !selectedTags.isDisjoint(with: entry.tags) else { continue }
            allRegionsCount += 1
            if !entry.regionID.isEmpty { regionCounts[entry.regionID, default: 0] += 1 }
            guard matchesPlace else { continue }
            if !words.isEmpty, words.allSatisfy(entry.name.contains) {
                nameMatches.append(entry.station)
            } else {
                otherMatches.append(entry.station)
            }
        }
        return BrowseResults(stations: nameMatches + otherMatches, regionCounts: regionCounts,
                             genreCounts: genreCounts, allGenresCount: allGenresCount, allRegionsCount: allRegionsCount)
    }

    public func currentVersion(of station: InternetRadioStation) -> InternetRadioStation {
        stationsByID[station.id] ?? station
    }

    public static func load(from url: URL) throws -> InternetRadioCatalog {
        let snapshot = try JSONDecoder().decode(Snapshot.self, from: Data(contentsOf: url))
        guard !snapshot.stations.isEmpty else { throw MusicError.parseFailed("本地电台目录为空") }
        return InternetRadioCatalog(stations: snapshot.stations, updatedAt: snapshot.updatedAt)
    }

    public func save(to url: URL) throws {
        let snapshot = Snapshot(updatedAt: updatedAt, stations: stations)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(snapshot).write(to: url, options: .atomic)
    }

    private static func normalize(_ value: String) -> String {
        value.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: locale)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func words(in value: String) -> [String] {
        normalize(value).split(whereSeparator: \.isWhitespace).map(String.init)
    }

    private static func localizedOrder(_ lhs: String, _ rhs: String) -> Bool {
        lhs.compare(rhs, options: [.caseInsensitive, .numeric], locale: locale) == .orderedAscending
    }
}

public struct InternetRadioLibrary: Codable, Sendable {
    public private(set) var favorites: [InternetRadioStation] = []
    public private(set) var recent: [InternetRadioStation] = []

    public init() {}

    public mutating func toggleFavorite(_ station: InternetRadioStation) {
        if let index = favorites.firstIndex(where: { $0.id == station.id }) {
            favorites.remove(at: index)
        } else {
            favorites.insert(station, at: 0)
        }
    }

    public mutating func recordPlay(_ station: InternetRadioStation) {
        recent.removeAll { $0.id == station.id }
        recent.insert(station, at: 0)
        if recent.count > 100 {
            recent.removeLast(recent.count - 100)
        }
    }
}
