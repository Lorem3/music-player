import AppKit
import SwiftUI

/// Draws the animated waveform inside its own Core Animation layer so the
/// 24 fps updates never trigger a full-window SwiftUI transaction.
struct WaveformLayerView: NSViewRepresentable {
    var isPlaying: Bool
    var progress: Double
    var spectrum: [Double]
    var pulse: Double
    var liveSpectrum: (() -> (bands: [Double], level: Double))?
    var liveProgress: (() -> Double)?
    var scrubFraction: Double?

    func makeNSView(context: Context) -> WaveformBarsView {
        WaveformBarsView()
    }

    func updateNSView(_ view: WaveformBarsView, context: Context) {
        view.isPlaying = isPlaying
        view.progress = progress
        view.spectrum = spectrum
        view.pulse = pulse
        view.liveSpectrum = liveSpectrum
        view.liveProgress = liveProgress
        view.scrubFraction = scrubFraction
        view.syncAnimation()
        view.needsDisplay = true
    }
}

final class WaveformBarsView: NSView {
    var isPlaying = false
    var progress: Double = 0
    var spectrum: [Double] = []
    var pulse: Double = 0
    var liveSpectrum: (() -> (bands: [Double], level: Double))?
    var liveProgress: (() -> Double)?
    var scrubFraction: Double?

    private var timer: Timer?

    private static let spacing: CGFloat = 2
    private static let accent = NSColor(srgbRed: 0x5F / 255, green: 0xE0 / 255, blue: 0xCE / 255, alpha: 1)
    private static let unplayed = NSColor(white: 1, alpha: 0.16)
    private static let headIdle = NSColor(white: 1, alpha: 0.45)
    private static let headActive = NSColor(white: 1, alpha: 0.9)

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
    }

    deinit {
        timer?.invalidate()
    }

    func syncAnimation() {
        if isPlaying {
            guard timer == nil else { return }
            let timer = Timer(timeInterval: 1.0 / 24.0, repeats: true) { [weak self] _ in
                self?.tick()
            }
            RunLoop.main.add(timer, forMode: .common)
            self.timer = timer
        } else {
            timer?.invalidate()
            timer = nil
        }
    }

    private func tick() {
        guard let window, window.occlusionState.contains(.visible) else { return }
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        let width = bounds.width
        let height = bounds.height
        guard width > 0, height > 0 else { return }

        context.clear(bounds)

        let live = liveSpectrum?()
        let bands = live?.bands ?? spectrum
        let impulse = live?.level ?? pulse
        let shown = scrubFraction ?? liveProgress?() ?? progress
        let barCount = max(12, min(160, Int(width / 3.4)))
        let slot = width / CGFloat(barCount)
        let barWidth = max(1, slot - Self.spacing)
        let t = Date().timeIntervalSinceReferenceDate
        let beat = pow(max(0, sin(t * 2 * .pi * 1.7)), 10)

        for index in 0..<barCount {
            let base = 0.18 + 0.82 * abs(sin(Double(index) * 0.71) * cos(Double(index) * 0.19))
            let wobble = 0.5 + 0.5 * sin(t * 5.1 + Double(index) * 0.55)
            let played = (CGFloat(index) + 0.5) / CGFloat(barCount) <= shown
            let level: Double
            if !bands.isEmpty {
                let position = barCount > 1 ? Double(index) / Double(barCount - 1) : 0
                let scaled = position * Double(bands.count - 1)
                let lowIndex = min(bands.count - 1, max(0, Int(scaled)))
                let highIndex = min(bands.count - 1, lowIndex + 1)
                let blend = scaled - Double(lowIndex)
                let value = bands[lowIndex] * (1 - blend) + bands[highIndex] * blend
                let shaped = pow(max(0, value), 1.35)
                let pump = 0.72 + 0.45 * min(1, max(0, impulse))
                let seed = Double(index) * 0.618
                let textureWobble = 0.5 + 0.5 * sin(t * (1.6 + 1.6 * abs(sin(seed))) + seed * 6.1)
                let texture = 0.8 + 0.2 * textureWobble
                level = (0.05 + 0.85 * shaped) * pump * texture
            } else if isPlaying {
                level = played
                    ? base * (0.52 + 0.36 * wobble + 0.4 * beat)
                    : base * (0.9 + 0.1 * sin(t * 1.3 + Double(index) * 0.3))
            } else {
                level = base
            }
            let clamped = min(1, max(0.05, level))
            let barHeight = max(2.5, CGFloat(clamped) * height)
            let x = CGFloat(index) * slot + (slot - barWidth) / 2
            let rect = CGRect(x: x, y: (height - barHeight) / 2, width: barWidth, height: barHeight)
            context.setFillColor((played ? Self.accent : Self.unplayed).cgColor)
            context.addPath(CGPath(roundedRect: rect, cornerWidth: barWidth / 2, cornerHeight: barWidth / 2, transform: nil))
            context.fillPath()
        }

        let headX = min(max(CGFloat(shown) * width, 0.75), width - 0.75)
        context.setStrokeColor((scrubFraction == nil ? Self.headIdle : Self.headActive).cgColor)
        context.setLineWidth(1.2)
        context.move(to: CGPoint(x: headX, y: 0))
        context.addLine(to: CGPoint(x: headX, y: height))
        context.strokePath()
    }
}
