import Foundation
import simd

enum RadioOrbitModels {
    static func particles() -> [SIMD4<Float>] {
        station() + satellite()
    }

    private enum Material: Int {
        case metal, solar, gold, marking
    }

    // Local X points along the flight path, Y spans the model, and Z gives it depth.
    private typealias Point = SIMD3<Float>

    private struct Model {
        let orbit: Int
        var points: [SIMD4<Float>] = []

        mutating func dot(_ point: Point, _ material: Material) {
            points.append(SIMD4(point, Float(orbit * 4 + material.rawValue)))
        }

        mutating func tube(_ start: Point, _ end: Point, _ radius: Float, _ material: Material,
                           tip: Float? = nil) {
            let axis = simd_normalize(end - start)
            let reference = abs(axis.z) < 0.9 ? Point(0, 0, 1) : Point(0, 1, 0)
            let wide = simd_normalize(simd_cross(reference, axis))
            let deep = simd_cross(axis, wide)
            let sections = max(2, Int(ceil(simd_distance(start, end) * 22)))
            let round = max(6, Int(ceil(max(radius, tip ?? radius) * 91)))
            for section in 0...sections {
                let t = Float(section) / Float(sections)
                let center = start + (end - start) * t
                let width = radius + ((tip ?? radius) - radius) * t
                for step in 0..<round {
                    let angle = (Float(step) + Float(section % 2) * 0.5) * 2 * .pi / Float(round)
                    dot(center + (wide * cos(angle) + deep * sin(angle)) * width, material)
                }
            }
        }

        mutating func panel(_ center: Point, length: Float, span: Float, tilt: Float) {
            let columns = max(3, Int(ceil(length * 16)))
            let rows = max(3, Int(ceil(span * 16)))
            for row in 0...rows {
                let y = (Float(row) / Float(rows) - 0.5) * span
                for column in 0...columns {
                    let x = (Float(column) / Float(columns) - 0.5) * length
                    let rail = row == 0 || row == rows || column == 0 || column == columns
                    dot(center + Point(x, y * cos(tilt), y * sin(tilt)), rail ? .metal : .solar)
                }
            }
        }
    }

    private static func station() -> [SIMD4<Float>] {
        var model = Model(orbit: 1)
        model.tube(Point(-0.79, 0, 0), Point(-0.67, 0, 0), 0.052, .metal, tip: 0.084)
        model.tube(Point(-0.67, 0, 0), Point(-0.35, 0, 0), 0.084, .metal)
        model.tube(Point(-0.35, 0, 0), Point(-0.23, 0, 0), 0.084, .metal, tip: 0.136)
        model.tube(Point(-0.23, 0, 0), Point(0.19, 0, 0), 0.136, .metal)
        model.tube(Point(0.19, 0, 0), Point(0.32, 0, 0), 0.136, .metal, tip: 0.112)
        model.tube(Point(0.32, 0, 0), Point(0.52, 0, 0), 0.112, .metal, tip: 0.064)
        model.tube(Point(0.52, 0, 0), Point(0.87, 0, 0), 0.064, .metal, tip: 0.051)
        model.tube(Point(0.28, 0, -0.09), Point(0.28, 0, -0.43), 0.061, .metal, tip: 0.083)
        model.tube(Point(0.28, 0, -0.43), Point(0.28, 0, -0.54), 0.083, .metal, tip: 0.037)
        for side: Float in [-1, 1] {
            model.tube(Point(0.29, side * 0.09, 0), Point(0.29, side * 0.29, 0), 0.077, .metal, tip: 0.113)
            model.tube(Point(0.29, side * 0.29, 0), Point(0.29, side * 0.76, 0), 0.113, .metal, tip: 0.097)
            model.tube(Point(0.29, side * 0.76, 0), Point(0.29, side * 0.96, 0), 0.097, .metal, tip: 0.037)
            model.tube(Point(0.29, side * 0.92, 0), Point(0.29, side * 1.10, 0), 0.030, .metal)
            for direction: Float in [-1, 1] {
                for lane: Float in [-1, 1] {
                    let center = Point(0.29 + direction * 0.61, side * 1.07 + lane * 0.078, 0)
                    model.panel(center, length: 1.10, span: 0.135, tilt: side * 0.14)
                }
            }
            model.tube(Point(-0.49, side * 0.062, 0), Point(-0.49, side * 0.25, 0), 0.019, .metal)
            model.panel(Point(-0.49, side * 0.36, 0), length: 0.24, span: 0.27, tilt: side * 0.21)
        }
        for row in 0...7 {
            let y = (Float(row) / 7 - 0.5) * 0.166
            for column in 0...11 {
                let x = 0.17 - Float(column) * 0.022
                let z = sqrt(0.145 * 0.145 - y * y)
                let star = (row == 5 && (column == 1 || column == 2 || column == 3 || column == 5))
                    || (row == 6 && (column == 2 || column == 4))
                    || (row == 4 && (column == 2 || column == 5)) || (row == 3 && column == 4)
                model.dot(Point(x, y, z), star ? .gold : .marking)
            }
        }
        return model.points
    }

    private static func satellite() -> [SIMD4<Float>] {
        var model = Model(orbit: 2)
        model.tube(Point(-0.34, 0, 0), Point(0.26, 0, 0), 0.185, .gold, tip: 0.167)
        model.tube(Point(-0.37, 0, 0), Point(-0.31, 0, 0), 0.19, .metal)
        model.tube(Point(0.23, 0, 0), Point(0.36, 0, 0), 0.169, .metal, tip: 0.065)
        for side: Float in [-1, 1] {
            model.tube(Point(-0.06, side * 0.16, 0), Point(-0.06, side * 0.40, 0), 0.039, .metal)
            model.panel(Point(-0.06, side * 0.71, 0), length: 0.46, span: 0.73, tilt: side * 0.22)
        }
        for ring in 1...8 {
            let r = Float(ring) / 8
            for sample in 0..<(ring * 5) {
                let angle = Float(sample) * 2 * .pi / Float(ring * 5)
                model.dot(Point(0.35 + 0.18 * r * r, cos(angle) * r * 0.31, sin(angle) * r * 0.31),
                          ring == 8 ? .metal : .solar)
            }
        }
        model.tube(Point(0.35, 0, 0), Point(0.68, 0, 0), 0.025, .metal)
        return model.points
    }
}
