import Foundation
import simd

struct RadioWhaleSwim {
    struct Pose {
        let centerAndLight: SIMD4<Float>
        let heading: SIMD4<Float>
    }

    private struct Sample {
        let distance: Double
        let position: SIMD3<Double>
    }

    static let contourSamples = 33
    private static let profile: [(x: Float, width: Float)] = [
        (-0.54, 0.025), (-0.42, 0.041), (-0.25, 0.081),
        (-0.04, 0.141), (0.16, 0.163), (0.35, 0.150), (0.48, 0.097), (0.54, 0.010)
    ]

    // Open-ocean waypoints and their permissible variation in degrees.
    private static let waypoints: [(latitude: Double, longitude: Double, variation: Double)] = [
        (14, 135, 2), (24, 143, 3), (37, 170, 5), (40, -165, 5), (32, -141, 5),
        (10, -122, 5), (-16, -117, 5), (-41, -104, 4), (-58, -88, 2), (-60, -67, 0),
        (-54, -45, 1), (-40, -30, 4), (-17, -23, 4), (7, -29, 3), (27, -46, 4),
        (39, -42, 4), (40, -25, 2), (26, -26, 2), (8, -33, 3), (-16, -14, 4),
        (-36, 0, 4), (-44, 24, 4), (-39, 50, 3), (-25, 68, 3), (-13, 88, 4),
        (-29, 102, 3), (-45, 112, 3), (-49, 139, 3), (-54, 162, 2), (-49, -171, 4),
        (-30, -158, 4), (-9, -159, 3), (10, -171, 4), (13, 169, 4), (12, 152, 3)
    ]

    private let route: [Sample]

    init() {
        let knots = (0..<3).flatMap { _ in
            Self.waypoints.map { waypoint -> SIMD3<Double> in
                let spread = -waypoint.variation...waypoint.variation
                let lat = (waypoint.latitude + Double.random(in: spread)) * .pi / 180
                let lon = (waypoint.longitude + Double.random(in: spread)) * .pi / 180
                return SIMD3(cos(lat) * sin(lon), sin(lat), cos(lat) * cos(lon))
            }
        }
        let points = Bool.random() ? [knots[0]] + knots.dropFirst().reversed() : knots
        var track = [Sample(distance: 0, position: points[0])]
        var distance = 0.0
        for index in points.indices {
            let a = points[(index + points.count - 1) % points.count]
            let b = points[index]
            let c = points[(index + 1) % points.count]
            let d = points[(index + 2) % points.count]
            let tangentB = (c - a) * 0.5
            let tangentC = (d - b) * 0.5
            let curve = (c - b) * 3 - tangentB * 2 - tangentC
            let end = (b - c) * 2 + tangentB + tangentC
            var previous = b
            for step in 1...32 {
                let t = Double(step) / 32
                let point = simd_normalize(b + t * (tangentB + t * (curve + t * end)))
                distance += simd_distance(previous, point)
                track.append(Sample(distance: distance, position: point))
                previous = point
            }
        }
        route = track
    }

    func pose(at time: Double) -> Pose? {
        guard time > 0 else { return nil }
        let swell = 0.67 * sin(time * 0.212 + 1.2) + 0.33 * sin(time * 0.117 + 0.9)
        let entry = min(1, time / 2.4)
        let surfacing = max(0, min(1, (swell + 0.28) / 0.94))
        let light = entry * entry * (3 - 2 * entry) * surfacing * surfacing * (3 - 2 * surfacing)
        guard light > 0.002 else { return nil }
        let distance = time * 0.028 + 0.037 * sin(time * 0.14) + 0.0065 * sin(time * 1.38)
        let center = position(at: distance)
        let ahead = position(at: distance + 0.018)
        let behind = position(at: distance - 0.018)
        let tangent = ahead - behind
        let heading = simd_normalize(tangent - center * simd_dot(center, tangent))
        let turn = simd_dot(center, simd_cross(simd_normalize(center - behind), simd_normalize(ahead - center)))
        let bank = Float(max(-0.19, min(0.19, turn * 2.2)))
        return Pose(centerAndLight: SIMD4(SIMD3<Float>(center), Float(light)),
                    heading: SIMD4(SIMD3<Float>(heading), bank))
    }

    private func position(at distance: Double) -> SIMD3<Double> {
        let length = route[route.count - 1].distance
        let wrapped = distance - floor(distance / length) * length
        var lower = 0
        var upper = route.count - 1
        while upper - lower > 1 {
            let middle = (lower + upper) / 2
            if route[middle].distance <= wrapped {
                lower = middle
            } else {
                upper = middle
            }
        }
        let start = route[lower], end = route[upper]
        let proportion = (wrapped - start.distance) / (end.distance - start.distance)
        return simd_normalize(start.position + (end.position - start.position) * proportion)
    }

    static func particles() -> [SIMD4<Float>] {
        var vertices: [SIMD4<Float>] = []
        let tau = Float.pi * 2
        let golden = Float.pi * (3 - sqrt(5))
        for (start, end) in zip(profile, profile.dropFirst()) {
            let count = Int(ceil((end.x - start.x) * 93))
            for step in 0..<count {
                let t = Float(step) / Float(count)
                let x = start.x + (end.x - start.x) * t
                let width = start.width + (end.width - start.width) * t
                let ring = max(7, Int(width * 232))
                for index in 0..<ring {
                    let angle = Float(index) * tau / Float(ring) + Float(step) * golden
                    let body = bodyPoint(x: x, width: width, angle: angle)
                    vertices.append(SIMD4(body, 0))
                }
            }
        }
        for side: Float in [-1, 1] {
            for index in 0..<38 {
                let span = Float(index) / 37
                let z = side * span * 0.335
                let front = -0.50 - 0.19 * pow(span, 1.68)
                let chord = (1 - span) * (0.096 + 0.182 * sin(span * .pi))
                let steps = max(1, Int(chord * 75))
                for step in 0..<steps {
                    let t = Float(step) / Float(steps)
                    vertices.append(SIMD4(front - chord * t, 0.017 * sin(t * .pi) - 0.027 * span, z, 1))
                }
            }
            for index in 0..<33 {
                let span = Float(index) / 32
                let z = side * (0.116 + span * 0.235)
                let chord = (1 - span) * (0.112 + 0.025 * sin(span * .pi))
                let front = 0.24 - 0.28 * pow(span, 1.4)
                let steps = max(1, Int(chord * 106))
                for step in 0..<steps {
                    let t = Float(step) / Float(steps)
                    let y = -0.046 - span * 0.049 + 0.019 * sin(t * .pi)
                    vertices.append(SIMD4(front - chord * t, y, z, 2))
                }
            }
        }
        for index in 0..<14 {
            let span = Float(index) / 13
            for step in 0..<(14 - index) {
                let y = 0.08 + span * 0.126
                let x = -0.17 - span * 0.11 - Float(step) * 0.009
                vertices.append(SIMD4(x, y, 0.008 * (1 - span), 3))
            }
        }
        return vertices
    }

    static func contours() -> [SIMD4<Float>] {
        let strokes: [(start: Float, end: Float, angle: Float, bend: Float)] = [
            (-0.36, 0.36, 0.44, 0.12),
            (-0.27, 0.45, 1.26, -0.17),
            (-0.12, 0.43, 2.48, 0.15)
        ]
        return strokes.flatMap { stroke in
            (0..<contourSamples).map { index in
                let progress = Float(index) / Float(contourSamples - 1)
                let x = stroke.start + progress * (stroke.end - stroke.start)
                let upper = profile.firstIndex(where: { $0.x > x }) ?? (profile.count - 1)
                let start = profile[upper - 1], end = profile[upper]
                let t = (x - start.x) / (end.x - start.x)
                let width = start.width + t * (end.width - start.width)
                let angle = stroke.angle + sin(progress * .pi) * stroke.bend
                return SIMD4(bodyPoint(x: x, width: width, angle: angle), progress)
            }
        }
    }

    private static func bodyPoint(x: Float, width: Float, angle: Float) -> SIMD3<Float> {
        let taper = max(0, min(1, (x - 0.22) / 0.12))
        let y = sin(angle) * width * (0.79 - taper * 0.11)
        return SIMD3(x, y, cos(angle) * width)
    }
}
