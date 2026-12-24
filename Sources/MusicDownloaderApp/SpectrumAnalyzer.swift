import AVFoundation
import Accelerate
import Foundation

final class SpectrumAnalyzer: @unchecked Sendable {
    static let bandCount = 48
    static let pulseLifetime: TimeInterval = 1.66
    static let sustainedPulseLifetime: TimeInterval = 4.75
    private static let pulseSpacing: TimeInterval = 0.23
    private static let sustainedPulseSpacing: TimeInterval = 1.20

    struct Pulse {
        let startedAt: TimeInterval
        let strength: Double
    }

    struct LiveSnapshot {
        let bands: [Double]
        let pulses: [Pulse]
        let sustainedPulses: [Pulse]
    }

    private let fftSize = 2048
    private let log2n = vDSP_Length(11)
    private var fftSetup: FFTSetup?
    private var window = [Float]()
    private var windowed = [Float]()
    private var samples = [Float]()
    private var real = [Float]()
    private var imag = [Float]()
    private var magnitudes = [Float]()
    private var bandRanges = [Range<Int>]()
    private var onsetRanges = [Range<Int>]()
    private var previousOnsetBands = [Double](repeating: -72, count: 8)
    private var onsetFloor = 0.0
    private var bufferedFrames = 0
    private var scratch = [Double](repeating: 0, count: SpectrumAnalyzer.bandCount)
    private var latest = [Double](repeating: 0, count: SpectrumAnalyzer.bandCount)
    private var display = [Double](repeating: 0, count: SpectrumAnalyzer.bandCount)
    private var baselines = [Double](repeating: 0, count: SpectrumAnalyzer.bandCount)
    private var latestLevel: Double = 0
    private var latestOnset: Double = 0
    private var latestAudioTime: TimeInterval = -.infinity
    private var recentPulses: [Pulse] = []
    private var sustainedPulses: [Pulse] = []

    private var sampleRate: Double = 44_100
    private enum PCMEncoding {
        case float32, int16, int32
    }

    private var encoding: PCMEncoding?
    private var isNonInterleaved = true
    private var channelCount = 0
    private let lock = NSLock()
    private let dspLock = NSLock()

    deinit {
        if let fftSetup { vDSP_destroy_fftsetup(fftSetup) }
    }

    func attach(to item: AVPlayerItem, track: AVAssetTrack) {
        let reference = Unmanaged.passRetained(SpectrumTapSource(analyzer: self, item: item))
        var callbacks = MTAudioProcessingTapCallbacks(
            version: kMTAudioProcessingTapCallbacksVersion_0,
            clientInfo: reference.toOpaque(),
            init: spectrumTapInit,
            finalize: spectrumTapFinalize,
            prepare: spectrumTapPrepare,
            unprepare: spectrumTapUnprepare,
            process: spectrumTapProcess
        )
        var tapOut: MTAudioProcessingTap?
        let status = MTAudioProcessingTapCreate(
            kCFAllocatorDefault,
            &callbacks,
            kMTAudioProcessingTapCreationFlag_PostEffects,
            &tapOut
        )
        guard status == noErr, let tap = tapOut else {
            reference.release()
            return
        }
        let parameters = AVMutableAudioMixInputParameters(track: track)
        parameters.audioTapProcessor = tap
        let mix = AVMutableAudioMix()
        mix.inputParameters = [parameters]
        item.audioMix = mix
    }

    func snapshot() -> (bands: [Double], level: Double) {
        lock.lock()
        defer { lock.unlock() }
        return (display, max(latestOnset, latestLevel * 0.45))
    }

    func liveSnapshot() -> LiveSnapshot? {
        lock.lock()
        defer { lock.unlock() }
        guard ProcessInfo.processInfo.systemUptime - latestAudioTime < 0.5 else { return nil }
        return LiveSnapshot(bands: display, pulses: recentPulses, sustainedPulses: sustainedPulses)
    }

    func prepare(format: AudioStreamBasicDescription) {
        dspLock.lock()
        defer { dspLock.unlock() }
        sampleRate = format.mSampleRate > 0 ? format.mSampleRate : 44_100
        isNonInterleaved = (format.mFormatFlags & kAudioFormatFlagIsNonInterleaved) != 0
        channelCount = Int(format.mChannelsPerFrame)
        encoding = nil
        if format.mFormatID == kAudioFormatLinearPCM, channelCount > 0,
           (format.mFormatFlags & kAudioFormatFlagIsBigEndian) == 0 {
            let bytes = Int(format.mBytesPerFrame) / (isNonInterleaved ? 1 : channelCount)
            let flags = format.mFormatFlags
            if flags & kAudioFormatFlagIsFloat != 0, bytes == 4 {
                encoding = .float32
            } else if flags & kAudioFormatFlagIsSignedInteger != 0 {
                if bytes == 2 { encoding = .int16 }
                if bytes == 4 { encoding = .int32 }
            }
        }
        bufferedFrames = 0
        previousOnsetBands = [Double](repeating: -72, count: 8)
        onsetFloor = 0

        if fftSetup == nil {
            fftSetup = vDSP_create_fftsetup(log2n, FFTRadix(kFFTRadix2))
            window = [Float](repeating: 0, count: fftSize)
            window.withUnsafeMutableBufferPointer { pointer in
                vDSP_hann_window(pointer.baseAddress!, vDSP_Length(fftSize), Int32(vDSP_HANN_NORM))
            }
            windowed = [Float](repeating: 0, count: fftSize)
            samples = [Float](repeating: 0, count: fftSize)
            real = [Float](repeating: 0, count: fftSize / 2)
            imag = [Float](repeating: 0, count: fftSize / 2)
            magnitudes = [Float](repeating: 0, count: fftSize / 2)
        }

        let binWidth = sampleRate / Double(fftSize)
        let fMax = min(16_000, sampleRate / 2)
        let fMin = 40.0
        var ranges = [Range<Int>]()
        ranges.reserveCapacity(Self.bandCount)
        for band in 0..<Self.bandCount {
            let low = fMin * pow(fMax / fMin, Double(band) / Double(Self.bandCount))
            let high = fMin * pow(fMax / fMin, Double(band + 1) / Double(Self.bandCount))
            let start = max(1, Int(low / binWidth))
            let end = min(fftSize / 2, max(start + 1, Int(high / binWidth)))
            ranges.append(start..<end)
        }
        bandRanges = ranges
        let edges = [42.0, 90, 165, 310, 620, 1_240, 2_500, 5_000, 11_000]
        onsetRanges = zip(edges, edges.dropFirst()).map { low, high in
            let start = min(fftSize / 2 - 1, max(1, Int(low / binWidth)))
            let end = min(fftSize / 2, max(start + 1, Int(high / binWidth)))
            return start..<end
        }

        lock.lock()
        latest = [Double](repeating: 0, count: Self.bandCount)
        display = [Double](repeating: 0, count: Self.bandCount)
        baselines = [Double](repeating: 0, count: Self.bandCount)
        latestLevel = 0
        latestOnset = 0
        latestAudioTime = -.infinity
        recentPulses.removeAll(keepingCapacity: true)
        sustainedPulses.removeAll(keepingCapacity: true)
        lock.unlock()
    }

    fileprivate func process(buffers: UnsafeMutableAudioBufferListPointer, frames: Int,
                             endingAt playbackEndTime: TimeInterval? = nil) {
        dspLock.lock()
        defer { dspLock.unlock() }
        guard let encoding, frames > 0 else { return }
        guard buffers.count > 0, let data = buffers[0].mData else { return }
        guard let setup = fftSetup, bandRanges.count == Self.bandCount else { return }

        let stride = isNonInterleaved ? 1 : max(1, Int(buffers[0].mNumberChannels))
        let receivedAt = ProcessInfo.processInfo.systemUptime
        let endTime = playbackEndTime ?? receivedAt
        let hop = fftSize / 2
        let floatSamples = data.assumingMemoryBound(to: Float.self)
        let int16Samples = data.assumingMemoryBound(to: Int16.self)
        let int32Samples = data.assumingMemoryBound(to: Int32.self)
        var offset = 0
        while offset < frames {
            let count = min(frames - offset, fftSize - bufferedFrames)
            for index in 0..<count {
                let source = (offset + index) * stride
                let value: Float
                switch encoding {
                case .float32: value = floatSamples[source]
                case .int16: value = Float(int16Samples[source]) * (1 / 32_768)
                case .int32: value = Float(int32Samples[source]) * (1 / 2_147_483_648)
                }
                samples[bufferedFrames + index] = value
            }
            bufferedFrames += count
            offset += count
            if bufferedFrames == fftSize {
                analyze(setup, at: endTime - Double(frames - offset + hop) / sampleRate, receivedAt: receivedAt)
                for index in 0..<hop { samples[index] = samples[index + hop] }
                bufferedFrames = hop
            }
        }
    }

    private func analyze(_ setup: FFTSetup, at audioTime: TimeInterval, receivedAt: TimeInterval) {
        vDSP_vmul(samples, 1, window, 1, &windowed, 1, vDSP_Length(fftSize))

        windowed.withUnsafeBufferPointer { input in
            real.withUnsafeMutableBufferPointer { realPointer in
                imag.withUnsafeMutableBufferPointer { imagPointer in
                    magnitudes.withUnsafeMutableBufferPointer { magnitudePointer in
                        guard let inBase = input.baseAddress,
                              let realBase = realPointer.baseAddress,
                              let imagBase = imagPointer.baseAddress,
                              let magnitudeBase = magnitudePointer.baseAddress else { return }
                        var split = DSPSplitComplex(realp: realBase, imagp: imagBase)
                        inBase.withMemoryRebound(to: DSPComplex.self, capacity: fftSize / 2) { complex in
                            vDSP_ctoz(complex, 2, &split, 1, vDSP_Length(fftSize / 2))
                        }
                        vDSP_fft_zrip(setup, &split, 1, log2n, FFTDirection(FFT_FORWARD))
                        vDSP_zvabs(&split, 1, magnitudeBase, 1, vDSP_Length(fftSize / 2))

                        let scale = 1.0 / Float(fftSize)
                        for (band, range) in bandRanges.enumerated() {
                            var peak: Float = 0
                            for bin in range {
                                let value = magnitudeBase[bin] * scale
                                if value > peak { peak = value }
                            }
                            let db = 20 * log10(max(Double(peak), 1e-7))
                            let normalized = min(1, max(0, (db + 60) / 60))
                            scratch[band] = pow(normalized, 0.7)
                        }
                    }
                }
            }
        }

        var flux = 0.0
        var signal = -72.0
        for (index, range) in onsetRanges.enumerated() {
            let power = range.reduce(0.0) { sum, bin in
                let magnitude = Double(magnitudes[bin]) / Double(fftSize)
                return sum + magnitude * magnitude
            }
            let band = max(-72, 10 * log10(max(power, 1e-8)))
            signal = max(signal, band)
            let rise = band - previousOnsetBands[index]
            flux += max(0, min(12, rise) - 0.42) * (index < 3 ? 1.0 : 0.68)
            previousOnsetBands[index] += rise * 0.58
        }
        let threshold = max(2.4, onsetFloor * 2.0 + 1.4)
        onsetFloor += (min(flux, threshold * 1.5) - onsetFloor) * 0.10

        lock.lock()
        for index in 0..<Self.bandCount {
            let smoothed = max(scratch[index], latest[index] * 0.82)
            latest[index] = smoothed
            let ratio = smoothed / max(baselines[index], 0.1)
            let emphasis = min(1.25, max(0.8, 0.6 + 0.4 * ratio))
            display[index] = min(1, smoothed * emphasis)
            baselines[index] = baselines[index] * 0.98 + smoothed * 0.02
        }
        let low = scratch[0..<8].reduce(0, +) / 8
        let overall = scratch.reduce(0, +) / Double(Self.bandCount)
        let energy = min(1, low * 0.72 + overall * 0.42)
        let rise = max(0, energy - latestLevel)
        if flux > threshold, signal > -55, audioTime - (recentPulses.last?.startedAt ?? -.infinity) >= Self.pulseSpacing {
            recentPulses.removeAll { audioTime - $0.startedAt >= Self.pulseLifetime }
            let strength = min(1, 0.55 + (flux / threshold - 1) * 0.27)
            let pulse = Pulse(startedAt: audioTime, strength: strength)
            recentPulses.append(pulse)
            if audioTime - (sustainedPulses.last?.startedAt ?? -.infinity) >= Self.sustainedPulseSpacing {
                sustainedPulses.removeAll { audioTime - $0.startedAt >= Self.sustainedPulseLifetime }
                sustainedPulses.append(pulse)
            }
        }
        latestLevel = max(energy, latestLevel * 0.8)
        latestOnset = max(min(1, rise * 7), latestOnset * 0.75)
        latestAudioTime = receivedAt
        lock.unlock()
    }

    func consume(_ sample: CMSampleBuffer, endingAt: TimeInterval) {
        try? sample.withAudioBufferList { buffers, _ in
            process(buffers: buffers, frames: sample.numSamples, endingAt: endingAt)
        }
    }
}

private final class SpectrumTapSource {
    let analyzer: SpectrumAnalyzer
    weak var item: AVPlayerItem?

    init(analyzer: SpectrumAnalyzer, item: AVPlayerItem) {
        self.analyzer = analyzer
        self.item = item
    }
}

private func source(from tap: MTAudioProcessingTap) -> Unmanaged<SpectrumTapSource> {
    Unmanaged<SpectrumTapSource>.fromOpaque(MTAudioProcessingTapGetStorage(tap))
}

private func spectrumTapInit(
    _ tap: MTAudioProcessingTap,
    _ clientInfo: UnsafeMutableRawPointer?,
    _ tapStorageOut: UnsafeMutablePointer<UnsafeMutableRawPointer?>
) {
    tapStorageOut.pointee = clientInfo
}

private func spectrumTapFinalize(_ tap: MTAudioProcessingTap) {
    source(from: tap).release()
}

private func spectrumTapPrepare(
    _ tap: MTAudioProcessingTap,
    _ maxFrames: CMItemCount,
    _ processingFormat: UnsafePointer<AudioStreamBasicDescription>
) {
    source(from: tap).takeUnretainedValue().analyzer.prepare(format: processingFormat.pointee)
}

private func spectrumTapUnprepare(_ tap: MTAudioProcessingTap) {}

private func spectrumTapProcess(
    _ tap: MTAudioProcessingTap,
    _ numberFrames: CMItemCount,
    _ tapFlags: MTAudioProcessingTapFlags,
    _ bufferListInOut: UnsafeMutablePointer<AudioBufferList>,
    _ numberFramesOut: UnsafeMutablePointer<CMItemCount>,
    _ flagsOut: UnsafeMutablePointer<MTAudioProcessingTapFlags>
) {
    var range = CMTimeRange.invalid
    let status = MTAudioProcessingTapGetSourceAudio(
        tap,
        numberFrames,
        bufferListInOut,
        flagsOut,
        &range,
        numberFramesOut
    )
    guard status == noErr else { return }
    let tapSource = source(from: tap).takeUnretainedValue()
    var playbackEndTime: TimeInterval?
    if let timebase = tapSource.item?.timebase, range.isValid {
        let remaining = (range.end - CMTimebaseGetTime(timebase)).seconds
        if remaining.isFinite { playbackEndTime = ProcessInfo.processInfo.systemUptime + remaining }
    }
    tapSource.analyzer.process(
        buffers: UnsafeMutableAudioBufferListPointer(bufferListInOut),
        frames: Int(numberFramesOut.pointee),
        endingAt: playbackEndTime
    )
}
