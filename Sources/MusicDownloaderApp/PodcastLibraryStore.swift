import Foundation
import AppKit
import MusicCore

struct PodcastLibraryItem: Identifiable {
    let id: String
    let url: URL
    var title: String
    var show: String
    var author: String
    var duration: Double?
    var artwork: NSImage?
    var addedAt: Date
    var fileSize: Int64

    var durationText: String {
        guard let duration, duration > 0 else { return "--:--" }
        let total = Int(duration)
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let seconds = total % 60
        return hours > 0
            ? String(format: "%d:%02d:%02d", hours, minutes, seconds)
            : String(format: "%d:%02d", minutes, seconds)
    }
}

@MainActor
final class PodcastLibraryStore: ObservableObject {
    @Published private(set) var items: [PodcastLibraryItem] = []
    @Published private(set) var isScanning = false
    private var lastDirectory: URL?

    func refresh(directory: URL, force: Bool = false) async {
        if !force, lastDirectory == directory, !items.isEmpty { return }
        lastDirectory = directory
        isScanning = true
        let urls = Self.scan(directory: directory)
        var result: [PodcastLibraryItem] = []
        for url in urls {
            let tags = await AudioTagReader.read(url: url)
            let values = try? url.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey])
            let artwork = tags.artworkData.flatMap(NSImage.init(data:))
            let base = url.deletingPathExtension().lastPathComponent
            let fields = base.components(separatedBy: " - ")
            result.append(
                PodcastLibraryItem(
                    id: url.path,
                    url: url,
                    title: tags.title ?? (fields.count > 1 ? fields[1] : base),
                    show: tags.album ?? (fields.first ?? "播客"),
                    author: tags.artist ?? "",
                    duration: tags.duration,
                    artwork: artwork,
                    addedAt: values?.contentModificationDate ?? .distantPast,
                    fileSize: Int64(values?.fileSize ?? 0)
                )
            )
        }
        items = result.sorted { $0.addedAt > $1.addedAt }
        isScanning = false
    }

    func remove(_ item: PodcastLibraryItem) {
        try? FileManager.default.removeItem(at: item.url)
        items.removeAll { $0.id == item.id }
    }

    private nonisolated static func scan(directory: URL) -> [URL] {
        let fm = FileManager.default
        let extensions: Set<String> = ["mp3", "m4a", "aac", "flac", "ogg", "wav", "opus"]
        let entries = (try? fm.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles, .skipsSubdirectoryDescendants]
        )) ?? []
        return entries
            .filter { extensions.contains($0.pathExtension.lowercased()) }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
    }
}