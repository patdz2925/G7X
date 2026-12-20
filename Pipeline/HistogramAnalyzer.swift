import CoreGraphics
import Foundation

/// 64-bin normalized RGB and Rec.709 luminance histogram data for the live camera HUD.
struct HistogramData: Equatable, Sendable {
    let red: [Double]
    let green: [Double]
    let blue: [Double]
    let luminance: [Double]

    static let empty = HistogramData(
        red: Array(repeating: 0, count: 64),
        green: Array(repeating: 0, count: 64),
        blue: Array(repeating: 0, count: 64),
        luminance: Array(repeating: 0, count: 64)
    )
}

enum HistogramAnalyzer {
    static let binCount = 64

    /// Computes normalized 64-bin RGB + Luma curves by downsampling the rendered preview CGImage into a 160×120 buffer.
    static func compute(from cgImage: CGImage) -> HistogramData {
        let sampleW = 160
        let sampleH = 120
        let bytesPerRow = sampleW * 4
        var pixels = [UInt8](repeating: 0, count: sampleH * bytesPerRow)

        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(
                  data: &pixels,
                  width: sampleW,
                  height: sampleH,
                  bitsPerComponent: 8,
                  bytesPerRow: bytesPerRow,
                  space: colorSpace,
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              )
        else {
            return .empty
        }

        ctx.interpolationQuality = .low
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: sampleW, height: sampleH))

        var rBins = [Int](repeating: 0, count: binCount)
        var gBins = [Int](repeating: 0, count: binCount)
        var bBins = [Int](repeating: 0, count: binCount)
        var lBins = [Int](repeating: 0, count: binCount)

        let totalPixels = sampleW * sampleH
        for i in 0..<totalPixels {
            let base = i * 4
            let r = Int(pixels[base])
            let g = Int(pixels[base + 1])
            let b = Int(pixels[base + 2])
            let luma = min(255, (54 * r + 183 * g + 19 * b) >> 8)

            rBins[(r * (binCount - 1)) / 255] += 1
            gBins[(g * (binCount - 1)) / 255] += 1
            bBins[(b * (binCount - 1)) / 255] += 1
            lBins[(luma * (binCount - 1)) / 255] += 1
        }

        // Normalize against 98th-percentile peak so extreme specular spikes don't flatten the curve
        let combined = (rBins + gBins + bBins + lBins).sorted()
        let refIndex = min(combined.count - 1, Int(Double(combined.count) * 0.98))
        let peak = Double(max(1, combined[max(0, refIndex)]))

        return HistogramData(
            red: rBins.map { min(1.0, Double($0) / peak) },
            green: gBins.map { min(1.0, Double($0) / peak) },
            blue: bBins.map { min(1.0, Double($0) / peak) },
            luminance: lBins.map { min(1.0, Double($0) / peak) }
        )
    }

    /// Analyzes tonal distribution and color cast of an unedited preview image to produce editable Auto-Enhance sliders.
    static func autoEnhanceParameters(
        for sourceImage: CGImage,
        preserving current: EditParameters,
        exif: ExifMetadata
    ) -> EditParameters {
        let sampleW = 128
        let sampleH = 96
        var pixels = [UInt8](repeating: 0, count: sampleW * sampleH * 4)

        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(
                  data: &pixels,
                  width: sampleW,
                  height: sampleH,
                  bitsPerComponent: 8,
                  bytesPerRow: sampleW * 4,
                  space: colorSpace,
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              )
        else {
            return current
        }

        ctx.draw(sourceImage, in: CGRect(x: 0, y: 0, width: sampleW, height: sampleH))

        let count = sampleW * sampleH
        var lumas = [Double]()
        lumas.reserveCapacity(count)

        var sumR = 0.0
        var sumG = 0.0
        var sumB = 0.0
        var sumSat = 0.0

        for i in 0..<count {
            let idx = i * 4
            let r = Double(pixels[idx]) / 255.0
            let g = Double(pixels[idx + 1]) / 255.0
            let b = Double(pixels[idx + 2]) / 255.0
            let y = 0.2126 * r + 0.7152 * g + 0.0722 * b
            lumas.append(y)
            sumR += r
            sumG += g
            sumB += b
            let maxC = max(r, max(g, b))
            let minC = min(r, min(g, b))
            sumSat += (maxC > 0.01) ? ((maxC - minC) / maxC) : 0
        }

        lumas.sort()
        let p05 = lumas[Int(Double(count - 1) * 0.05)]
        let p50 = lumas[Int(Double(count - 1) * 0.50)]
        let p95 = lumas[Int(Double(count - 1) * 0.95)]
        let meanSat = sumSat / Double(count)
        let meanR = sumR / Double(count)
        let meanB = sumB / Double(count)

        var out = EditParameters.neutral
        // Preserve geometry edits
        out.cropAspect = current.cropAspect
        out.cropTranspose = current.cropTranspose
        out.cropRect = current.cropRect
        out.quarterTurns = current.quarterTurns
        out.straightenDegrees = current.straightenDegrees
        out.flipHorizontal = current.flipHorizontal
        out.flipVertical = current.flipVertical

        // Target midtone luminance ~0.48
        let exposureDelta = (0.48 - p50) * 1.65
        out.exposure = (min(max(exposureDelta, -1.1), 1.2) * 100).rounded() / 100.0

        // Expand dynamic range if flat, or tame harsh contrast
        let dynamicSpan = p95 - p05
        if dynamicSpan < 0.62 {
            out.contrast = min(28, ((0.68 - dynamicSpan) * 75).rounded())
        } else if dynamicSpan > 0.86 {
            out.contrast = -8
        } else {
            out.contrast = 10
        }

        // Recover bright clipped highlights and lift dark shadows
        out.highlights = p95 > 0.84 ? -min(42, ((p95 - 0.78) * 190).rounded()) : -12
        out.shadows = p05 < 0.14 ? min(44, ((0.18 - p05) * 210).rounded()) : 14
        out.whites = p95 < 0.82 ? min(22, ((0.88 - p95) * 90).rounded()) : 6
        out.blacks = p05 > 0.12 ? -min(18, ((p05 - 0.08) * 110).rounded()) : -6

        // Subtle gray-world white balance nudge
        let rbDiff = meanB - meanR
        out.temperature = min(max((rbDiff * 42).rounded(), -16), 18)
        out.vibrance = meanSat < 0.35 ? 24 : 14
        out.saturation = meanSat < 0.25 ? 6 : 2
        out.clarity = 10
        out.sharpness = 18

        // Respect high-ISO Canon G7X shots automatically during Auto-Enhance
        if let iso = exif.iso, iso >= 1600 {
            out.luminanceNoiseReduction = iso >= 3200 ? 62 : 46
            out.colorNoiseReduction = iso >= 3200 ? 72 : 56
        } else if let iso = exif.iso, iso >= 800 {
            out.luminanceNoiseReduction = 22
            out.colorNoiseReduction = 30
        }

        return out.clamped()
    }
}
