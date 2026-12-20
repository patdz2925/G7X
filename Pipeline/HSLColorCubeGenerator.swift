import CoreImage
import Foundation

/// Builds and caches a 32×32×32 3D Color Cube (`CIColorCubeWithColorSpace`) for 8-channel per-color HSL grading.
/// Evaluating all 8 channels inside a single 3D LUT texture executes in one GPU pass on Metal with zero banding.
final class HSLColorCubeGenerator: @unchecked Sendable {
    static let shared = HSLColorCubeGenerator()

    private struct CacheKey: Equatable {
        let red: HSLAdjustment
        let orange: HSLAdjustment
        let yellow: HSLAdjustment
        let green: HSLAdjustment
        let aqua: HSLAdjustment
        let blue: HSLAdjustment
        let purple: HSLAdjustment
        let magenta: HSLAdjustment
    }

    private let lock = NSLock()
    private var lastKey: CacheKey?
    private var lastCubeData: Data?

    static let cubeDimension: Int = 32

    func cubeData(for params: EditParameters) -> Data {
        let key = CacheKey(
            red: params.hslRed,
            orange: params.hslOrange,
            yellow: params.hslYellow,
            green: params.hslGreen,
            aqua: params.hslAqua,
            blue: params.hslBlue,
            purple: params.hslPurple,
            magenta: params.hslMagenta
        )

        lock.lock()
        if let cachedKey = lastKey, cachedKey == key, let cachedData = lastCubeData {
            lock.unlock()
            return cachedData
        }
        lock.unlock()

        let dim = Self.cubeDimension
        let totalEntries = dim * dim * dim * 4
        var cube = [Float](repeating: 0, count: totalEntries)

        let channels: [(center: Double, adj: HSLAdjustment)] = HSLColorChannel.allCases.map {
            ($0.centerHueDegrees, params.hsl(for: $0))
        }

        let denom = Double(dim - 1)
        var offset = 0

        for z in 0..<dim {
            let b = Double(z) / denom
            for y in 0..<dim {
                let g = Double(y) / denom
                for x in 0..<dim {
                    let r = Double(x) / denom

                    let (h, s, l) = Self.rgbToHSL(r: r, g: g, b: b)

                    if s < 0.015 {
                        // Achromatic grays stay strictly neutral so white balance never shifts
                        cube[offset] = Float(r)
                        cube[offset + 1] = Float(g)
                        cube[offset + 2] = Float(b)
                        cube[offset + 3] = 1.0
                        offset += 4
                        continue
                    }

                    var hueShiftDeg = 0.0
                    var satDelta = 0.0
                    var lumDelta = 0.0

                    // Raised-cosine hue window (~48° half-width) smoothly blends neighboring color bands
                    for (center, adj) in channels {
                        if adj.isNeutral { continue }
                        let dist = Self.shortestAngleDistance(h, center)
                        let bandwidth = 48.0
                        if dist < bandwidth {
                            let weight = 0.5 * (1.0 + cos(.pi * dist / bandwidth))
                            hueShiftDeg += (adj.hue / 100.0) * 28.0 * weight
                            satDelta += (adj.saturation / 100.0) * weight
                            lumDelta += (adj.luminance / 100.0) * 0.28 * weight
                        }
                    }

                    var newH = (h + hueShiftDeg).truncatingRemainder(dividingBy: 360.0)
                    if newH < 0 { newH += 360.0 }

                    let newS: Double
                    if satDelta >= 0 {
                        newS = min(1.0, s + (1.0 - s) * satDelta * 0.85)
                    } else {
                        newS = max(0.0, s * (1.0 + satDelta))
                    }

                    // Protect pure highlights and deep shadows when adjusting channel luminance
                    let midtoneEnvelope = s * (1.0 - pow(abs(2.0 * l - 1.0), 1.6))
                    let newL = min(1.0, max(0.0, l + lumDelta * midtoneEnvelope))

                    let (nr, ng, nb) = Self.hslToRGB(h: newH, s: newS, l: newL)
                    cube[offset] = Float(nr)
                    cube[offset + 1] = Float(ng)
                    cube[offset + 2] = Float(nb)
                    cube[offset + 3] = 1.0
                    offset += 4
                }
            }
        }

        let data = cube.withUnsafeBufferPointer { buffer in
            Data(buffer: buffer)
        }

        lock.lock()
        lastKey = key
        lastCubeData = data
        lock.unlock()
        return data
    }

    private static func shortestAngleDistance(_ a: Double, _ b: Double) -> Double {
        let diff = abs(a - b).truncatingRemainder(dividingBy: 360.0)
        return diff > 180.0 ? 360.0 - diff : diff
    }

    private static func rgbToHSL(r: Double, g: Double, b: Double) -> (h: Double, s: Double, l: Double) {
        let maxC = max(r, max(g, b))
        let minC = min(r, min(g, b))
        let l = (maxC + minC) * 0.5
        let delta = maxC - minC

        guard delta > 0.00001 else {
            return (0.0, 0.0, l)
        }

        let s = l > 0.5 ? delta / (2.0 - maxC - minC) : delta / (maxC + minC)
        var h: Double
        if maxC == r {
            h = ((g - b) / delta).truncatingRemainder(dividingBy: 6.0)
        } else if maxC == g {
            h = ((b - r) / delta) + 2.0
        } else {
            h = ((r - g) / delta) + 4.0
        }
        h *= 60.0
        if h < 0 { h += 360.0 }
        return (h, min(max(s, 0.0), 1.0), min(max(l, 0.0), 1.0))
    }

    private static func hslToRGB(h: Double, s: Double, l: Double) -> (r: Double, g: Double, b: Double) {
        guard s > 0.00001 else {
            return (l, l, l)
        }
        let c = (1.0 - abs(2.0 * l - 1.0)) * s
        let hPrime = h / 60.0
        let x = c * (1.0 - abs(hPrime.truncatingRemainder(dividingBy: 2.0) - 1.0))

        let (r1, g1, b1): (Double, Double, Double)
        switch hPrime {
        case 0..<1: (r1, g1, b1) = (c, x, 0)
        case 1..<2: (r1, g1, b1) = (x, c, 0)
        case 2..<3: (r1, g1, b1) = (0, c, x)
        case 3..<4: (r1, g1, b1) = (0, x, c)
        case 4..<5: (r1, g1, b1) = (x, 0, c)
        default:    (r1, g1, b1) = (c, 0, x)
        }
        let m = l - c * 0.5
        return (
            min(max(r1 + m, 0.0), 1.0),
            min(max(g1 + m, 0.0), 1.0),
            min(max(b1 + m, 0.0), 1.0)
        )
    }
}
