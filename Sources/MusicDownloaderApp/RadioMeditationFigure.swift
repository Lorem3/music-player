import Foundation
import simd

enum RadioMeditationFigure {
    struct Particle {
        let position: SIMD4<Float>
        let normal: SIMD4<Float>
    }

    private typealias Vector = SIMD3<Float>

    private struct Volume {
        let center: Vector
        let radii: Vector
        let axis: Vector
        let wide: Vector
        let forward: Vector
        let scale: Float
        let blend: Float

        init(_ center: Vector, _ radii: Vector, axis: Vector = Vector(0, 1, 0), blend: Float = 0.032) {
            self.center = center
            self.radii = 1 / radii
            self.axis = axis
            wide = simd_normalize(simd_cross(axis, Vector(0, 0, 1)))
            forward = simd_cross(wide, axis)
            scale = min(radii.x, radii.y, radii.z)
            self.blend = blend
        }

        func distance(to point: Vector) -> Float {
            let offset = point - center
            let local = Vector(simd_dot(offset, wide), simd_dot(offset, axis), simd_dot(offset, forward))
            return (simd_length(local * radii) - 1) * scale
        }
    }

    private static func limb(_ start: Vector, _ end: Vector, width: Float, depth: Float,
                             blend: Float = 0.032) -> Volume {
        let delta = end - start
        return Volume((start + end) * 0.5, Vector(width, simd_length(delta) * 0.5 + width * 0.66, depth),
                      axis: simd_normalize(delta), blend: blend)
    }

    private static func pose() -> [Volume] {
        var volumes = [
            Volume(Vector(0, -0.230, 0.019), Vector(0.236, 0.174, 0.169)),
            Volume(Vector(0, -0.058, -0.016), Vector(0.174, 0.243, 0.143)),
            Volume(Vector(0, 0.169, -0.011), Vector(0.229, 0.214, 0.146), blend: 0.058),
            Volume(Vector(0, 0.291, -0.022), Vector(0.178, 0.105, 0.111), blend: 0.050),
            Volume(Vector(0, 0.369, -0.015), Vector(0.081, 0.125, 0.081), blend: 0.050),
            Volume(Vector(0, 0.564, -0.014), Vector(0.125, 0.158, 0.119), blend: 0.028),
            Volume(Vector(0, 0.529, 0.026), Vector(0.107, 0.114, 0.108), blend: 0.032),
            Volume(Vector(0, 0.472, 0.024), Vector(0.078, 0.060, 0.090), blend: 0.026)
        ]
        for side: Float in [-1, 1] {
            let shoulder = Vector(side * 0.203, 0.245, -0.025)
            let elbow = Vector(side * 0.292, -0.069, 0.026)
            let wrist = Vector(side * 0.146, -0.241, 0.247)
            let knee = Vector(side * 0.452, -0.316, 0.117)
            volumes += [
                Volume(shoulder, Vector(0.086, 0.092, 0.097), blend: 0.050),
                limb(shoulder, elbow, width: 0.077, depth: 0.077),
                Volume(elbow, Vector(0.064, 0.070, 0.067)),
                limb(elbow, wrist, width: 0.059, depth: 0.062),
                limb(wrist, Vector(side * 0.058, -0.260, 0.299), width: 0.047, depth: 0.033, blend: 0.016),
                Volume(Vector(side * 0.040, -0.267 + side * 0.013, 0.305),
                       Vector(0.069, 0.026, 0.041), blend: 0.013),
                limb(Vector(side * 0.119, -0.277, 0.004), knee, width: 0.121, depth: 0.133, blend: 0.047),
                Volume(knee, Vector(0.091, 0.119, 0.126), blend: 0.033),
                limb(knee, Vector(-side * 0.191, -0.419, 0.309), width: 0.071,
                     depth: 0.087, blend: 0.036),
                Volume(Vector(-side * 0.195, -0.420, 0.309), Vector(0.120, 0.059, 0.067), blend: 0.021)
            ]
        }
        return volumes
    }

    static func particles() -> [Particle] {
        let volumes = pose()
        let origin = Vector(-0.624, -0.528, -0.264)
        let step: Float = 0.0195
        let width = 65, height = 67, depth = 36
        let plane = width * height
        var field = [Float](repeating: 0, count: plane * depth)

        for z in 0..<depth {
            for y in 0..<height {
                for x in 0..<width {
                    let point = origin + Vector(Float(x), Float(y), Float(z)) * step
                    var surface: Float = 1
                    for volume in volumes {
                        let distance = volume.distance(to: point)
                        let overlap = max(0, volume.blend - abs(surface - distance)) / volume.blend
                        surface = min(surface, distance) - overlap * overlap * volume.blend * 0.25
                    }
                    field[z * plane + y * width + x] = surface
                }
            }
        }

        func normal(at i: Int) -> Vector {
            Vector(field[i + 1] - field[i - 1], field[i + width] - field[i - width],
                   field[i + plane] - field[i - plane])
        }

        let edges: [(Int, Vector)] = [(1, Vector(1, 0, 0)), (width, Vector(0, 1, 0)), (plane, Vector(0, 0, 1))]
        var points: [Particle] = []
        points.reserveCapacity(28_000)
        var state: UInt32 = 0x2fa70d51
        func random() -> Float {
            state = state &* 1_664_525 &+ 1_013_904_223
            return Float(state >> 8) / 16_777_216
        }

        // Emit from the single blended surface. Tangential jitter keeps voxel rows from showing through.
        for z in 1..<(depth - 2) {
            for y in 1..<(height - 2) {
                for x in 1..<(width - 2) {
                    let i = z * plane + y * width + x
                    let start = field[i]
                    let point = origin + Vector(Float(x), Float(y), Float(z)) * step
                    for (stride, axis) in edges {
                        let end = field[i + stride]
                        guard (start < 0) != (end < 0) else { continue }
                        let fraction = start / (start - end)
                        let surface = point + axis * (fraction * step)
                        let a = normal(at: i)
                        let b = normal(at: i + stride)
                        let n = simd_normalize(a + (b - a) * fraction)
                        let reference = abs(n.y) < 0.82 ? Vector(0, 1, 0) : Vector(1, 0, 0)
                        let tangent = simd_normalize(simd_cross(n, reference))
                        let bitangent = simd_cross(n, tangent)
                        for _ in 0..<3 {
                            let jitter = (tangent * (random() - 0.5) + bitangent * (random() - 0.5)) * (step * 0.93)
                            points.append(Particle(position: SIMD4(surface + jitter, random()), normal: SIMD4(n, random())))
                        }
                    }
                }
            }
        }

        func trace(_ count: Int, intensity: Float, path: (Float) -> SIMD2<Float>) {
            for sample in 0..<count {
                let target = path(Float(sample) / Float(count - 1))
                    + SIMD2(random() - 0.5, random() - 0.5) * 0.0032
                let grid = (target - SIMD2(origin.x, origin.y)) / step
                let x = Int(grid.x), y = Int(grid.y)
                guard (1..<(width - 2)).contains(x), (1..<(height - 2)).contains(y) else { continue }
                let fx = grid.x - Float(x), fy = grid.y - Float(y)
                let base = y * width + x

                func distance(at i: Int) -> Float {
                    let lower = field[i] + (field[i + 1] - field[i]) * fx
                    let upper = field[i + width] + (field[i + width + 1] - field[i + width]) * fx
                    return lower + (upper - lower) * fy
                }

                for z in (1..<(depth - 2)).reversed() {
                    let i = z * plane + base
                    let near = distance(at: i + plane), far = distance(at: i)
                    guard far < 0, near >= 0 else { continue }
                    let t = far / (far - near)
                    let a = normal(at: i), b = normal(at: i + plane)
                    let n = simd_normalize(a + (b - a) * t)
                    let point = Vector(target.x, target.y, origin.z + (Float(z) + t) * step) + n * 0.0009
                    points.append(Particle(position: SIMD4(point, random()), normal: SIMD4(n, 1 + intensity)))
                    break
                }
            }
        }

        for side: Float in [-1, 1] {
            for fold in 0..<3 {
                let layer = Float(fold)
                trace(63, intensity: 0.35 - layer * 0.079) { t in
                    SIMD2(side * (0.099 + t * 0.359),
                          -0.445 + sin(t * .pi * 0.70) * (0.103 + layer * 0.026) - layer * 0.016)
                }
            }
        }
        for fold in 0..<6 {
            let layer = Float(fold)
            trace(72, intensity: fold == 0 ? 0.65 : 0.26 - layer * 0.018) { t in
                let x = 0.144 - t * (0.336 - layer * 0.038) + sin(t * .pi) * (0.034 + layer * 0.007)
                let y = 0.312 - layer * 0.018 - t * (0.451 + layer * 0.034)
                return SIMD2(x, y)
            }
        }
        return points
    }
}
