import Foundation
import simd

// Particle models that live on the Moon and Mars. The fourth component stores a
// part code that the solar life shaders use to animate cloth, wheels, cranes and sparks.
enum RadioSolarLife {
    // Flag part codes: 0 pole and knob, 1 red cloth, 2 golden stars, 3 dust mound.
    static func flag() -> [SIMD4<Float>] {
        var model = LifeModel()
        model.capsule(from: SIMD3(0, 0.01, 0), to: SIMD3(0, 1.34, 0), radius: 0.028, count: 80, part: 0)
        model.sphere(center: SIMD3(0, 1.36, 0), radii: SIMD3(0.042, 0.042, 0.042), count: 30, part: 0)
        model.dome(center: SIMD3(0, 0, 0), radius: 0.16, count: 70, part: 3, maxHeight: 0.05)
        model.ring(center: SIMD3(0, 0.012, 0), radius: 0.21, count: 46, part: 3)
        let low = SIMD2<Float>(0.045, 0.70)
        let high = SIMD2<Float>(0.965, 1.30)
        let columns = 40
        let rows = 26
        for row in 0...rows {
            for column in 0...columns {
                let fx = Float(column) / Float(columns)
                let fy = Float(row) / Float(rows)
                let point = SIMD2(low.x + (high.x - low.x) * fx + (lifeNoise(row * 97 + column * 13, 5) - 0.5) * 0.014,
                                  low.y + (high.y - low.y) * fy + (lifeNoise(row * 61 + column * 29, 9) - 0.5) * 0.014)
                if insideStars(point) { continue }
                let depth = (lifeNoise(row * 17 + column * 7, 3) - 0.5) * 0.012
                model.dot(SIMD3(point.x, point.y, depth), 1)
            }
        }
        for mark in starMarks {
            model.star(center: mark.center, outer: mark.radius, count: mark.count, part: 2)
        }
        return model.points
    }

    // Rover part codes: 0 chassis and mast, 1 solar deck, 2 wheels, 3 camera and dish, 4 arm.
    static func rover() -> [SIMD4<Float>] {
        var model = LifeModel()
        model.box(SIMD3(-0.72, 0.44, -0.40), SIMD3(0.72, 0.74, 0.40), spacing: 0.11, part: 0)
        model.grid(center: SIMD3(0, 0.80, 0), size: SIMD2(1.16, 0.66), tilt: 0, spacing: 0.06, part: 1)
        for x: Float in [-0.62, 0, 0.62] {
            for side: Float in [-1, 1] {
                model.cylinder(center: SIMD3(x, 0.27, side * 0.50), radius: 0.25, width: 0.16,
                               count: 44, part: 2)
            }
        }
        model.capsule(from: SIMD3(0.50, 0.74, 0), to: SIMD3(0.50, 1.10, 0), radius: 0.045, count: 32, part: 0)
        model.box(SIMD3(0.42, 1.08, -0.11), SIMD3(0.60, 1.28, 0.11), spacing: 0.06, part: 3)
        model.dish(center: SIMD3(-0.34, 0.98, 0), radius: 0.16, count: 70, part: 3, tilt: 0.5)
        model.capsule(from: SIMD3(0.68, 0.60, 0.20), to: SIMD3(1.02, 0.36, 0.10), radius: 0.045, count: 30, part: 4)
        model.ring(center: SIMD3(1.05, 0.33, 0.09), radius: 0.07, count: 22, part: 4)
        return model.points
    }

    // Base part codes: 0 finished structures, 1 dome shell under construction, 2 solar panels,
    // 3 pad lights, 4 dish, 5 crane, 6 ribs and scaffold, 7 rim beacons, 8 welding sparks.
    static func base() -> [SIMD4<Float>] {
        var model = LifeModel()
        model.dome(center: SIMD3(0, 0, 0), radius: 0.56, count: 2000, part: 1, maxHeight: 0.20)
        for lane in 0..<8 {
            let angle = Float(lane) * 2 * .pi / 8
            for step in 0...24 {
                let polar = Float(step) / 24 * .pi / 2
                let radius = sin(polar) * 0.56
                model.dot(SIMD3(cos(angle) * radius, cos(polar) * 0.56, sin(angle) * radius), 6)
            }
        }
        model.ring(center: SIMD3(0, 0.20, 0), radius: 0.521, count: 90, part: 7)
        for pole in 0..<6 {
            let angle = Float(pole) * 2 * .pi / 6 + 0.4
            let x = cos(angle) * 0.61
            let z = sin(angle) * 0.61
            model.capsule(from: SIMD3(x, 0, z), to: SIMD3(x, 0.64, z), radius: 0.018, count: 22, part: 6)
            model.capsule(from: SIMD3(x * 0.94, 0.42, z * 0.94), to: SIMD3(x * 0.99, 0.64, z * 0.99),
                          radius: 0.014, count: 8, part: 6)
        }
        model.dome(center: SIMD3(-0.68, 0, 0.38), radius: 0.34, count: 700, part: 0, maxHeight: nil)
        model.dome(center: SIMD3(-0.10, 0, -0.66), radius: 0.24, count: 440, part: 0, maxHeight: nil)
        model.capsule(from: SIMD3(-0.10, 0.10, 0.10), to: SIMD3(-0.50, 0.10, 0.30), radius: 0.10, count: 60, part: 0)
        model.capsule(from: SIMD3(-0.20, 0.10, -0.10), to: SIMD3(-0.12, 0.10, -0.48), radius: 0.085, count: 52, part: 0)
        model.ring(center: SIMD3(0.70, 0.015, 0.62), radius: 0.26, count: 70, part: 3)
        model.ring(center: SIMD3(0.70, 0.015, 0.62), radius: 0.17, count: 46, part: 3)
        for row in 0..<3 {
            let z = -0.72 + Float(row) * 0.17
            model.grid(center: SIMD3(0.56, 0.15, z), size: SIMD2(0.32, 0.11), tilt: 0.5, spacing: 0.05, part: 2)
            model.capsule(from: SIMD3(0.56, 0, z), to: SIMD3(0.56, 0.11, z), radius: 0.016, count: 8, part: 2)
        }
        model.capsule(from: SIMD3(-0.55, 0, -0.45), to: SIMD3(-0.55, 0.85, -0.45), radius: 0.03, count: 40, part: 0)
        model.dish(center: SIMD3(-0.55, 0.88, -0.45), radius: 0.14, count: 44, part: 4, tilt: 1.0)
        model.capsule(from: SIMD3(0.85, 0, -0.12), to: SIMD3(0.85, 1.15, -0.12), radius: 0.035, count: 40, part: 5)
        model.capsule(from: SIMD3(0.85, 1.12, -0.12), to: SIMD3(1.62, 1.12, -0.12), radius: 0.028, count: 32, part: 5)
        model.capsule(from: SIMD3(0.85, 1.12, -0.12), to: SIMD3(0.58, 1.12, -0.12), radius: 0.024, count: 18, part: 5)
        model.capsule(from: SIMD3(1.50, 1.10, -0.12), to: SIMD3(1.50, 0.55, -0.12), radius: 0.012, count: 26, part: 5)
        model.box(SIMD3(1.44, 0.48, -0.18), SIMD3(1.57, 0.56, -0.06), spacing: 0.045, part: 5)
        for spark in 0..<26 {
            let angle = lifeNoise(spark, 3) * 2 * .pi
            let radius = 0.30 + lifeNoise(spark, 7) * 0.30
            let height = 0.16 + lifeNoise(spark, 11) * 0.24
            model.dot(SIMD3(cos(angle) * radius, height, sin(angle) * radius), 8)
        }
        return model.points
    }

    private struct StarMark {
        var center: SIMD2<Float>
        var radius: Float
        var count: Int
    }

    // One large star and four small ones in the upper hoist corner of the cloth.
    private static let starMarks: [StarMark] = [
        StarMark(center: SIMD2(0.255, 1.150), radius: 0.085, count: 220),
        StarMark(center: SIMD2(0.398, 1.225), radius: 0.032, count: 60),
        StarMark(center: SIMD2(0.458, 1.150), radius: 0.032, count: 60),
        StarMark(center: SIMD2(0.468, 1.058), radius: 0.032, count: 60),
        StarMark(center: SIMD2(0.400, 0.990), radius: 0.032, count: 60),
    ]

    private static func insideStars(_ point: SIMD2<Float>) -> Bool {
        for mark in starMarks where lifePointInPolygon(point, lifeStarOutline(center: mark.center,
                                                                             radius: mark.radius)) {
            return true
        }
        return false
    }
}

private struct LifeModel {
    var points: [SIMD4<Float>] = []

    mutating func dot(_ point: SIMD3<Float>, _ part: Float) {
        points.append(SIMD4(point, part))
    }

    mutating func sphere(center: SIMD3<Float>, radii: SIMD3<Float>, count: Int, part: Float) {
        let golden = Float.pi * (3 - Float(5).squareRoot())
        for index in 0..<count {
            let y = 1 - 2 * (Float(index) + 0.5) / Float(count)
            let ring = (max(0, 1 - y * y)).squareRoot()
            let angle = Float(index) * golden
            dot(center + SIMD3(cos(angle) * ring, y, sin(angle) * ring) * radii, part)
        }
    }

    mutating func star(center: SIMD2<Float>, outer: Float, count: Int, part: Float) {
        let outline = lifeStarOutline(center: center, radius: outer)
        var placed = 0
        var attempt = 0
        while placed < count && attempt < count * 30 {
            let angle = lifeNoise(attempt, 41) * 2 * .pi
            let radius = outer * lifeNoise(attempt, 73).squareRoot()
            let candidate = center + SIMD2(cos(angle), sin(angle)) * radius
            if lifePointInPolygon(candidate, outline) {
                dot(SIMD3(candidate.x, candidate.y, 0), part)
                placed += 1
            }
            attempt += 1
        }
    }

    mutating func capsule(from: SIMD3<Float>, to: SIMD3<Float>, radius: Float, count: Int, part: Float) {
        let axis = simd_normalize(to - from)
        let reference = abs(axis.z) < 0.9 ? SIMD3<Float>(0, 0, 1) : SIMD3<Float>(0, 1, 0)
        let wide = simd_normalize(simd_cross(reference, axis))
        let deep = simd_cross(axis, wide)
        let sections = max(2, Int(ceil(simd_distance(from, to) * 12)))
        let round = max(4, count / (sections + 1))
        for section in 0...sections {
            let t = Float(section) / Float(sections)
            let center = from + (to - from) * t
            for step in 0..<round {
                let angle = (Float(step) + Float(section % 2) * 0.5) * 2 * .pi / Float(round)
                dot(center + (wide * cos(angle) + deep * sin(angle)) * radius, part)
            }
        }
    }

    mutating func cylinder(center: SIMD3<Float>, radius: Float, width: Float, count: Int, part: Float) {
        for index in 0..<count {
            let angle = Float(index) * 2 * .pi / Float(count)
            for end in [center.z - width * 0.5, center.z + width * 0.5] {
                dot(SIMD3(center.x + cos(angle) * radius, center.y + sin(angle) * radius, end), part)
            }
        }
    }

    mutating func ring(center: SIMD3<Float>, radius: Float, count: Int, part: Float) {
        for index in 0..<count {
            let angle = Float(index) * 2 * .pi / Float(count)
            dot(center + SIMD3(cos(angle) * radius, 0, sin(angle) * radius), part)
        }
    }

    mutating func dish(center: SIMD3<Float>, radius: Float, count: Int, part: Float, tilt: Float) {
        for index in 0..<count {
            let angle = Float(index) * 2 * .pi / Float(count)
            let across = cos(angle) * radius
            let along = sin(angle) * radius
            dot(center + SIMD3(across, along * cos(tilt), along * sin(tilt)), part)
        }
        dot(center, part)
    }

    mutating func grid(center: SIMD3<Float>, size: SIMD2<Float>, tilt: Float, spacing: Float, part: Float) {
        let columns = max(2, Int(ceil(size.x / spacing)))
        let rows = max(2, Int(ceil(size.y / spacing)))
        for row in 0...rows {
            let y = (Float(row) / Float(rows) - 0.5) * size.y
            for column in 0...columns {
                let x = (Float(column) / Float(columns) - 0.5) * size.x
                dot(center + SIMD3(x, y * cos(tilt), y * sin(tilt)), part)
            }
        }
    }

    mutating func box(_ low: SIMD3<Float>, _ high: SIMD3<Float>, spacing: Float, part: Float) {
        let xs = lifeAxis(low.x, high.x, spacing)
        let ys = lifeAxis(low.y, high.y, spacing)
        let zs = lifeAxis(low.z, high.z, spacing)
        for y in ys {
            for z in zs {
                dot(SIMD3(low.x, y, z), part)
                dot(SIMD3(high.x, y, z), part)
            }
        }
        for x in xs {
            for z in zs {
                dot(SIMD3(x, low.y, z), part)
                dot(SIMD3(x, high.y, z), part)
            }
        }
        for x in xs {
            for y in ys {
                dot(SIMD3(x, y, low.z), part)
                dot(SIMD3(x, y, high.z), part)
            }
        }
    }

    mutating func dome(center: SIMD3<Float>, radius: Float, count: Int, part: Float, maxHeight: Float?) {
        let golden = Float.pi * (3 - Float(5).squareRoot())
        let total = count * 2
        for index in 0..<total {
            let y = 1 - 2 * (Float(index) + 0.5) / Float(total)
            guard y > 0, maxHeight.map({ y * radius <= $0 }) ?? true else { continue }
            let ring = (max(0, 1 - y * y)).squareRoot()
            let angle = Float(index) * golden
            dot(center + SIMD3(cos(angle) * ring, y, sin(angle) * ring) * radius, part)
        }
    }
}

private func lifeAxis(_ lower: Float, _ upper: Float, _ spacing: Float) -> [Float] {
    var values: [Float] = []
    var value = lower
    while value <= upper + 0.0001 {
        values.append(value)
        value += spacing
    }
    return values
}

private func lifeNoise(_ index: Int, _ salt: Int) -> Float {
    var bits = UInt32(truncatingIfNeeded: index) &+ UInt32(salt) &* 0x9E3779B9
    bits = (bits ^ (bits >> 16)) &* 0x7FEB352D
    bits = (bits ^ (bits >> 15)) &* 0x846CA68B
    return Float((bits ^ (bits >> 16)) & 0xFFFFFF) / 16_777_216
}

private func lifeStarOutline(center: SIMD2<Float>, radius: Float) -> [SIMD2<Float>] {
    let inner = radius * 0.382
    return (0..<10).map { index in
        let angle = -Float.pi / 2 + Float(index) * Float.pi / 5
        let reach = index.isMultiple(of: 2) ? radius : inner
        return center + SIMD2(cos(angle), sin(angle)) * reach
    }
}

private func lifePointInPolygon(_ point: SIMD2<Float>, _ outline: [SIMD2<Float>]) -> Bool {
    var inside = false
    var previous = outline.count - 1
    for index in 0..<outline.count {
        let a = outline[index]
        let b = outline[previous]
        if (a.y > point.y) != (b.y > point.y),
           point.x < (b.x - a.x) * (point.y - a.y) / (b.y - a.y) + a.x {
            inside.toggle()
        }
        previous = index
    }
    return inside
}