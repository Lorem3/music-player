import AVFoundation
import MusicCore

@MainActor
final class RadioLiveMetadata: NSObject, AVPlayerItemMetadataOutputPushDelegate {
    private weak var item: AVPlayerItem?
    private let output = AVPlayerItemMetadataOutput(identifiers: nil)
    private let station: InternetRadioStation
    private let onTrack: (InternetRadioTrack) -> Void
    private var nativeTask: Task<Void, Never>?
    private var polling: Task<Void, Never>?
    private var hasNativeMetadata = false
    private var hasICY = true

    init(item: AVPlayerItem, station: InternetRadioStation, onTrack: @escaping (InternetRadioTrack) -> Void) {
        self.item = item
        self.station = station
        self.onTrack = onTrack
        super.init()
        output.setDelegate(self, queue: .main)
        item.add(output)
    }

    func invalidate() {
        stopPolling()
        nativeTask?.cancel()
        nativeTask = nil
        output.setDelegate(nil, queue: nil)
        item?.remove(output)
        item = nil
    }

    func startPolling() {
        guard !station.isHLS, hasICY, !hasNativeMetadata, polling == nil else { return }
        let station = self.station
        polling = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            while !Task.isCancelled {
                let sample = try? await RadioICYMetadata.sample(station.streamURL)
                guard !Task.isCancelled, let owner = self else { return }
                if case .unavailable? = sample {
                    owner.hasICY = false
                    owner.polling = nil
                    return
                }
                if case .title(let title)? = sample,
                   let track = InternetRadioTrack(title: title, stationName: station.name) {
                    owner.onTrack(track)
                }
                try? await Task.sleep(for: .seconds(25))
            }
        }
    }

    func stopPolling() {
        polling?.cancel()
        polling = nil
    }

    nonisolated func metadataOutput(
        _ output: AVPlayerItemMetadataOutput,
        didOutputTimedMetadataGroups groups: [AVTimedMetadataGroup],
        from track: AVPlayerItemTrack?
    ) {
        Task { @MainActor [weak self] in self?.parse(groups) }
    }

    private func parse(_ groups: [AVTimedMetadataGroup]) {
        guard item != nil else { return }
        let items = groups.flatMap(\.items)
        let stream = items.last { $0.identifier == .icyMetadataStreamTitle }
        let title = items.last { $0.commonKey == .commonKeyTitle || $0.identifier == .id3MetadataTitleDescription }
        let artist = items.last { $0.commonKey == .commonKeyArtist || $0.identifier == .id3MetadataLeadPerformer }
        guard let titleItem = stream ?? title else { return }

        nativeTask?.cancel()
        let name = station.name
        nativeTask = Task { [weak self] in
            guard let title = try? await titleItem.load(.stringValue) else { return }
            let performer = stream == nil ? try? await artist?.load(.stringValue) : nil
            guard !Task.isCancelled, let self,
                  let track = InternetRadioTrack(title: title, artist: performer, stationName: name) else { return }
            self.hasNativeMetadata = true
            self.stopPolling()
            self.onTrack(track)
        }
    }
}
