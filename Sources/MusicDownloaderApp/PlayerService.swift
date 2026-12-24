import Foundation
import AVFoundation
import MusicCore

struct PlayerAlert: Identifiable {
    let id = UUID()
    let message: String
}

@MainActor
final class PlayerService: ObservableObject {
    @Published private(set) var queue: [PlaybackItem] = []
    @Published private(set) var currentIndex: Int?
    @Published private(set) var currentItem: PlaybackItem?
    @Published private(set) var isPlaying = false
    @Published private(set) var isResolving = false
    @Published private(set) var currentTime: Double = 0
    @Published private(set) var duration: Double = 0
    @Published private(set) var lyrics: [LyricLine] = []
    @Published private(set) var currentLyricIndex: Int?
    @Published private(set) var isLoadingLyrics = false
    @Published private(set) var isPreview = false
    @Published private(set) var playbackSource: MusicSource?
    @Published private(set) var radioTitle: String?
    @Published private(set) var radioSubtitle: String?
    @Published private(set) var liveRadioTrack: InternetRadioTrack?
    @Published private(set) var isRefillingRadio = false
    @Published var isExpanded = false
    @Published var isQueueVisible = false
    @Published var isShuffled = false
    @Published var repeatMode: RepeatMode = .all
    @Published var alert: PlayerAlert?
    @Published var volume: Double = 0.8 {
        didSet { player.volume = Float(volume) }
    }

    var onTrackStarted: ((PlaybackItem) -> Void)?
    var onPodcastProgress: ((PodcastEpisode, Double, Double) -> Void)?

    private let player = AVPlayer()
    private let spectrumAnalyzer = SpectrumAnalyzer()
    private var liveSpectrumAnalyzer: SpectrumAnalyzer?
    private var pollLiveSpectrum: (() -> Void)?
    private var timeObserver: Any?
    private var endObserver: NSObjectProtocol?
    private var failObserver: NSObjectProtocol?
    private var loadTask: Task<Void, Never>?
    private var lyricTask: Task<Void, Never>?
    private var loadGeneration = 0
    private var preciseTime: Double = 0
    private var radioLoader: (@MainActor () async -> [Song])?
    private var radioRefillTask: Task<Void, Never>?
    private var consecutiveRadioFailures = 0
    private var liveStatusObservation: NSKeyValueObservation?
    private var liveMetadata: RadioLiveMetadata?
    private var pendingLiveStart: PlaybackItem?
    private var handledLiveFailureGeneration = -1
    private var lastPodcastWrite: Double = -1

    init() {
        player.volume = Float(volume)
        player.automaticallyWaitsToMinimizeStalling = true
        timeObserver = player.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 0.2, preferredTimescale: 600),
            queue: .main
        ) { [weak self] time in
            Task { @MainActor [weak self] in
                self?.tick(time: time.seconds)
            }
        }
        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: nil,
            queue: .main
        ) { [weak self] note in
            Task { @MainActor [weak self] in
                guard let self,
                      let notified = note.object as? AVPlayerItem,
                      notified === self.player.currentItem else { return }
                self.handleTrackEnd()
            }
        }
        failObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemFailedToPlayToEndTime,
            object: nil,
            queue: .main
        ) { [weak self] note in
            Task { @MainActor [weak self] in
                guard let self,
                      let notified = note.object as? AVPlayerItem,
                      notified === self.player.currentItem else { return }
                let reason = (note.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? Error)?.localizedDescription
                if self.currentItem?.isLive == true {
                    self.handleLiveFailure(message: reason)
                    return
                }
                if self.radioLoader != nil {
                    self.consecutiveRadioFailures += 1
                    if self.consecutiveRadioFailures <= 5 {
                        self.next()
                    } else {
                        self.consecutiveRadioFailures = 0
                        self.player.pause()
                        self.isPlaying = false
                    }
                    return
                }
                self.alert = PlayerAlert(message: reason ?? "播放中断，请检查网络后重试。")
            }
        }
    }

    func currentSpectrum() -> (bands: [Double], level: Double) {
        if let liveSpectrumAnalyzer { return liveSpectrumAnalyzer.snapshot() }
        return spectrumAnalyzer.snapshot()
    }

    func currentRadioSpectrum() -> SpectrumAnalyzer.LiveSnapshot? {
        guard isPlaying, player.timeControlStatus == .playing, radioTitle != nil, let liveSpectrumAnalyzer else { return nil }
        pollLiveSpectrum?()
        return liveSpectrumAnalyzer.liveSnapshot()
    }

    var progress: Double {
        guard duration > 0 else { return 0 }
        return min(1, max(0, preciseTime / duration))
    }

    var isLiveRadio: Bool { currentItem?.isLive == true }

    var hasQueue: Bool { !queue.isEmpty }

    var currentLyric: LyricLine? {
        guard let index = currentLyricIndex, lyrics.indices.contains(index) else { return nil }
        return lyrics[index]
    }

    func setQueue(_ songs: [Song], startAt index: Int) {
        setQueue(items: songs.map(PlaybackItem.remote), startAt: index)
    }

    func setQueue(items: [PlaybackItem], startAt index: Int) {
        guard !items.isEmpty else { return }
        clearRadioState()
        queue = items
        play(at: min(max(0, index), queue.count - 1))
    }

    func startRadio(title: String, subtitle: String, songs: [Song], loader: @escaping @MainActor () async -> [Song]) {
        guard !songs.isEmpty else { return }
        clearRadioState()
        radioTitle = title
        radioSubtitle = subtitle
        radioLoader = loader
        isShuffled = false
        queue = songs.map(PlaybackItem.remote)
        play(at: 0)
    }

    func startLiveRadio(title: String, subtitle: String, stations: [InternetRadioStation], startAt index: Int = 0) {
        guard !stations.isEmpty else { return }
        clearRadioState()
        radioTitle = title
        radioSubtitle = subtitle
        isShuffled = false
        queue = stations.map(PlaybackItem.liveRadio)
        play(at: min(max(0, index), queue.count - 1))
    }

    func stopRadio() {
        clearRadioState()
        if isPlaying {
            player.pause()
            isPlaying = false
        }
    }

    private func clearRadioState() {
        radioRefillTask?.cancel()
        radioRefillTask = nil
        isRefillingRadio = false
        radioLoader = nil
        radioTitle = nil
        radioSubtitle = nil
        resetLiveMetadata()
        consecutiveRadioFailures = 0
    }

    private func resetLiveMetadata() {
        liveMetadata?.invalidate()
        liveMetadata = nil
        liveSpectrumAnalyzer = nil
        pollLiveSpectrum = nil
        if liveRadioTrack != nil { liveRadioTrack = nil }
    }

    func play(song: Song) {
        setQueue([song], startAt: 0)
    }

    func play(episode: PodcastEpisode, startAt: Double? = nil) {
        setQueue(items: [PlaybackItem.podcast(episode, startAt: startAt)], startAt: 0)
    }

    func setQueue(episodes: [PodcastEpisode], startAt index: Int, progress: (PodcastEpisode) -> Double? = { _ in nil }) {
        let items = episodes.map { episode in
            PlaybackItem.podcast(episode, startAt: progress(episode))
        }
        setQueue(items: items, startAt: index)
    }

    func setQueue(_ tracks: [LibraryTrack], startAt index: Int) {
        setQueue(items: tracks.map { PlaybackItem.local($0) }, startAt: index)
    }

    func play(at index: Int) {
        guard queue.indices.contains(index) else { return }
        currentIndex = index
        currentItem = queue[index]
        load(item: queue[index], autoplay: true)
    }

    func playItem(id: String) {
        guard let index = queue.firstIndex(where: { $0.id == id }) else { return }
        if index == currentIndex, let playerItem = player.currentItem, playerItem.status == .readyToPlay {
            if !isPlaying {
                player.play()
                isPlaying = true
            }
            return
        }
        play(at: index)
    }

    func togglePlayPause() {
        guard currentItem != nil else { return }
        if player.currentItem?.status == .failed {
            if let index = currentIndex { play(at: index) }
            return
        }
        if isPlaying {
            player.pause()
            isPlaying = false
        } else {
            player.play()
            isPlaying = true
        }
    }

    func next() {
        guard !queue.isEmpty else { return }
        if currentItem?.isLive == true {
            play(at: ((currentIndex ?? -1) + 1) % queue.count)
            return
        }
        if radioLoader == nil, isShuffled, queue.count > 1 {
            var index = currentIndex ?? 0
            while index == currentIndex {
                index = Int.random(in: 0..<queue.count)
            }
            play(at: index)
            return
        }
        if let current = currentIndex, current + 1 < queue.count {
            play(at: current + 1)
            return
        }
        if radioLoader != nil {
            refillRadio(autoAdvance: true)
            return
        }
        if repeatMode == .all {
            play(at: 0)
        } else {
            player.pause()
            isPlaying = false
        }
    }

    private func refillRadio(autoAdvance: Bool) {
        guard let loader = radioLoader, !isRefillingRadio else { return }
        isRefillingRadio = true
        radioRefillTask?.cancel()
        radioRefillTask = Task { [weak self] in
            let songs = await loader()
            guard let self, !Task.isCancelled else { return }
            self.isRefillingRadio = false
            let existing = Set(self.queue.map(\.dedupeKey))
            let fresh = songs.filter { !existing.contains(PlaybackItem.remote($0).dedupeKey) }
            guard !fresh.isEmpty else {
                if autoAdvance {
                    if self.repeatMode == .all {
                        self.play(at: 0)
                    } else {
                        self.player.pause()
                        self.isPlaying = false
                    }
                }
                return
            }
            let start = self.queue.count
            self.queue.append(contentsOf: fresh.map(PlaybackItem.remote))
            if autoAdvance {
                self.play(at: start)
            }
        }
    }

    func previous() {
        guard !queue.isEmpty else { return }
        if currentItem?.isLive == true {
            play(at: ((currentIndex ?? 0) - 1 + queue.count) % queue.count)
            return
        }
        if currentTime > 3 {
            seek(toSeconds: 0)
            return
        }
        if let current = currentIndex, current > 0 {
            play(at: current - 1)
            return
        }
        if repeatMode == .all {
            play(at: queue.count - 1)
        } else {
            seek(toSeconds: 0)
        }
    }

    func seek(toFraction fraction: Double) {
        seek(toSeconds: duration * min(1, max(0, fraction)))
    }

    func seek(toSeconds seconds: Double) {
        guard duration > 0 else { return }
        let target = min(max(0, seconds), duration)
        player.seek(to: CMTime(seconds: target, preferredTimescale: 600))
        preciseTime = target
        currentTime = target
        updateLyricIndex(at: target)
    }

    func cycleRepeatMode() {
        repeatMode = repeatMode.next()
    }

    func toggleShuffle() {
        isShuffled.toggle()
    }

    func jumpToQueueItem(_ id: String) {
        playItem(id: id)
    }

    @discardableResult
    func playNext(_ item: PlaybackItem) -> Bool {
        guard !queue.contains(where: { $0.dedupeKey == item.dedupeKey }) else { return false }
        if let currentIndex, queue.indices.contains(currentIndex) {
            queue.insert(item, at: currentIndex + 1)
        } else {
            queue.append(item)
            play(at: queue.count - 1)
        }
        return true
    }

    @discardableResult
    func appendToQueue(_ item: PlaybackItem) -> Bool {
        guard !queue.contains(where: { $0.dedupeKey == item.dedupeKey }) else { return false }
        queue.append(item)
        if currentItem == nil {
            play(at: queue.count - 1)
        }
        return true
    }

    func removeFromQueue(_ id: String) {
        guard let index = queue.firstIndex(where: { $0.id == id }) else { return }
        queue.remove(at: index)
        if queue.isEmpty {
            clearRadioState()
            currentItem = nil
            currentIndex = nil
            player.replaceCurrentItem(with: nil)
            player.pause()
            isPlaying = false
            duration = 0
            currentTime = 0
            preciseTime = 0
            lyrics = []
            currentLyricIndex = nil
            isExpanded = false
            isQueueVisible = false
            return
        }
        if index < (currentIndex ?? 0) {
            currentIndex = (currentIndex ?? 1) - 1
        } else if index == currentIndex {
            play(at: min(index, queue.count - 1))
        }
    }

    private func load(item: PlaybackItem, autoplay: Bool) {
        loadGeneration += 1
        let generation = loadGeneration
        loadTask?.cancel()
        lyricTask?.cancel()
        liveStatusObservation?.invalidate()
        liveStatusObservation = nil
        resetLiveMetadata()
        pendingLiveStart = nil
        player.pause()
        isPlaying = false
        isResolving = true
        currentTime = 0
        preciseTime = 0
        let expectedDuration = item.durationHint ?? 0
        duration = expectedDuration
        isPreview = false
        playbackSource = nil
        lyrics = []
        currentLyricIndex = nil
        lastPodcastWrite = -1

        loadTask = Task { [weak self] in
            guard let self else { return }
            do {
                if let station = item.liveStation {
                    let asset = AVURLAsset(url: station.streamURL)
                    let playerItem = AVPlayerItem(asset: asset)
                    let analyzer = SpectrumAnalyzer()
                    self.liveSpectrumAnalyzer = analyzer
                    #if compiler(>=6.4)
                    if !station.streamURL.isFileURL, #available(macOS 27.0, *) {
                        let streamSpectrum = RadioStreamSpectrum(item: playerItem, analyzer: analyzer)
                        self.pollLiveSpectrum = { streamSpectrum.poll() }
                    }
                    #endif
                    self.isPreview = false
                    self.duration = 0
                    self.lyrics = []
                    self.currentLyricIndex = nil
                    self.liveMetadata = RadioLiveMetadata(item: playerItem, station: station) { [weak self, weak playerItem] track in
                        guard let self, let playerItem,
                              generation == self.loadGeneration, self.player.currentItem === playerItem,
                              self.liveRadioTrack != track else { return }
                        self.liveRadioTrack = track
                    }
                    self.player.replaceCurrentItem(with: playerItem)
                    self.liveStatusObservation = playerItem.observe(\.status, options: [.new]) { [weak self] observed, _ in
                        guard observed.status == .failed else { return }
                        Task { @MainActor [weak self] in
                            guard let self,
                                  generation == self.loadGeneration,
                                  self.player.currentItem === playerItem else { return }
                            self.handleLiveFailure(message: observed.error?.localizedDescription)
                        }
                    }
                    self.isLoadingLyrics = false
                    self.isResolving = false
                    self.pendingLiveStart = item
                    if autoplay {
                        self.player.play()
                        self.isPlaying = true
                    }
                    if !station.isHLS, pollLiveSpectrum == nil {
                        Task { [weak self] in
                            guard let track = try? await asset.loadTracks(withMediaType: .audio).first,
                                  let self, generation == self.loadGeneration,
                                  self.player.currentItem === playerItem else { return }
                            analyzer.attach(to: playerItem, track: track)
                        }
                    }
                    return
                }

                if let episode = item.episode {
                    let playbackURL: URL
                    var resolvedHeaders = item.httpHeaders
                    if let local = item.localURL {
                        playbackURL = local
                    } else if let stream = item.streamURL {
                        playbackURL = stream
                    } else {
                        let audio = try await PodcastClient.shared.resolve(episode: episode)
                        playbackURL = audio.url
                        resolvedHeaders = audio.headers
                    }
                    guard generation == self.loadGeneration else { return }
                    self.isPreview = false
                    var assetOptions: [String: Any] = [:]
                    if !resolvedHeaders.isEmpty {
                        assetOptions["AVURLAssetHTTPHeaderFieldsKey"] = resolvedHeaders
                    }
                    let asset = assetOptions.isEmpty
                        ? AVURLAsset(url: playbackURL)
                        : AVURLAsset(url: playbackURL, options: assetOptions)
                    let playerItem = AVPlayerItem(asset: asset)
                    if let audioTrack = try? await asset.loadTracks(withMediaType: .audio).first {
                        self.spectrumAnalyzer.attach(to: playerItem, track: audioTrack)
                    }
                    guard generation == self.loadGeneration else { return }
                    self.player.replaceCurrentItem(with: playerItem)
                    if let resolved = try? await asset.load(.duration) {
                        let seconds = resolved.seconds
                        if seconds.isFinite, seconds > 0 {
                            self.duration = seconds
                            if let index = self.currentIndex, self.queue.indices.contains(index) {
                                self.queue[index].durationHint = seconds
                            }
                        }
                    }
                    if let start = item.startAt, start > 2,
                       self.duration <= 0 || start < self.duration - 3 {
                        _ = await self.player.seek(
                            to: CMTime(seconds: start, preferredTimescale: 600),
                            toleranceBefore: .zero,
                            toleranceAfter: .zero
                        )
                        self.preciseTime = start
                        self.currentTime = start
                    }
                    self.isResolving = false
                    self.consecutiveRadioFailures = 0
                    if autoplay {
                        self.player.play()
                        self.isPlaying = true
                        self.onTrackStarted?(item)
                    }
                    return
                }

                let playbackURL: URL
                let previewFlag: Bool
                var audioSource = item.song?.source
                var resolvedHeaders: [String: String] = [:]
                if let local = item.localURL {
                    playbackURL = local
                    previewFlag = false
                } else if let song = item.song {
                    let audio = try await StreamService.playbackAudio(song: song)
                    playbackURL = audio.url
                    previewFlag = audio.isPreview
                    resolvedHeaders = audio.headers
                    audioSource = audio.alternateSource ?? audioSource
                } else {
                    throw MusicError.noDownloadURL("缺少可播放地址")
                }
                guard generation == self.loadGeneration else { return }
                self.isPreview = previewFlag

                var assetOptions: [String: Any] = [:]
                if !resolvedHeaders.isEmpty {
                    assetOptions["AVURLAssetHTTPHeaderFieldsKey"] = resolvedHeaders
                }
                if item.song?.source == .bilibili {
                    assetOptions["AVURLAssetOutOfBandMIMETypeKey"] = "audio/mp4"
                }
                let asset = assetOptions.isEmpty
                    ? AVURLAsset(url: playbackURL)
                    : AVURLAsset(url: playbackURL, options: assetOptions)
                let playerItem = AVPlayerItem(asset: asset)
                if let audioTrack = try? await asset.loadTracks(withMediaType: .audio).first {
                    self.spectrumAnalyzer.attach(to: playerItem, track: audioTrack)
                }
                guard generation == self.loadGeneration else { return }
                self.player.replaceCurrentItem(with: playerItem)
                self.playbackSource = audioSource
                if let resolved = try? await asset.load(.duration) {
                    let seconds = resolved.seconds
                    if seconds.isFinite, seconds > 0, generation == self.loadGeneration {
                        self.duration = seconds
                        if expectedDuration > 0 {
                            self.isPreview = previewFlag || seconds < expectedDuration * 0.9
                        }
                        if let index = self.currentIndex, self.queue.indices.contains(index) {
                            self.queue[index].durationHint = seconds
                        }
                    }
                }
                guard generation == self.loadGeneration else { return }
                self.isResolving = false
                self.consecutiveRadioFailures = 0
                if autoplay {
                    self.player.play()
                    self.isPlaying = true
                    self.onTrackStarted?(item)
                }
                self.loadLyrics(for: item, generation: generation)
            } catch {
                guard generation == self.loadGeneration else { return }
                self.isResolving = false
                self.isPlaying = false
                if item.isLive {
                    self.handleLiveFailure(message: error.localizedDescription)
                    return
                }
                if self.radioLoader != nil {
                    self.consecutiveRadioFailures += 1
                    if self.consecutiveRadioFailures <= 5 {
                        self.next()
                    } else {
                        self.consecutiveRadioFailures = 0
                        self.player.pause()
                        self.isPlaying = false
                    }
                    return
                }
                self.alert = PlayerAlert(message: error.localizedDescription)
            }
        }
    }

    private func loadLyrics(for item: PlaybackItem, generation: Int) {
        lyrics = []
        currentLyricIndex = nil
        guard !item.isLive, item.episode == nil, item.localURL != nil || item.song != nil else { return }

        if let local = item.localURL {
            let sidecar = local.deletingPathExtension().appendingPathExtension("lrc")
            if let content = try? String(contentsOf: sidecar, encoding: .utf8) {
                lyrics = LyricParser.parse(content)
                return
            }
        }
        guard let song = item.song else { return }

        isLoadingLyrics = true
        lyricTask = Task { [weak self] in
            let content = try? await DownloadService.lyric(for: song)
            guard let self, generation == self.loadGeneration else { return }
            self.isLoadingLyrics = false
            if let content, !content.isEmpty {
                self.lyrics = LyricParser.parse(content)
            }
        }
    }

    private func handleTrackEnd() {
        if currentItem?.isLive == true {
            next()
            return
        }
        if let episode = currentItem?.episode {
            onPodcastProgress?(episode, duration, duration)
        }
        if repeatMode == .one {
            seek(toSeconds: 0)
            player.play()
            isPlaying = true
        } else {
            next()
        }
    }

    private func tick(time: Double) {
        if time.isFinite, time >= 0 {
            preciseTime = time
            if Int(time) != Int(currentTime) {
                currentTime = time
            }
        }
        if currentItem?.isLive != true,
           let itemDuration = player.currentItem?.duration.seconds,
           itemDuration.isFinite, itemDuration > 0 {
            duration = itemDuration
        }
        switch player.timeControlStatus {
        case .playing:
            isPlaying = true
            liveMetadata?.startPolling()
            if let started = pendingLiveStart {
                pendingLiveStart = nil
                consecutiveRadioFailures = 0
                onTrackStarted?(started)
            }
        case .paused:
            isPlaying = false
            liveMetadata?.stopPolling()
        default:
            break
        }
        if let episode = currentItem?.episode, duration > 0,
           preciseTime - lastPodcastWrite >= 5 || (lastPodcastWrite < 0 && preciseTime > 1) {
            lastPodcastWrite = preciseTime
            onPodcastProgress?(episode, preciseTime, duration)
        }
        updateLyricIndex(at: preciseTime)
    }

    private func handleLiveFailure(message: String?) {
        let generation = loadGeneration
        guard handledLiveFailureGeneration != generation else { return }
        handledLiveFailureGeneration = generation
        resetLiveMetadata()
        pendingLiveStart = nil
        consecutiveRadioFailures += 1
        if consecutiveRadioFailures < min(queue.count, 6) {
            next()
            return
        }
        consecutiveRadioFailures = 0
        player.pause()
        isPlaying = false
        let name = currentItem?.title ?? "该电台"
        alert = PlayerAlert(
            message: message.map { "\(name) 暂时无法播放：\($0)" } ?? "\(name) 暂时无法播放，请稍后重试。"
        )
    }

    private func updateLyricIndex(at time: Double) {
        guard !lyrics.isEmpty else {
            if currentLyricIndex != nil { currentLyricIndex = nil }
            return
        }
        var low = 0
        var high = lyrics.count - 1
        var found: Int?
        while low <= high {
            let mid = (low + high) / 2
            if lyrics[mid].time <= time + 0.12 {
                found = mid
                low = mid + 1
            } else {
                high = mid - 1
            }
        }
        if currentLyricIndex != found {
            currentLyricIndex = found
        }
    }
}
