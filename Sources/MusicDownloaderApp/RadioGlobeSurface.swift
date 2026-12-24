import AppKit
import MetalKit
import simd
import SwiftUI

enum RadioGlobeInput {
    case hover(CGPoint?)
    case drag(CGSize)
    case endDrag
    case click(CGPoint, count: Int)
    case zoom(Double)
}

enum RadioParticleMode: Int, CaseIterable {
    case globe, galaxy, orbits, blackHole, meditation

    var title: String {
        switch self {
        case .globe: return "粒子地球"
        case .galaxy: return "3D 粒子银河"
        case .orbits: return "顶视星轨"
        case .blackHole: return "黑洞"
        case .meditation: return "冥想"
        }
    }

    func stepping(_ direction: Int) -> Self {
        let modes = Self.allCases
        return modes[(rawValue + direction + modes.count) % modes.count]
    }
}

enum RadioMeditationScene: Int, CaseIterable {
    case summit, starSea, halo

    var title: String {
        switch self {
        case .summit: return "高山云海"
        case .starSea: return "银河星海"
        case .halo: return "能量光环"
        }
    }
}

struct RadioParticleAudio {
    let low: SIMD4<Float>
    let middle: SIMD4<Float>
    let high: SIMD4<Float>
    let pulses: [SIMD4<Float>]
    let lunarPulseAges: SIMD4<Float>
    let lunarPulseStrengths: SIMD4<Float>

    init(bands: [Double] = [], pulses: [SpectrumAnalyzer.Pulse] = [],
         sustainedPulses: [SpectrumAnalyzer.Pulse] = []) {
        func group(_ offset: Int) -> SIMD4<Float> {
            var result = SIMD4<Float>.zero
            for lane in 0..<4 {
                let values = bands.dropFirst((offset + lane) * 4).prefix(4)
                let peak = values.max() ?? 0
                result[lane] = Float(min(1, max(0, (peak - 0.05) / 0.95)))
            }
            return result
        }
        low = group(0)
        middle = group(4)
        high = group(8)
        let now = ProcessInfo.processInfo.systemUptime
        self.pulses = pulses.compactMap { pulse in
            let age = now - pulse.startedAt
            guard age >= 0, age < SpectrumAnalyzer.pulseLifetime else { return nil }
            let seed = UInt16(truncatingIfNeeded: UInt64(pulse.startedAt * 1_000))
            return SIMD4(Float(age), Float(pulse.strength), Float(seed), 0)
        }
        let current = sustainedPulses.filter {
            let age = now - $0.startedAt
            return age >= 0 && age < SpectrumAnalyzer.sustainedPulseLifetime
        }
        var ages = SIMD4<Float>.zero
        var strengths = SIMD4<Float>.zero
        for (index, pulse) in current.suffix(4).enumerated() {
            ages[index] = Float(now - pulse.startedAt)
            strengths[index] = Float(pulse.strength)
        }
        lunarPulseAges = ages
        lunarPulseStrengths = strengths
    }

    static let silence = RadioParticleAudio()
}

struct RadioGlobeFrame {
    let center: CGPoint
    let radius: Double
    let latitude: Double
    let longitude: Double
    let lunarOrbit: SIMD4<Float>
    let time: Double
    let zoom: Double
    let mode: RadioParticleMode
    let pointer: CGPoint
    let pointerStrength: Double
    let wake: CGPoint
    let wakeStrength: Double
    let audio: RadioParticleAudio
    var meditationScene: RadioMeditationScene = .summit
    var solar: RadioSolarSystem?
}

enum RadioLunarOrbit {
    static let eccentricity = 0.0549
    static let displayPeriod: TimeInterval = 96
    static let radiusRatio = Float(1_737.4 / 6_371.0)
    // Compress the orbital distance to fit the globe and Moon in the same viewport.
    static let displaySemimajorAxis: Float = 1.65
    static let inclination = Float((23.44 + 5.145) * Double.pi / 180)
    private static let epoch = Date()

    static func eccentricAnomaly(at date: Date) -> Double {
        let elapsed = date.timeIntervalSince(epoch).truncatingRemainder(dividingBy: displayPeriod)
        let mean = -2.34 + 2 * .pi * elapsed / displayPeriod
        var anomaly = mean
        for _ in 0..<3 {
            anomaly -= (anomaly - eccentricity * sin(anomaly) - mean) / (1 - eccentricity * cos(anomaly))
        }
        return anomaly
    }
}

struct RadioGlobeMorph {
    let from: RadioGlobeFrame
    let progress: Float
    let direction: Float

    func parameters(outgoing: Bool) -> SIMD4<Float> {
        if outgoing {
            return SIMD4(ease(0, 0.46), 1 - ease(0.13, 0.57), direction, progress)
        }
        return SIMD4(1 - ease(0.53, 1), ease(0.43, 0.97), direction, progress)
    }

    func globeVisibility(to mode: RadioParticleMode) -> Float {
        let outgoing: Float = from.mode == .globe ? parameters(outgoing: true).y : 0
        let incoming: Float = mode == .globe ? parameters(outgoing: false).y : 0
        return max(outgoing, incoming)
    }

    private func ease(_ start: Float, _ end: Float) -> Float {
        let fraction = min(1, max(0, (progress - start) / (end - start)))
        return fraction * fraction * (3 - 2 * fraction)
    }
}

struct RadioGlobeSurface: NSViewRepresentable {
    let frame: RadioGlobeFrame
    let morph: RadioGlobeMorph?
    let handle: (RadioGlobeInput) -> Void

    func makeNSView(context: Context) -> SurfaceView { SurfaceView() }

    func updateNSView(_ view: SurfaceView, context: Context) {
        view.handle = handle
        view.render(frame, morph: morph)
    }

    final class SurfaceView: NSView, MTKViewDelegate {
        override var isFlipped: Bool { true }
        override var isOpaque: Bool { true }

        var handle: ((RadioGlobeInput) -> Void)?
        private var metalView: MTKView?
        private var tracking: NSTrackingArea?
        private var start: CGPoint?
        private var previous: CGPoint?
        private var dragging = false
        private var frameState: RadioGlobeFrame?
        private var morph: RadioGlobeMorph?

        override init(frame: NSRect) {
            super.init(frame: frame)
            if let renderer = GlobeRenderer.shared {
                let view = MTKView(frame: bounds, device: renderer.device)
                view.autoresizingMask = [.width, .height]
                view.isPaused = true
                view.enableSetNeedsDisplay = true
                view.colorPixelFormat = .bgra8Unorm
                view.clearColor = MTLClearColor(red: 0.018, green: 0.026, blue: 0.048, alpha: 1)
                view.delegate = self
                addSubview(view)
                view.layer?.isOpaque = true
                metalView = view
            } else {
                wantsLayer = true
            }
        }

        required init?(coder: NSCoder) { nil }

        override func hitTest(_ point: NSPoint) -> NSView? {
            isHiddenOrHasHiddenAncestor || !frame.contains(point) ? nil : self
        }

        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            if let tracking { removeTrackingArea(tracking) }
            let area = NSTrackingArea(rect: .zero, options: [.inVisibleRect, .activeInKeyWindow, .mouseEnteredAndExited, .mouseMoved],
                                      owner: self, userInfo: nil)
            addTrackingArea(area)
            tracking = area
        }

        func render(_ state: RadioGlobeFrame, morph: RadioGlobeMorph?) {
            frameState = state
            self.morph = morph
            if let metalView {
                metalView.needsDisplay = true
            } else {
                needsDisplay = true
            }
        }

        func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
            view.needsDisplay = true
        }

        func draw(in view: MTKView) {
            if let frameState {
                GlobeRenderer.shared?.draw(in: view, frame: frameState, morph: morph)
            }
        }

        override func draw(_ dirtyRect: NSRect) {
            super.draw(dirtyRect)
            NSColor(calibratedRed: 0.02, green: 0.04, blue: 0.08, alpha: 1).setFill()
            NSBezierPath(rect: dirtyRect).fill()
            guard metalView == nil, let frameState else { return }
            let globe = NSBezierPath(ovalIn: CGRect(x: frameState.center.x - frameState.radius,
                                                  y: frameState.center.y - frameState.radius,
                                                  width: frameState.radius * 2, height: frameState.radius * 2))
            NSGradient(starting: NSColor(calibratedRed: 0.09, green: 0.22, blue: 0.30, alpha: 1),
                       ending: NSColor(calibratedRed: 0.02, green: 0.04, blue: 0.08, alpha: 1))?
                .draw(in: globe, angle: 42)
            NSColor(calibratedRed: 0.35, green: 0.64, blue: 0.79, alpha: 0.7).setStroke()
            globe.stroke()
        }

        private func sendHover(_ event: NSEvent) {
            let point = convert(event.locationInWindow, from: nil)
            handle?(.hover(bounds.contains(point) ? point : nil))
        }

        override func mouseEntered(with event: NSEvent) { sendHover(event) }
        override func mouseMoved(with event: NSEvent) { sendHover(event) }
        override func mouseExited(with event: NSEvent) { handle?(.hover(nil)) }

        override func mouseDown(with event: NSEvent) {
            let point = convert(event.locationInWindow, from: nil)
            start = point
            previous = point
            dragging = false
        }

        override func mouseDragged(with event: NSEvent) {
            guard let start, let previous else { return }
            let point = convert(event.locationInWindow, from: nil)
            if !dragging {
                guard hypot(point.x - start.x, point.y - start.y) >= 3 else { return }
                dragging = true
                handle?(.hover(nil))
            }
            handle?(.drag(CGSize(width: point.x - previous.x, height: point.y - previous.y)))
            self.previous = point
        }

        override func mouseUp(with event: NSEvent) {
            defer { start = nil; previous = nil; dragging = false }
            guard start != nil else { return }
            if dragging {
                handle?(.endDrag)
            } else {
                handle?(.click(convert(event.locationInWindow, from: nil), count: event.clickCount))
            }
            sendHover(event)
        }

        override func scrollWheel(with event: NSEvent) {
            let speed = event.hasPreciseScrollingDeltas ? 0.006 : 0.050
            handle?(.zoom(event.scrollingDeltaY * speed))
            sendHover(event)
        }

        override func magnify(with event: NSEvent) { handle?(.zoom(event.magnification)) }
    }
}

private final class GlobeRenderer {
    static let shared = GlobeRenderer()
    private static let skyStarCount = 1_800
    private static let orbitalDustCount = 2_400
    private static let orbitCount = 148
    private static let lunarOrbitPointCount = 540
    private static let orbitTrailSegments = 32
    private static let earthPulseParticleCount: UInt32 = 84
    private static let transitionDustCount = 18_000
    private static let landMaskWidth = 360
    private static let landMaskHeight = 180

    struct Uniforms {
        var viewport: SIMD2<Float>
        var center: SIMD2<Float>
        var orientation: SIMD4<Float>
        var radius: Float
        var time: Float
        var pixelScale: Float
        var zoom: Float
        var pointer: SIMD4<Float>
        var wake: SIMD4<Float>
        var low: SIMD4<Float>
        var middle: SIMD4<Float>
        var high: SIMD4<Float>
        var effects: SIMD4<Float>
        var morph: SIMD4<Float>
        var pulseAges0: SIMD4<Float>
        var pulseAges1: SIMD4<Float>
        var pulseStrengths0: SIMD4<Float>
        var pulseStrengths1: SIMD4<Float>
        var lunarOrbit: SIMD4<Float>
        var lunarGeometry: SIMD4<Float>
        var lunarPulseAges: SIMD4<Float>
        var lunarPulseStrengths: SIMD4<Float>
    }

    let device: MTLDevice
    private let queue: MTLCommandQueue
    private let sky: MTLRenderPipelineState
    private let solarSky: MTLRenderPipelineState
    private let solarBodies: MTLRenderPipelineState
    private let solarDust: MTLRenderPipelineState
    private let solarStars: MTLRenderPipelineState
    private let solarSatellites: MTLRenderPipelineState
    private let solarTracks: MTLRenderPipelineState
    private let solarFlag: MTLRenderPipelineState
    private let solarRover: MTLRenderPipelineState
    private let solarBase: MTLRenderPipelineState
    private let solarTrail: MTLRenderPipelineState
    private let meditationSky: MTLRenderPipelineState
    private let meditationFigure: MTLRenderPipelineState
    private let meditationParticles: MTLRenderPipelineState
    private let meditationTrails: MTLRenderPipelineState
    private let lensedStars: MTLRenderPipelineState
    private let particles: MTLRenderPipelineState
    private let audioParticles: MTLRenderPipelineState
    private let orbitTrails: MTLRenderPipelineState
    private let orbitModels: MTLRenderPipelineState
    private let earthPulses: MTLRenderPipelineState
    private let aurora: MTLRenderPipelineState
    private let whale: MTLRenderPipelineState
    private let whaleContours: MTLRenderPipelineState
    private let transitionDust: MTLRenderPipelineState
    private let transitionSparks: MTLRenderPipelineState
    private let points: MTLBuffer
    private let landMaskTexture: MTLTexture
    private let pointCount: Int
    private let surfacePointCount: UInt32
    private let whalePointCount: Int
    private let whaleContourCount: Int
    private let orbitModelStart: Int
    private let orbitModelCount: Int
    private let flagStart: Int
    private let flagCount: Int
    private let roverStart: Int
    private let roverCount: Int
    private let baseStart: Int
    private let baseCount: Int
    private static let trailPointCount = 480
    private let whaleSwim = RadioWhaleSwim()
    private let blackHoleSeed = Float(UInt16.random(in: .min ... .max))
    private lazy var meditationFigurePoints: (buffer: MTLBuffer, count: Int)? = {
        let points = RadioMeditationFigure.particles()
        return points.withUnsafeBytes { bytes in
            guard let start = bytes.baseAddress,
                  let buffer = device.makeBuffer(bytes: start, length: bytes.count, options: .storageModeShared)
            else { return nil }
            return (buffer, points.count)
        }
    }()

    private init?() {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else { return nil }
        do {
            let library = try device.makeLibrary(
                source: [radioGlobeShader, radioMeditationShader, radioSolarShader, radioSolarLifeShader]
                    .joined(separator: "\n"), options: nil
            )
            let sky = try Self.pipeline(device, library: library, vertex: "skyVertex", fragment: "skyFragment")
            let solarSky = try Self.pipeline(device, library: library, vertex: "skyVertex", fragment: "solarSkyFragment")
            let solarBodies = try Self.pipeline(device, library: library, vertex: "solarBodyVertex",
                                                fragment: "particleFragment", additive: true)
            let solarDust = try Self.pipeline(device, library: library, vertex: "solarDustVertex",
                                              fragment: "particleFragment", additive: true)
            let solarStars = try Self.pipeline(device, library: library, vertex: "solarStarVertex",
                                               fragment: "particleFragment", additive: true)
            let solarSatellites = try Self.pipeline(device, library: library, vertex: "solarSatelliteVertex",
                                                    fragment: "particleFragment", additive: true)
            let solarTracks = try Self.pipeline(device, library: library, vertex: "solarTrackVertex",
                                                fragment: "solarTrackFragment", additive: true)
            let solarFlag = try Self.pipeline(device, library: library, vertex: "solarFlagVertex",
                                              fragment: "particleFragment", additive: true)
            let solarRover = try Self.pipeline(device, library: library, vertex: "solarRoverVertex",
                                               fragment: "particleFragment", additive: true)
            let solarBase = try Self.pipeline(device, library: library, vertex: "solarBaseVertex",
                                              fragment: "particleFragment", additive: true)
            let solarTrail = try Self.pipeline(device, library: library, vertex: "solarTrailVertex",
                                               fragment: "particleFragment", additive: true)
            let meditationSky = try Self.pipeline(device, library: library, vertex: "skyVertex",
                                                   fragment: "meditationSkyFragment")
            let meditationFigure = try Self.pipeline(device, library: library, vertex: "meditationFigureVertex",
                                                      fragment: "particleFragment", additive: true)
            let meditationParticles = try Self.pipeline(device, library: library, vertex: "meditationVertex",
                                                         fragment: "particleFragment", additive: true)
            let meditationTrails = try Self.pipeline(device, library: library, vertex: "meditationTrailVertex",
                                                      fragment: "meditationTrailFragment", additive: true)
            let lensedStars = try Self.pipeline(device, library: library, vertex: "blackHoleStarVertex",
                                                fragment: "blackHoleStarFragment", additive: true)
            let particles = try Self.pipeline(device, library: library, vertex: "particleVertex", fragment: "particleFragment",
                                              additive: true)
            let audioParticles = try Self.pipeline(device, library: library, vertex: "audioParticleVertex",
                                                   fragment: "particleFragment", additive: true)
            let orbitTrails = try Self.pipeline(device, library: library, vertex: "orbitVertex", fragment: "orbitFragment",
                                                additive: true)
            let orbitModels = try Self.pipeline(device, library: library, vertex: "orbitModelVertex",
                                                fragment: "particleFragment", additive: true)
            let earthPulses = try Self.pipeline(device, library: library, vertex: "earthPulseVertex",
                                                fragment: "earthPulseFragment", additive: true)
            let aurora = try Self.pipeline(device, library: library, vertex: "auroraVertex",
                                          fragment: "auroraFragment", additive: true)
            let whale = try Self.pipeline(device, library: library, vertex: "whaleVertex",
                                         fragment: "particleFragment", additive: true)
            let whaleContours = try Self.pipeline(device, library: library, vertex: "whaleContourVertex",
                                                  fragment: "whaleContourFragment", additive: true)
            let transitionDust = try Self.pipeline(device, library: library, vertex: "transitionDustVertex",
                                                    fragment: "particleFragment", additive: true)
            let transitionSparks = try Self.pipeline(device, library: library, vertex: "transitionSparkVertex",
                                                      fragment: "orbitFragment", additive: true)
            let (vertices, earthPoints) = Self.makePoints()
            let whaleVertices = RadioWhaleSwim.particles()
            let contourVertices = RadioWhaleSwim.contours()
            let modelVertices = RadioOrbitModels.particles()
            let flagVertices = RadioSolarLife.flag()
            let roverVertices = RadioSolarLife.rover()
            let baseVertices = RadioSolarLife.base()
            let orbitModelStart = vertices.count + whaleVertices.count + contourVertices.count
            let flagStart = orbitModelStart + modelVertices.count
            let roverStart = flagStart + flagVertices.count
            let baseStart = roverStart + roverVertices.count
            let allVertices = vertices + whaleVertices + contourVertices + modelVertices +
                flagVertices + roverVertices + baseVertices
            let buffer = allVertices.withUnsafeBufferPointer { pointer in
                pointer.baseAddress.flatMap {
                    device.makeBuffer(bytes: $0, length: pointer.count * MemoryLayout<SIMD4<Float>>.stride,
                                      options: .storageModeShared)
                }
            }
            guard let buffer, let landMaskTexture = Self.makeLandMaskTexture(device) else { return nil }
            self.device = device
            self.queue = queue
            self.sky = sky
            self.solarSky = solarSky
            self.solarBodies = solarBodies
            self.solarDust = solarDust
            self.solarStars = solarStars
            self.solarSatellites = solarSatellites
            self.solarTracks = solarTracks
            self.solarFlag = solarFlag
            self.solarRover = solarRover
            self.solarBase = solarBase
            self.solarTrail = solarTrail
            self.meditationSky = meditationSky
            self.meditationFigure = meditationFigure
            self.meditationParticles = meditationParticles
            self.meditationTrails = meditationTrails
            self.lensedStars = lensedStars
            self.particles = particles
            self.audioParticles = audioParticles
            self.orbitTrails = orbitTrails
            self.orbitModels = orbitModels
            self.earthPulses = earthPulses
            self.aurora = aurora
            self.whale = whale
            self.whaleContours = whaleContours
            self.transitionDust = transitionDust
            self.transitionSparks = transitionSparks
            points = buffer
            self.landMaskTexture = landMaskTexture
            pointCount = vertices.count
            surfacePointCount = UInt32(earthPoints)
            whalePointCount = whaleVertices.count
            whaleContourCount = contourVertices.count / RadioWhaleSwim.contourSamples
            self.orbitModelStart = orbitModelStart
            orbitModelCount = modelVertices.count
            self.flagStart = flagStart
            flagCount = flagVertices.count
            self.roverStart = roverStart
            roverCount = roverVertices.count
            self.baseStart = baseStart
            baseCount = baseVertices.count
        } catch {
            NSLog("Radio globe Metal initialization failed: %@", error.localizedDescription)
            return nil
        }
    }

    private static func pipeline(_ device: MTLDevice, library: MTLLibrary, vertex: String, fragment: String,
                                 additive: Bool = false) throws -> MTLRenderPipelineState {
        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.vertexFunction = library.makeFunction(name: vertex)
        descriptor.fragmentFunction = library.makeFunction(name: fragment)
        let color = descriptor.colorAttachments[0]!
        color.pixelFormat = .bgra8Unorm
        if additive {
            color.isBlendingEnabled = true
            color.sourceRGBBlendFactor = .blendColor
            color.destinationRGBBlendFactor = .one
            // A particle changes the light on the sky, never the window's opacity.
            color.writeMask = [.red, .green, .blue]
        }
        return try device.makeRenderPipelineState(descriptor: descriptor)
    }

    func draw(in view: MTKView, frame: RadioGlobeFrame, morph: RadioGlobeMorph?) {
        let size = view.drawableSize
        guard view.bounds.width > 0, size.width > 0, size.height > 0,
              let pass = view.currentRenderPassDescriptor, let drawable = view.currentDrawable,
              let command = queue.makeCommandBuffer() else { return }
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].clearColor = view.clearColor
        guard let encoder = command.makeRenderCommandEncoder(descriptor: pass) else { return }

        let pixelScale = Float(size.width / view.bounds.width)
        var incoming = makeUniforms(for: frame, size: size, pixelScale: pixelScale,
                                    morph: morph?.parameters(outgoing: false) ?? SIMD4(0, 1, 0, 0))
        let outgoing = morph.map {
            makeUniforms(for: $0.from, size: size, pixelScale: pixelScale, morph: $0.parameters(outgoing: true))
        }
        let useOutgoing = (morph?.progress ?? 1) < 0.5
        var background = useOutgoing ? outgoing ?? incoming : incoming
        let visibleFrame = useOutgoing ? morph?.from ?? frame : frame
        drawBackground(for: visibleFrame, uniforms: &background, encoder: encoder)

        let area = view.bounds.width * view.bounds.height
        if let morph, var departing = outgoing {
            drawParticles(for: morph.from, uniforms: &departing, area: area, encoder: encoder)
            if (0.06..<0.96).contains(morph.progress) {
                encoder.setRenderPipelineState(transitionDust)
                encoder.setVertexBytes(&incoming, length: MemoryLayout<Uniforms>.stride, index: 1)
                encoder.drawPrimitives(type: .point, vertexStart: 0, vertexCount: Self.transitionDustCount)
                encoder.setRenderPipelineState(transitionSparks)
                encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 18, instanceCount: 90)
            }
        }
        drawParticles(for: frame, uniforms: &incoming, area: area, encoder: encoder)
        encoder.endEncoding()
        command.present(drawable)
        command.commit()
    }

    private func drawBackground(for frame: RadioGlobeFrame, uniforms: inout Uniforms,
                                encoder: MTLRenderCommandEncoder) {
        encoder.setBlendColor(red: 1, green: 1, blue: 1, alpha: 1)
        if let solar = frame.solar {
            encodeSolarSky(solar, pixelScale: uniforms.pixelScale, encoder: encoder)
        } else {
            encoder.setRenderPipelineState(frame.mode == .meditation ? meditationSky : sky)
        }
        encoder.setFragmentBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.setVertexBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 1)
        if frame.mode == .blackHole {
            encoder.setRenderPipelineState(lensedStars)
            encoder.setVertexBuffer(points, offset: Int(surfacePointCount) * MemoryLayout<SIMD4<Float>>.stride, index: 0)
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 18, instanceCount: Self.skyStarCount * 2)
        } else if frame.mode != .meditation {
            encoder.setRenderPipelineState(frame.solar == nil ? particles : solarStars)
            encoder.setVertexBuffer(points, offset: 0, index: 0)
            encoder.drawPrimitives(type: .point, vertexStart: Int(surfacePointCount), vertexCount: Self.skyStarCount)
        }
    }

    private func makeUniforms(for frame: RadioGlobeFrame, size: CGSize, pixelScale: Float,
                              morph: SIMD4<Float>) -> Uniforms {
        let yaw = Float(frame.longitude * .pi / 180)
        let pitch = Float(frame.latitude * .pi / 180)
        let mouse = frame.pointer
        let pulses = frame.audio.pulses
        var ages0 = SIMD4<Float>.zero, ages1 = SIMD4<Float>.zero
        var strengths0 = SIMD4<Float>.zero, strengths1 = SIMD4<Float>.zero
        for (index, pulse) in pulses.prefix(8).enumerated() {
            if index < 4 {
                ages0[index] = pulse.x
                strengths0[index] = pulse.y
            } else {
                ages1[index - 4] = pulse.x
                strengths1[index - 4] = pulse.y
            }
        }
        let effectParameter: Float
        switch frame.mode {
        case .blackHole: effectParameter = blackHoleSeed
        case .meditation: effectParameter = Float(frame.meditationScene.rawValue)
        default: effectParameter = Float(Self.orbitCount)
        }
        return Uniforms(viewport: SIMD2(Float(size.width), Float(size.height)),
                                center: SIMD2(Float(frame.center.x), Float(frame.center.y)) * pixelScale,
                                orientation: SIMD4(cos(yaw), sin(yaw), cos(pitch), sin(pitch)),
                                radius: Float(frame.radius) * pixelScale, time: Float(frame.time),
                                pixelScale: pixelScale, zoom: Float(frame.zoom),
                                pointer: SIMD4(Float(mouse.x) * pixelScale, Float(mouse.y) * pixelScale,
                                               94 * pixelScale, Float(frame.pointerStrength)),
                                wake: SIMD4(Float(frame.wake.x) * pixelScale, Float(frame.wake.y) * pixelScale,
                                            Float(frame.wakeStrength), 0),
                                low: frame.audio.low, middle: frame.audio.middle, high: frame.audio.high,
                                effects: SIMD4(Float(frame.mode.rawValue), Float(Self.orbitTrailSegments),
                                               effectParameter, Float(min(pulses.count, 8))), morph: morph,
                        pulseAges0: ages0, pulseAges1: ages1,
                        pulseStrengths0: strengths0, pulseStrengths1: strengths1, lunarOrbit: frame.lunarOrbit,
                        lunarGeometry: SIMD4(RadioLunarOrbit.radiusRatio, Float(RadioLunarOrbit.eccentricity),
                                             RadioLunarOrbit.displaySemimajorAxis, RadioLunarOrbit.inclination),
                        lunarPulseAges: frame.audio.lunarPulseAges, lunarPulseStrengths: frame.audio.lunarPulseStrengths)
    }

    private func drawParticles(for frame: RadioGlobeFrame, uniforms: inout Uniforms, area: CGFloat,
                               encoder: MTLRenderCommandEncoder) {
        guard uniforms.morph.y > 0 else { return }
        if let solar = frame.solar {
            drawSolarSystem(solar, uniforms: &uniforms, encoder: encoder)
            if solar.visibility >= 0.999 { return }
            let opacity = Float(1 - solar.visibility)
            encoder.setBlendColor(red: opacity, green: opacity, blue: opacity, alpha: 1)
        }
        defer {
            if frame.solar != nil {
                encoder.setBlendColor(red: 1, green: 1, blue: 1, alpha: 1)
            }
        }
        if frame.mode == .meditation {
            encoder.setVertexBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 1)
            encoder.setRenderPipelineState(meditationTrails)
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 242, instanceCount: 4)
            encoder.setRenderPipelineState(meditationParticles)
            if frame.zoom < 0.73 {
                let distanceCount = frame.meditationScene == .summit ? 30_000 : 38_000
                encoder.drawPrimitives(type: .point, vertexStart: 118_000, vertexCount: distanceCount)
            }
            encoder.drawPrimitives(type: .point, vertexStart: 12_000, vertexCount: 64_000)
            if frame.meditationScene == .halo {
                encoder.drawPrimitives(type: .point, vertexStart: 76_000, vertexCount: 42_000)
            }
            if let figure = meditationFigurePoints {
                encoder.setRenderPipelineState(meditationFigure)
                encoder.setVertexBuffer(figure.buffer, offset: 0, index: 0)
                encoder.drawPrimitives(type: .point, vertexStart: 0, vertexCount: figure.count)
            }
            return
        }
        if frame.mode == .globe {
            var mesh = SIMD2<UInt32>(128, 5)
            encoder.setRenderPipelineState(aurora)
            encoder.setVertexBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 0)
            encoder.setVertexBytes(&mesh, length: MemoryLayout<SIMD2<UInt32>>.size, index: 1)
            encoder.setFragmentBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 0)
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0,
                                   vertexCount: 2 * (Int(mesh.x) + 1), instanceCount: 3 * Int(mesh.y))
        }
        if frame.mode == .orbits || frame.mode == .globe {
            let trailCount = frame.mode == .globe ? 2 : Self.orbitCount - 1
            encoder.setRenderPipelineState(orbitTrails)
            encoder.setVertexBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 0)
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0,
                                   vertexCount: 2 * (Self.orbitTrailSegments + 1), instanceCount: trailCount)
        }
        encoder.setRenderPipelineState(particles)
        encoder.setVertexBuffer(points, offset: 0, index: 0)
        encoder.setVertexBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 1)
        if frame.mode == .globe {
            encoder.drawPrimitives(type: .point, vertexStart: 0, vertexCount: Int(surfacePointCount))
            let orbitalPoints = Int(surfacePointCount) + Self.skyStarCount
            encoder.drawPrimitives(type: .point, vertexStart: orbitalPoints, vertexCount: pointCount - orbitalPoints)
            encoder.setRenderPipelineState(orbitModels)
            encoder.drawPrimitives(type: .point, vertexStart: orbitModelStart, vertexCount: orbitModelCount)
            if var pose = whaleSwim.pose(at: frame.time) {
                encoder.setRenderPipelineState(whale)
                encoder.setVertexTexture(landMaskTexture, index: 0)
                encoder.setVertexBytes(&pose, length: MemoryLayout<RadioWhaleSwim.Pose>.stride, index: 2)
                encoder.drawPrimitives(type: .point, vertexStart: pointCount, vertexCount: whalePointCount)
                var mesh = SIMD2(UInt32(pointCount + whalePointCount), UInt32(RadioWhaleSwim.contourSamples))
                encoder.setRenderPipelineState(whaleContours)
                encoder.setVertexBytes(&mesh, length: MemoryLayout<SIMD2<UInt32>>.size, index: 3)
                encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0,
                                       vertexCount: 2 * RadioWhaleSwim.contourSamples, instanceCount: whaleContourCount)
            }
            let earthPulsesInFlight = frame.audio.pulses.drop(while: { $0.x >= 0.64 })
            if !earthPulsesInFlight.isEmpty {
                var counts = SIMD2(surfacePointCount, Self.earthPulseParticleCount)
                encoder.setRenderPipelineState(earthPulses)
                encoder.setVertexBytes(&counts, length: MemoryLayout<SIMD2<UInt32>>.size, index: 2)
                earthPulsesInFlight.withUnsafeBufferPointer { pulses in
                    encoder.setVertexBytes(pulses.baseAddress!, length: pulses.count * MemoryLayout<SIMD4<Float>>.stride,
                                           index: 3)
                }
                encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4,
                                       instanceCount: Int(Self.earthPulseParticleCount) * earthPulsesInFlight.count)
            }
        } else if frame.mode == .orbits {
            encoder.drawPrimitives(type: .point, vertexStart: 0, vertexCount: Self.orbitCount)
        } else {
            let count = frame.mode == .galaxy ? max(64_000, min(180_000, Int(area * 0.244)))
                : max(4_000, min(12_000, Int(area * 0.013)))
            encoder.setRenderPipelineState(audioParticles)
            encoder.drawPrimitives(type: .point, vertexStart: 0, vertexCount: count)
        }
    }

    private func encodeSolarSky(_ solar: RadioSolarSystem, pixelScale: Float, encoder: MTLRenderCommandEncoder) {
        var optics = solar.uniform(pixelScale: pixelScale, opacity: 1)
        encoder.setRenderPipelineState(solarSky)
        encoder.setFragmentBytes(&optics, length: MemoryLayout<RadioSolarSystem.Uniforms>.stride, index: 2)
        encoder.setVertexBytes(&optics, length: MemoryLayout<RadioSolarSystem.Uniforms>.stride, index: 2)
        solar.bodies.withUnsafeBytes {
            encoder.setFragmentBytes($0.baseAddress!, length: $0.count, index: 3)
            encoder.setVertexBytes($0.baseAddress!, length: $0.count, index: 3)
        }
    }

    private func drawSolarSystem(_ solar: RadioSolarSystem, uniforms: inout Uniforms,
                                 encoder: MTLRenderCommandEncoder) {
        var optics = solar.uniform(pixelScale: uniforms.pixelScale, opacity: uniforms.morph.y)
        encoder.setVertexBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 1)
        encoder.setVertexBytes(&optics, length: MemoryLayout<RadioSolarSystem.Uniforms>.stride, index: 2)
        encoder.setFragmentBytes(&optics, length: MemoryLayout<RadioSolarSystem.Uniforms>.stride, index: 2)
        solar.bodies.withUnsafeBytes {
            encoder.setVertexBytes($0.baseAddress!, length: $0.count, index: 3)
            encoder.setFragmentBytes($0.baseAddress!, length: $0.count, index: 3)
        }
        solar.orbits.withUnsafeBytes {
            encoder.setVertexBytes($0.baseAddress!, length: $0.count, index: 4)
        }
        solar.satellites.withUnsafeBytes {
            encoder.setVertexBytes($0.baseAddress!, length: $0.count, index: 5)
        }
        encoder.setRenderPipelineState(solarTracks)
        let trackCount = solar.orbits.count - 1 + solar.satellites.count
        encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 642, instanceCount: trackCount)
        encoder.setRenderPipelineState(solarDust)
        encoder.drawPrimitives(type: .point, vertexStart: 6_912, vertexCount: 28_448)
        encoder.setRenderPipelineState(solarBodies)
        encoder.setVertexTexture(landMaskTexture, index: 0)
        encoder.drawPrimitives(type: .point, vertexStart: 0, vertexCount: 16_000, instanceCount: solar.bodies.count)
        if solar.visibility > 0.27 {
            encoder.setRenderPipelineState(solarSatellites)
            encoder.drawPrimitives(type: .point, vertexStart: 0, vertexCount: 704, instanceCount: solar.satellites.count)
        }
        let lifeStride = MemoryLayout<SIMD4<Float>>.stride
        encoder.setRenderPipelineState(solarTrail)
        encoder.drawPrimitives(type: .point, vertexStart: 0, vertexCount: Self.trailPointCount)
        encoder.setRenderPipelineState(solarBase)
        encoder.setVertexBuffer(points, offset: baseStart * lifeStride, index: 0)
        encoder.drawPrimitives(type: .point, vertexStart: 0, vertexCount: baseCount)
        encoder.setRenderPipelineState(solarRover)
        encoder.setVertexBuffer(points, offset: roverStart * lifeStride, index: 0)
        encoder.drawPrimitives(type: .point, vertexStart: 0, vertexCount: roverCount)
        encoder.setRenderPipelineState(solarFlag)
        encoder.setVertexBuffer(points, offset: flagStart * lifeStride, index: 0)
        encoder.drawPrimitives(type: .point, vertexStart: 0, vertexCount: flagCount)
    }

    private static func landBitIsSet(_ mask: [UInt8], bit: Int) -> Bool {
        let byteIndex = bit / 8
        guard mask.indices.contains(byteIndex) else { return false }
        let shift = UInt8(bit % 8)
        let flag = mask[byteIndex] & (UInt8(1) << shift)
        return flag != 0
    }

    private static func makeLandMaskTexture(_ device: MTLDevice) -> MTLTexture? {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .r8Unorm,
                                                                  width: landMaskWidth, height: landMaskHeight,
                                                                  mipmapped: false)
        descriptor.usage = .shaderRead
        guard let texture = device.makeTexture(descriptor: descriptor) else { return nil }
        let mask = RadioGlobeGeography.landMask
        let pixelCount = landMaskWidth * landMaskHeight
        var pixels = [UInt8](repeating: 0, count: pixelCount)
        for bit in 0..<pixelCount where landBitIsSet(mask, bit: bit) {
            pixels[bit] = 255
        }
        pixels.withUnsafeBytes { bytes in
            texture.replace(region: MTLRegionMake2D(0, 0, landMaskWidth, landMaskHeight),
                            mipmapLevel: 0, withBytes: bytes.baseAddress!, bytesPerRow: landMaskWidth)
        }
        return texture
    }

    private static func makePoints() -> (vertices: [SIMD4<Float>], earthCount: Int) {
        let mask = RadioGlobeGeography.landMask
        let count = 68_000
        let angle = Double.pi * (3 - sqrt(5))
        var points: [SIMD4<Float>] = []
        points.reserveCapacity(36_000)
        for index in 0..<count {
            let y = 1 - (2 * Double(index) + 1) / Double(count)
            let latitude = asin(y) + (random(index, salt: 29) - 0.5) * 0.011
            let lon = (Double(index) * angle).truncatingRemainder(dividingBy: 2 * .pi) - .pi
            let longitude = lon + (random(index, salt: 73) - 0.5) * 0.021
            let row = min(landMaskHeight - 1, max(0, Int(latitude * 180 / .pi + 90)))
            let col = min(landMaskWidth - 1, max(0, Int(longitude * 180 / .pi + 180)))
            let bit = row * landMaskWidth + col
            let land = landBitIsSet(mask, bit: bit)
            let seed = Float(random(index, salt: 97))
            if land || seed < 0.16 {
                points.append(SIMD4(Float(cos(latitude) * sin(longitude)), Float(sin(latitude)),
                                    Float(cos(latitude) * cos(longitude)), land ? 1 + seed : seed))
            }
        }
        let earthCount = points.count
        for index in 0..<skyStarCount {
            points.append(SIMD4(Float(random(index, salt: 123)), Float(random(index, salt: 456)),
                                Float(random(index, salt: 789)), 2))
        }
        for index in 0..<orbitalDustCount {
            let angle = Float(random(index, salt: 214) * 2 * .pi)
            points.append(SIMD4(angle, Float(random(index, salt: 417)), Float(random(index, salt: 698)), 3))
        }
        appendMoon(to: &points)
        return (points, earthCount)
    }

    private static func appendMoon(to points: inout [SIMD4<Float>]) {
        for index in 0..<lunarOrbitPointCount {
            let angle = Float(index) * 2 * .pi / Float(lunarOrbitPointCount)
            points.append(SIMD4(cos(angle), sin(angle), 0, 8))
        }

        func circuit(_ path: [SIMD2<Float>], material: Float, delay: Float,
                     map: (SIMD2<Float>) -> SIMD3<Float>) {
            var traveled: Float = 0
            for (start, end) in zip(path, path.dropFirst()) {
                let offset = end - start
                let length = simd_distance(map(start), map(end))
                let steps = max(1, Int(ceil(length / 0.011)))
                for step in 0..<steps {
                    let t = Float(step) / Float(steps)
                    let point = map(start + offset * t)
                    let travel = delay + (traveled + length * t) * 1.2
                    let progress = travel / (0.74 + travel)
                    points.append(SIMD4(point.x, point.y, point.z, material + progress))
                }
                traveled += length
            }
        }

        func square(_ half: Float) -> [SIMD2<Float>] {
            [SIMD2(-half, -half), SIMD2(half, -half), SIMD2(half, half),
             SIMD2(-half, half), SIMD2(-half, -half)]
        }

        let turns: [(SIMD2<Float>) -> SIMD2<Float>] = [
            { $0 }, { SIMD2(-$0.y, $0.x) }, { -$0 }, { SIMD2($0.y, -$0.x) }
        ]

        func board(material: Float, seed: Int, lanes: Int, map: (SIMD2<Float>) -> SIMD3<Float>) {
            let delay = Float(seed % 5) * 0.043
            let onShell = material == 5
            if onShell {
                circuit(square(0.255), material: material, delay: delay, map: map)
                circuit(square(0.18), material: 7, delay: delay, map: map)
                for channel in -1...1 {
                    let y = Float(channel) * 0.092
                    circuit([SIMD2(-0.12, y), SIMD2(0.12, y)], material: material, delay: delay, map: map)
                }
            }
            for (side, turn) in turns.enumerated() {
                let rail = Float(0.89) + Float((seed + side) % 2) * 0.043
                let edge = [SIMD2<Float>(rail, -0.77), SIMD2(rail, -0.30),
                            SIMD2(rail - 0.08, -0.22), SIMD2(rail - 0.08, 0.72)]
                let railTint: Float = (seed + side) % 3 == 0 ? 4 : 0
                circuit(edge.map(turn), material: material + railTint, delay: delay + 0.26, map: map)
                for lane in 0..<lanes {
                    let offset = Float(lane) - Float(lanes - 1) * 0.5
                    let slot = offset * 0.146
                    let outerSlot = offset * 0.26 + (side % 2 == 0 ? 0.105 : -0.105)
                    let end = 0.76 - Float((lane + seed) % 3) * 0.055
                    let elbow = min(0.32 + Float((lane + side + seed) % 4) * 0.034,
                                    end - abs(outerSlot - slot) - 0.045)
                    let start = onShell ? 0.25 + Float((side + seed) % 2) * 0.012 : min(0.33, elbow - 0.02)
                    let trace = [SIMD2<Float>(start, slot), SIMD2(elbow, slot),
                                 SIMD2(elbow + abs(outerSlot - slot), outerSlot), SIMD2(end, outerSlot)]
                        .map(turn)
                    let traceDelay = delay + Float(lane) * 0.065
                    let tint: Float = (seed * 7 + side * 3 + lane) % 5 == 0 ? 4 : 0
                    circuit(trace, material: material + tint, delay: traceDelay, map: map)
                    let length = zip(trace, trace.dropFirst()).reduce(Float(0)) { total, segment in
                        total + simd_distance(map(segment.0), map(segment.1))
                    }
                    let pad = square(0.042).map { turn($0 + SIMD2(end, outerSlot)) }
                    circuit(pad, material: 7 + tint, delay: traceDelay + length * 1.2, map: map)
                }
            }
        }

        // Project the six boards onto the sphere so their circuits follow its curvature.
        let faces: [(SIMD2<Float>) -> SIMD3<Float>] = [
            { SIMD3($0.x, $0.y, 1) }, { SIMD3(-$0.x, $0.y, -1) },
            { SIMD3(1, $0.y, -$0.x) }, { SIMD3(-1, $0.y, $0.x) },
            { SIMD3($0.x, 1, -$0.y) }, { SIMD3($0.x, -1, $0.y) }
        ]
        for (face, project) in faces.enumerated() {
            for (tile, center) in [SIMD2<Float>(-0.51, -0.51), SIMD2(0.51, -0.51),
                                   SIMD2(-0.51, 0.51), SIMD2(0.51, 0.51)].enumerated() {
                board(material: 5, seed: face * 4 + tile, lanes: 3) { point in
                    simd_normalize(project(center + point * 0.52))
                }
            }
            for lane in -2...2 {
                let y = Float(lane) * 0.37 + 0.06
                circuit([SIMD2(-0.13, y), SIMD2(-0.054, y), SIMD2(0.045, y + 0.085), SIMD2(0.13, y + 0.085)],
                        material: 5, delay: 0.3 + Float(lane + 2) * 0.073) {
                    simd_normalize(project($0))
                }
            }
        }

        // Stagger the internal boards in depth and angle. Vias connect them to the curved shell.
        for (index, axes) in [
            (SIMD3<Float>(0.93, 0.0, 0.37), SIMD3<Float>(-0.14, 0.92, 0.36)),
            (SIMD3<Float>(0.79, -0.61, 0.0), SIMD3<Float>(0.31, 0.40, 0.86)),
            (SIMD3<Float>(0.27, 0.96, 0.0), SIMD3<Float>(-0.42, 0.12, 0.90))
        ].enumerated() {
            let normal = simd_normalize(simd_cross(axes.0, axes.1))
            let shifted = normal * (Float(index) - 1) * 0.20
            func interior(_ p: SIMD2<Float>) -> SIMD3<Float> {
                shifted + axes.0 * p.x * 0.56 + axes.1 * p.y * 0.56
            }
            board(material: 6, seed: index + 5, lanes: 4, map: interior)
            for turn in turns {
                let source = interior(turn(SIMD2(0.88, 0.34)))
                let destination = simd_normalize(source + normal * 0.14) * 0.99
                circuit([SIMD2(0, 0), SIMD2(1, 0)], material: 6, delay: 0.36) {
                    source + (destination - source) * $0.x
                }
            }
        }

        // The six ceramic faces share an edge with exposed metal leads around the die.
        let coreSize: Float = 0.225
        for face in faces {
            func chip(_ point: SIMD2<Float>) -> SIMD3<Float> { face(point) * coreSize }

            for row in -12...12 {
                for column in -12...12 where abs(row) + abs(column) <= 22 {
                    let uv = SIMD2(Float(column), Float(row)) * 0.08
                    let point = chip(uv)
                    let mask = max(abs(uv.x), abs(uv.y))
                    points.append(SIMD4(point.x, point.y, point.z, 12 + mask))
                }
            }
            circuit(square(0.965), material: 13, delay: 0.30, map: chip)
            circuit(square(0.70), material: 13, delay: 0.12, map: chip)
            circuit(square(0.32), material: 14, delay: 0, map: chip)
            for turn in turns {
                for lead in -2...2 {
                    let lane = Float(lead) * 0.21
                    let rail = lane * 0.56
                    let path = [SIMD2<Float>(0.32, rail), SIMD2(0.46, rail),
                                SIMD2(0.60, lane), SIMD2(0.92, lane)].map(turn)
                    let delay = Float(lead + 2) * 0.06
                    circuit(path, material: 14, delay: delay, map: chip)
                    if abs(lead) < 2 {
                        let leadPath = [SIMD2<Float>(0.89, lane), SIMD2(1.05, lane),
                                        SIMD2(1.53, lane * 1.84)].map(turn)
                        circuit(leadPath, material: lead == 0 ? 10 : 6, delay: delay + 0.18, map: chip)
                    }
                }
            }
        }
    }

    private static func random(_ index: Int, salt: UInt32) -> Double {
        var bits = UInt32(index) &+ salt &* 0x9E3779B9
        bits = (bits ^ (bits >> 16)) &* 0x7FEB352D
        bits = (bits ^ (bits >> 15)) &* 0x846CA68B
        return Double(bits ^ (bits >> 16)) / 4_294_967_296
    }
}
