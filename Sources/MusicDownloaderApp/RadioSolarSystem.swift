import CoreGraphics
import Foundation
import simd

enum RadioSolarBody: Int, CaseIterable {
    case sun, mercury, venus, earth, mars, jupiter, saturn, uranus, neptune, moon

    var title: String {
        ["太阳", "水星", "金星", "地球", "火星", "木星", "土星", "天王星", "海王星", "月球"][rawValue]
    }

    var radius: Float {
        [1.36, 0.31, 0.48, 0.52, 0.37, 0.98, 0.81, 0.62, 0.60, 0.15][rawValue]
    }
}

struct RadioSolarSystem {
    static let overviewZoom = 0.034
    static let entryZoom = 0.64
    static let projectionDistance: Float = 44

    // The displayed distances and time are compressed so all eight orbits fit in the viewport.
    private static let paths: [SIMD4<Float>] = [
        .zero,
        SIMD4(2.08, 0.2056, 0.122, 0.68),
        SIMD4(3.08, 0.0068, 0.059, 1.70),
        SIMD4(4.22, 0.0167, 0.0, 0.10),
        SIMD4(5.56, 0.0934, 0.032, -0.61),
        SIMD4(7.57, 0.0489, 0.023, 0.78),
        SIMD4(10.22, 0.0565, 0.043, -0.36),
        SIMD4(12.96, 0.0457, 0.014, 0.61),
        SIMD4(15.94, 0.0113, 0.031, -0.70),
        SIMD4(1.26, 0.0549, 0.090, -0.48)
    ]
    private static let years: [Double] = [1, 0.241, 0.615, 1, 1.881, 11.86, 29.45, 84.02, 164.79, 0.0748]
    private static let phases: [Double] = [0, 2.57, 0.92, -0.28, 4.67, 2.80, 0.53, 3.90, 5.04, 0.84]

    private struct SatelliteOrbit {
        let parent: RadioSolarBody
        let path: SIMD4<Float>
        let days: Double
        let phase: Double
        let radius: Float
        let ice: Float
    }

    // Phobos, Deimos; the Galilean moons; Enceladus through Iapetus;
    // the five major Uranian moons; Proteus, Triton and Nereid.
    private static let moonPaths = [
        SatelliteOrbit(parent: .mars, path: SIMD4(0.65, 0.015, 0.023, 0.64), days: 0.32, phase: 0.1, radius: 0.066, ice: 0.06),
        SatelliteOrbit(parent: .mars, path: SIMD4(0.98, 0.004, 0.034, 1.20), days: 1.26, phase: 2.78, radius: 0.048, ice: 0.27),
        SatelliteOrbit(parent: .jupiter, path: SIMD4(1.37, 0.004, 0.017, 0.21), days: 1.77, phase: 0.85, radius: 0.104, ice: 0.10),
        SatelliteOrbit(parent: .jupiter, path: SIMD4(1.74, 0.010, 0.021, 0.86), days: 3.55, phase: 2.18, radius: 0.095, ice: 0.78),
        SatelliteOrbit(parent: .jupiter, path: SIMD4(2.20, 0.002, 0.039, 1.43), days: 7.15, phase: 4.01, radius: 0.131, ice: 0.47),
        SatelliteOrbit(parent: .jupiter, path: SIMD4(2.82, 0.007, 0.046, 2.08), days: 16.69, phase: 5.34, radius: 0.114, ice: 0.31),
        SatelliteOrbit(parent: .saturn, path: SIMD4(2.12, 0.005, 0.011, 0.40), days: 1.37, phase: 4.10, radius: 0.060, ice: 0.96),
        SatelliteOrbit(parent: .saturn, path: SIMD4(2.37, 0.002, 0.022, 0.74), days: 2.74, phase: 0.80, radius: 0.073, ice: 0.62),
        SatelliteOrbit(parent: .saturn, path: SIMD4(2.64, 0.002, 0.018, 1.13), days: 4.52, phase: 2.73, radius: 0.091, ice: 0.71),
        SatelliteOrbit(parent: .saturn, path: SIMD4(3.08, 0.029, 0.016, 1.50), days: 15.95, phase: 5.08, radius: 0.146, ice: 0.18),
        SatelliteOrbit(parent: .saturn, path: SIMD4(3.72, 0.029, 0.264, 1.94), days: 79.32, phase: 0.64, radius: 0.082, ice: 0.43),
        SatelliteOrbit(parent: .uranus, path: SIMD4(1.36, 0.001, 0.075, 0.30), days: 1.41, phase: 0.35, radius: 0.049, ice: 0.72),
        SatelliteOrbit(parent: .uranus, path: SIMD4(1.64, 0.001, 0.018, 0.60), days: 2.52, phase: 1.51, radius: 0.074, ice: 0.55),
        SatelliteOrbit(parent: .uranus, path: SIMD4(1.92, 0.004, 0.026, 0.90), days: 4.14, phase: 2.75, radius: 0.066, ice: 0.22),
        SatelliteOrbit(parent: .uranus, path: SIMD4(2.26, 0.001, 0.025, 1.20), days: 8.71, phase: 3.95, radius: 0.095, ice: 0.63),
        SatelliteOrbit(parent: .uranus, path: SIMD4(2.67, 0.001, 0.032, 1.50), days: 13.46, phase: 5.22, radius: 0.085, ice: 0.42),
        SatelliteOrbit(parent: .neptune, path: SIMD4(0.95, 0.001, 0.018, 0.50), days: 1.12, phase: 0.71, radius: 0.052, ice: 0.32),
        SatelliteOrbit(parent: .neptune, path: SIMD4(1.52, 0.001, 0.407, 1.21), days: -5.88, phase: 4.15, radius: 0.122, ice: 0.88),
        SatelliteOrbit(parent: .neptune, path: SIMD4(2.63, 0.36, 0.195, 1.70), days: 360.14, phase: 2.24, radius: 0.054, ice: 0.38)
    ]

    struct Satellite {
        var body: SIMD4<Float>
        var path: SIMD4<Float>
        var style: SIMD4<Float>
    }

    struct Uniforms {
        var target: SIMD4<Float>
        var orientation: SIMD4<Float>
        // Center and point scale use physical pixels on the renderer side.
        var projection: SIMD4<Float>
        var focus: SIMD2<Float>
    }

    let bodies: [SIMD4<Float>]
    let satellites: [Satellite]
    let orbits = Self.paths
    let visibility: Double
    let focus: RadioSolarBody?
    let focusAmount: Double
    let center: CGPoint
    let scale: Float
    let target: SIMD3<Float>
    let orientation: SIMD4<Float>

    init(size: CGSize, center: CGPoint, earthRadius: Double, zoom: Double, time: Double,
         latitude: Double, longitude: Double, focus: RadioSolarBody? = nil, focusProgress: Double = 1) {
        var bodies = RadioSolarBody.allCases.map { body -> SIMD4<Float> in
            let p = Self.orbitPosition(body, at: time)
            return SIMD4(p.x, p.y, p.z, body.radius)
        }
        bodies[RadioSolarBody.moon.rawValue] += bodies[RadioSolarBody.earth.rawValue] * SIMD4(1, 1, 1, 0)
        self.bodies = bodies
        satellites = Self.moonPaths.map { moon in
            let inclination: Float
            switch moon.parent {
            case .mars: inclination = 0.44
            case .jupiter: inclination = 0.055
            case .saturn: inclination = 0.466
            case .uranus: inclination = 1.706
            default: inclination = 0.494
            }
            let c = cos(inclination), s = -sin(inclination)
            let direction = moon.days < 0 ? -1.0 : 1.0
            let speed = direction * 0.91 / pow(abs(moon.days), 0.34)
            let p = Self.orbitPosition(moon.path, mean: moon.phase + time * speed)
            let parent = bodies[moon.parent.rawValue]
            return Satellite(body: SIMD4(parent.x + p.x * c - p.y * s, parent.y + p.y * c + p.x * s,
                                         parent.z + p.z, moon.radius),
                             path: moon.path, style: SIMD4(Float(moon.parent.rawValue), moon.ice, c, s))
        }
        let earth = bodies[RadioSolarBody.earth.rawValue]
        let reveal = 1 - Self.ease(0.15, Self.entryZoom, zoom)
        let resolve = 1 - Self.ease(0.047, 0.54, zoom)
        self.focus = focus
        let focusAmount = focus == nil ? 0 : focusProgress * Self.ease(0.036, 0.15, zoom)
            * (1 - Self.ease(0.27, 0.60, zoom))
        self.focusAmount = focusAmount
        visibility = reveal + (1 - reveal) * focusAmount
        let overview = SIMD3(earth.x, earth.y, earth.z) * Float(1 - resolve)
        if let focus {
            let anchor = bodies[focus.rawValue]
            target = simd_mix(overview, SIMD3(anchor.x, anchor.y, anchor.z), SIMD3(repeating: Float(focusAmount)))
        } else {
            target = overview
        }
        let yaw = (longitude - 103) * .pi / 180
        let pitch = min(59, max(16, 30 + (latitude - 22) * 0.48)) * .pi / 180
        orientation = SIMD4(Float(cos(yaw)), Float(sin(yaw)), Float(cos(pitch)), Float(sin(pitch)))
        let horizontal = min(center.x, size.width - center.x) * 0.94 / 17.8
        let outerDepth = 17.0 * cos(pitch)
        let verticalExtent = (17.0 * sin(pitch) + 0.84) / (1 - outerDepth / Double(Self.projectionDistance))
        let vertical = min(center.y, size.height - center.y) * 0.92 / verticalExtent
        let overviewScale = earthRadius * Self.overviewZoom / Double(RadioSolarBody.earth.radius)
        let framing = min(1.29, max(1, min(horizontal, vertical) / max(0.01, overviewScale)))
        let zoomOutFraming = 1 + (framing - 1) * (1 - Self.ease(0.034, 0.17, zoom))
        let earthScale = Float(earthRadius * zoom * zoomOutFraming) / RadioSolarBody.earth.radius
        let focusedScale = Float(min(size.width, size.height) * 0.185) / (focus?.radius ?? 1)
        // Keep the wide Saturn rings in frame during close inspection.
        let desiredScale = focus == .saturn ? focusedScale * 0.66 : focusedScale
        scale = earthScale + (max(earthScale, desiredScale) - earthScale) * Float(focusAmount)
        self.center = center
    }

    func uniform(pixelScale: Float, opacity: Float) -> Uniforms {
        Uniforms(target: SIMD4(target.x, target.y, target.z, Self.projectionDistance),
                 orientation: orientation,
                 projection: SIMD4(Float(center.x) * pixelScale, Float(center.y) * pixelScale,
                                   scale * pixelScale, Float(visibility) * opacity),
                 focus: SIMD2(Float(focus?.rawValue ?? -1), Float(focusAmount)))
    }

    func projection(for body: RadioSolarBody) -> (point: CGPoint, radius: CGFloat, depth: Float) {
        let source = bodies[body.rawValue]
        let p = SIMD3(source.x, source.y, source.z) - target
        let x = p.x * orientation.x - p.z * orientation.y
        let z = p.z * orientation.x + p.x * orientation.y
        let y = p.y * orientation.z - z * orientation.w
        let depth = p.y * orientation.w + z * orientation.z
        let factor = CGFloat(scale * Self.projectionDistance / (Self.projectionDistance - depth))
        return (CGPoint(x: center.x + CGFloat(x) * factor, y: center.y - CGFloat(y) * factor),
                CGFloat(source.w) * factor, depth)
    }

    func body(at point: CGPoint) -> RadioSolarBody? {
        RadioSolarBody.allCases.compactMap { body -> (RadioSolarBody, CGFloat, Float)? in
            let projection = projection(for: body)
            let distance = hypot(point.x - projection.point.x, point.y - projection.point.y)
            guard distance < max(13, projection.radius + 7) else { return nil }
            return (body, distance / max(13, projection.radius), projection.depth)
        }.min { a, b in
            if a.1 == b.1 { return a.2 > b.2 }
            return a.1 < b.1
        }?.0
    }

    private static func orbitPosition(_ body: RadioSolarBody, at time: Double) -> SIMD3<Float> {
        let index = body.rawValue
        return orbitPosition(paths[index], mean: phases[index] + time * 0.071 / pow(years[index], 0.48))
    }

    private static func orbitPosition(_ path: SIMD4<Float>, mean: Double) -> SIMD3<Float> {
        let eccentricity = Double(path.y)
        let phase = mean.truncatingRemainder(dividingBy: 2 * .pi)
        var anomaly = phase
        for _ in 0..<4 {
            anomaly -= (anomaly - eccentricity * sin(anomaly) - phase) / (1 - eccentricity * cos(anomaly))
        }
        let x = path.x * Float(cos(anomaly) - eccentricity)
        let z = path.x * Float(sin(anomaly) * sqrt(1 - eccentricity * eccentricity))
        let plane = SIMD2(x * cos(path.w) - z * sin(path.w), x * sin(path.w) + z * cos(path.w))
        return SIMD3(plane.x, plane.y * sin(path.z), plane.y * cos(path.z))
    }

    private static func ease(_ lower: Double, _ upper: Double, _ value: Double) -> Double {
        let t = min(1, max(0, (value - lower) / (upper - lower)))
        return t * t * (3 - 2 * t)
    }
}
