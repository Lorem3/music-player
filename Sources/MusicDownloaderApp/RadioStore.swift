import Foundation
import MusicCore

@MainActor
final class RadioStore: ObservableObject {
    @Published private(set) var loadingKey: String?
    @Published private(set) var catalog: InternetRadioCatalog?
    @Published private(set) var isLoadingCatalog = false
    @Published private(set) var catalogMessage: String?
    @Published private(set) var library = InternetRadioLibrary()
    @Published var errorMessage: String?

    private var generation = 0
    private let catalogURL: URL
    private let libraryURL: URL
    private var hasOpenedCatalog = false

    init(directory: URL = URL.applicationSupportDirectory.appendingPathComponent("MusicDownloader", isDirectory: true)) {
        catalogURL = directory.appendingPathComponent("radio-catalog.json")
        libraryURL = directory.appendingPathComponent("radio-library.json")
        do {
            library = try JSONDecoder().decode(InternetRadioLibrary.self, from: Data(contentsOf: libraryURL))
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return
        } catch {
            errorMessage = "读取电台收藏及收听记录失败：\(error.localizedDescription)"
        }
    }

    private final class Feed {
        private let load: (Int) async -> [Song]
        private var page: Int

        init(startPage: Int = 1, load: @escaping (Int) async -> [Song]) {
            self.page = startPage
            self.load = load
        }

        func next() async -> [Song] {
            let songs = await load(page)
            page += 1
            return songs
        }
    }

    func play(_ station: ScenarioStation, player: PlayerService) {
        let key = "scene:\(station.id)"
        let gen = begin(key)
        Task {
            let songs = await RadioService.discover(
                keywords: station.keywords,
                sources: station.sources,
                limit: 18,
                audiusGenre: station.audiusGenre
            )
            guard gen == generation else { return }
            loadingKey = nil
            guard !songs.isEmpty else {
                errorMessage = "「\(station.title)」暂时没有拿到歌曲，请稍后重试。"
                return
            }
            let feed = Feed { _ in
                await RadioService.discover(
                    keywords: station.keywords,
                    sources: station.sources,
                    limit: 18,
                    audiusGenre: station.audiusGenre
                )
            }
            player.startRadio(title: station.title, subtitle: station.subtitle, songs: songs) {
                await feed.next()
            }
        }
    }

    func play(_ chart: ChartStation, player: PlayerService, sources: [MusicSource] = []) {
        let key = "chart:\(chart.id)"
        let gen = begin(key)
        Task {
            let songs = (try? await RadioService.chartSongs(
                chart,
                page: 1,
                limit: 20,
                sources: sources
            )) ?? []
            guard gen == generation else { return }
            loadingKey = nil
            guard !songs.isEmpty else {
                errorMessage = "「\(chart.title)」加载失败，请检查网络后重试。"
                return
            }
            let feed = Feed(startPage: 2) { page in
                (try? await RadioService.chartSongs(
                    chart,
                    page: page,
                    limit: 20,
                    sources: sources
                )) ?? []
            }
            player.startRadio(title: chart.title, subtitle: chart.subtitle, songs: songs) {
                await feed.next()
            }
        }
    }

    func loadCatalog(refresh: Bool = false) {
        guard !isLoadingCatalog, refresh || !hasOpenedCatalog else { return }
        hasOpenedCatalog = true
        isLoadingCatalog = true
        catalogMessage = nil
        let url = catalogURL
        Task {
            defer { isLoadingCatalog = false }
            if !refresh, let cached = await Task.detached(priority: .userInitiated, operation: {
                try? InternetRadioCatalog.load(from: url)
            }).value {
                catalog = cached
                return
            }

            do {
                let updated = try await RadioBrowserService.catalog()
                do {
                    try await Task.detached(priority: .utility) { try updated.save(to: url) }.value
                } catch {
                    catalogMessage = "目录已载入，写入本地缓存失败。"
                }
                catalog = updated
            } catch {
                catalogMessage = catalog == nil
                    ? "电台目录加载失败，请检查网络后重试。"
                    : "电台目录更新失败，正在使用本地目录。"
            }
        }
    }

    func toggleFavorite(_ station: InternetRadioStation) {
        var updated = library
        updated.toggleFavorite(station)
        saveLibrary(updated)
    }

    func recordPlay(_ station: InternetRadioStation) {
        var updated = library
        updated.recordPlay(station)
        saveLibrary(updated)
    }

    private func saveLibrary(_ updated: InternetRadioLibrary) {
        do {
            try FileManager.default.createDirectory(at: libraryURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(updated).write(to: libraryURL, options: .atomic)
            library = updated
        } catch {
            errorMessage = "保存电台收藏及收听记录失败：\(error.localizedDescription)"
        }
    }

    func play(_ stations: [InternetRadioStation], startAt index: Int, title: String, player: PlayerService) {
        generation += 1
        loadingKey = nil
        player.startLiveRadio(title: title, subtitle: "直播", stations: stations, startAt: index)
    }

    func isLoading(_ key: String) -> Bool {
        loadingKey == key
    }

    private func begin(_ key: String) -> Int {
        generation += 1
        loadingKey = key
        errorMessage = nil
        return generation
    }
}
