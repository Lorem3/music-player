import AVFoundation

#if compiler(>=6.4)
@available(macOS 27.0, *)
@MainActor
final class RadioStreamSpectrum {
    private weak var item: AVPlayerItem?
    private let analyzer: SpectrumAnalyzer
    private let output: AVPlayerItemSampleBufferOutput
    private var pending: CMReadySampleBuffer<CMSampleBuffer.DynamicContent>?
    private var format: CMAudioFormatDescription?

    init(item: AVPlayerItem, analyzer: SpectrumAnalyzer) {
        self.item = item
        self.analyzer = analyzer
        let pcm = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 2)
        let configuration = AVPlayerItemSampleBufferOutputAudioConfiguration()
        configuration.requestedAudioFormat = pcm?.formatDescription
        output = AVPlayerItemSampleBufferOutput(configuration: configuration)
        item.add(output)
    }

    func poll() {
        guard let item else { return }
        let now = item.currentTime().seconds
        guard now.isFinite else { return }
        let hostTime = ProcessInfo.processInfo.systemUptime

        for _ in 0..<36 {
            guard let buffer = pending ?? output.nextAvailableSampleBuffer()?.sampleBuffer else { return }
            let time = buffer.withUnsafeSampleBuffer { CMSampleBufferGetOutputPresentationTimeStamp($0).seconds }
            if time.isFinite, time > now + 0.045 {
                pending = buffer
                return
            }
            pending = nil
            buffer.withUnsafeSampleBuffer { sample in
                guard time.isFinite, sample.numSamples > 0, let description = sample.formatDescription,
                      let audioFormat = CMAudioFormatDescriptionGetStreamBasicDescription(description) else { return }
                let sampleRate = audioFormat.pointee.mSampleRate
                guard sampleRate > 0 else { return }
                let end = time + Double(sample.numSamples) / sampleRate
                guard end >= now - 0.20 else { return }
                if format.map({ !CFEqual($0, description) }) ?? true {
                    format = description
                    analyzer.prepare(format: audioFormat.pointee)
                }
                analyzer.consume(sample, endingAt: hostTime + end - now)
            }
        }
    }
}
#endif
