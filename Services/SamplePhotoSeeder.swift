import CoreGraphics
import Foundation
import ImageIO
import SwiftData
import UIKit
import UniformTypeIdentifiers

/// Generates realistic Canon PowerShot G7 X Mark III sample shots with embedded EXIF metadata
/// for UI testing, simulator screenshots (`-loadSampleData`), or 1-tap demo exploration.
enum SamplePhotoSeeder {
    private struct SampleSpec {
        let filename: String
        let iso: Int
        let shutter: Double
        let aperture: Double
        let focalMM: Double
        let equivMM: Int
        let dateString: String
        let presetToApply: EditParameters
        let drawScene: (CGContext, CGSize) -> Void
    }

    @MainActor
    static func seedSamplePhotosIfEmpty(in context: ModelContext) {
        let descriptor = FetchDescriptor<PhotoRecord>()
        let existingCount = (try? context.fetchCount(descriptor)) ?? 0
        guard existingCount == 0 else { return }
        seedSamplePhotos(in: context)
    }

    @MainActor
    static func seedSamplePhotos(in context: ModelContext) {
        let specs = buildSpecs()
        let stagingDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("G7XSampleSeed", isDirectory: true)
        try? FileManager.default.createDirectory(at: stagingDir, withIntermediateDirectories: true)

        for (idx, spec) in specs.enumerated() {
            let tempURL = stagingDir.appendingPathComponent(spec.filename)
            guard writeSampleJPEG(spec: spec, to: tempURL) else { continue }
            guard let stored = try? PhotoStorageService.storeImportedFile(
                from: tempURL,
                preferredFilename: spec.filename,
                isSecurityScoped: false
            ) else {
                continue
            }

            var exif = stored.exif
            // Mark first shot as a 20.1MP CR3 RAW capture so RAW badges & Night Clean suggestions showcase cleanly
            if idx == 0 {
                exif.formatBadge = "CR3 RAW"
                exif.isRaw = true
                exif.pixelWidth = 5472
                exif.pixelHeight = 3648
                exif.fileSizeBytes = 24_850_432
            } else if idx == 1 {
                exif.formatBadge = "CR3 RAW"
                exif.isRaw = true
                exif.pixelWidth = 5472
                exif.pixelHeight = 3648
                exif.fileSizeBytes = 27_410_112
            }

            let initialParams = spec.presetToApply
            let thumb = PhotoStorageService.refreshThumbnail(
                storedRelativePath: stored.storedRelative,
                existingThumbRelative: stored.thumbRelative,
                isRaw: exif.isRaw,
                params: initialParams
            )

            let record = PhotoRecord(
                originalFilename: spec.filename,
                storedRelativePath: stored.storedRelative,
                thumbnailRelativePath: thumb ?? stored.thumbRelative,
                importedAt: Date().addingTimeInterval(Double(-idx * 3600)),
                updatedAt: Date().addingTimeInterval(Double(-idx * 1800)),
                isFavorite: idx == 0 || idx == 1,
                editParameters: initialParams,
                undoHistory: [.neutral, initialParams],
                exifMetadata: exif
            )
            context.insert(record)
        }

        // Also seed one custom user preset if none exists
        let presetDescriptor = FetchDescriptor<UserPresetRecord>()
        if ((try? context.fetchCount(presetDescriptor)) ?? 0) == 0 {
            var golden = PresetCatalog.builtInPresets[0].parameters
            golden.temperature = 16
            golden.vibrance = 28
            golden.highlightToneHue = 38
            golden.highlightToneStrength = 18
            let custom = UserPresetRecord(name: "Manila Golden Hour", parameters: golden)
            context.insert(custom)
        }

        try? context.save()
    }

    private static func writeSampleJPEG(spec: SampleSpec, to url: URL) -> Bool {
        let size = CGSize(width: 1500, height: 1000) // 3:2 native Canon G7 X 1.0-inch aspect ratio
        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(
                  data: nil,
                  width: Int(size.width),
                  height: Int(size.height),
                  bitsPerComponent: 8,
                  bytesPerRow: 0,
                  space: colorSpace,
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              )
        else {
            return false
        }

        // Flip coordinates so drawing routines use top-left (0,0)
        ctx.translateBy(x: 0, y: size.height)
        ctx.scaleBy(x: 1, y: -1)
        spec.drawScene(ctx, size)

        guard let cgImage = ctx.makeImage(),
              let dest = CGImageDestinationCreateWithURL(
                  url as CFURL,
                  UTType.jpeg.identifier as CFString,
                  1,
                  nil
              )
        else {
            return false
        }

        let props: [CFString: Any] = [
            kCGImageDestinationLossyCompressionQuality: 0.94,
            kCGImagePropertyTIFFDictionary: [
                kCGImagePropertyTIFFMake: "Canon",
                kCGImagePropertyTIFFModel: "Canon PowerShot G7 X Mark III",
                kCGImagePropertyTIFFDateTime: spec.dateString,
            ],
            kCGImagePropertyExifDictionary: [
                kCGImagePropertyExifLensModel: "8.8-36.8 mm f/1.8-2.8",
                kCGImagePropertyExifISOSpeedRatings: [spec.iso],
                kCGImagePropertyExifExposureTime: spec.shutter,
                kCGImagePropertyExifFNumber: spec.aperture,
                kCGImagePropertyExifFocalLength: spec.focalMM,
                kCGImagePropertyExifFocalLenIn35mmFilm: spec.equivMM,
                kCGImagePropertyExifDateTimeOriginal: spec.dateString,
            ],
        ]
        CGImageDestinationAddImage(dest, cgImage, props as CFDictionary)
        return CGImageDestinationFinalize(dest)
    }

    private static func buildSpecs() -> [SampleSpec] {
        let canonPunch = PresetCatalog.builtInPresets[0].parameters
        return [
            // 1. High-ISO Night Street CR3 (triggers Night Clean EXIF suggestion at ISO 3200!)
            SampleSpec(
                filename: "IMG_4821.CR3",
                iso: 3200,
                shutter: 1.0 / 60.0,
                aperture: 1.8,
                focalMM: 8.8,
                equivMM: 24,
                dateString: "2026:12:18 21:14:08",
                presetToApply: canonPunch,
                drawScene: drawNeonNightStreet
            ),
            // 2. Golden Hour Coastal Sunset CR3
            SampleSpec(
                filename: "IMG_4798.CR3",
                iso: 125,
                shutter: 1.0 / 500.0,
                aperture: 2.8,
                focalMM: 18.4,
                equivMM: 50,
                dateString: "2026:12:18 17:42:33",
                presetToApply: .neutral,
                drawScene: drawGoldenHarborSunset
            ),
            // 3. 100mm f/2.8 Telephoto Portrait
            SampleSpec(
                filename: "IMG_4762.JPG",
                iso: 200,
                shutter: 1.0 / 250.0,
                aperture: 2.8,
                focalMM: 36.8,
                equivMM: 100,
                dateString: "2026:12:17 16:20:19",
                presetToApply: PresetCatalog.builtInPresets[4].parameters,
                drawScene: drawBokehPortraitScene
            ),
            // 4. 24mm f/1.8 Wide Cafe Vlog Frame
            SampleSpec(
                filename: "IMG_4715.HEIC",
                iso: 400,
                shutter: 1.0 / 125.0,
                aperture: 1.8,
                focalMM: 8.8,
                equivMM: 24,
                dateString: "2026:12:16 10:15:44",
                presetToApply: PresetCatalog.builtInPresets[1].parameters,
                drawScene: drawDaylightMountainCoast
            ),
        ]
    }

    private static func drawGoldenHarborSunset(_ ctx: CGContext, _ size: CGSize) {
        let cs = CGColorSpace(name: CGColorSpace.sRGB)!
        let skyColors = [
            CGColor(srgbRed: 0.10, green: 0.16, blue: 0.36, alpha: 1),
            CGColor(srgbRed: 0.56, green: 0.24, blue: 0.38, alpha: 1),
            CGColor(srgbRed: 0.96, green: 0.52, blue: 0.20, alpha: 1),
            CGColor(srgbRed: 1.00, green: 0.80, blue: 0.38, alpha: 1),
        ] as CFArray
        if let grad = CGGradient(colorsSpace: cs, colors: skyColors, locations: [0.0, 0.35, 0.72, 1.0]) {
            ctx.drawLinearGradient(
                grad,
                start: .zero,
                end: CGPoint(x: 0, y: size.height * 0.62),
                options: [.drawsAfterEndLocation]
            )
        }

        // Glowing sun disc
        ctx.saveGState()
        let sunCenter = CGPoint(x: size.width * 0.62, y: size.height * 0.46)
        let sunColors = [
            CGColor(srgbRed: 1.0, green: 0.98, blue: 0.86, alpha: 1.0),
            CGColor(srgbRed: 1.0, green: 0.72, blue: 0.26, alpha: 0.45),
            CGColor(srgbRed: 1.0, green: 0.45, blue: 0.15, alpha: 0.0),
        ] as CFArray
        if let sunGrad = CGGradient(colorsSpace: cs, colors: sunColors, locations: [0.0, 0.35, 1.0]) {
            ctx.drawRadialGradient(
                sunGrad,
                startCenter: sunCenter,
                startRadius: 10,
                endCenter: sunCenter,
                endRadius: 240,
                options: []
            )
        }
        ctx.restoreGState()

        // Distant mountain ridge silhouette
        let ridge = CGMutablePath()
        ridge.move(to: CGPoint(x: 0, y: size.height * 0.62))
        ridge.addLine(to: CGPoint(x: size.width * 0.18, y: size.height * 0.49))
        ridge.addLine(to: CGPoint(x: size.width * 0.36, y: size.height * 0.55))
        ridge.addLine(to: CGPoint(x: size.width * 0.52, y: size.height * 0.58))
        ridge.addLine(to: CGPoint(x: size.width * 0.78, y: size.height * 0.51))
        ridge.addLine(to: CGPoint(x: size.width, y: size.height * 0.57))
        ridge.addLine(to: CGPoint(x: size.width, y: size.height * 0.63))
        ridge.closeSubpath()
        ctx.setFillColor(CGColor(srgbRed: 0.14, green: 0.11, blue: 0.20, alpha: 1.0))
        ctx.addPath(ridge)
        ctx.fillPath()

        // Water reflection gradient
        let seaColors = [
            CGColor(srgbRed: 0.85, green: 0.45, blue: 0.24, alpha: 1),
            CGColor(srgbRed: 0.22, green: 0.24, blue: 0.38, alpha: 1),
            CGColor(srgbRed: 0.06, green: 0.09, blue: 0.18, alpha: 1),
        ] as CFArray
        if let seaGrad = CGGradient(colorsSpace: cs, colors: seaColors, locations: [0.0, 0.45, 1.0]) {
            ctx.drawLinearGradient(
                seaGrad,
                start: CGPoint(x: 0, y: size.height * 0.62),
                end: CGPoint(x: 0, y: size.height),
                options: []
            )
        }

        // Shimmering water highlights
        for i in 0..<26 {
            let progress = CGFloat(i) / 26.0
            let y = size.height * (0.635 + progress * 0.33)
            let w = 170.0 * (1.0 - progress * 0.55) + CGFloat((i * 37) % 45)
            let x = sunCenter.x - w * 0.5 + CGFloat(((i * 53) % 40) - 20)
            ctx.setFillColor(CGColor(srgbRed: 1.0, green: 0.84, blue: 0.48, alpha: 0.55 * (1.0 - progress * 0.6)))
            ctx.fill(CGRect(x: x, y: y, width: w, height: 3.5 + progress * 3.0))
        }
    }

    private static func drawNeonNightStreet(_ ctx: CGContext, _ size: CGSize) {
        let cs = CGColorSpace(name: CGColorSpace.sRGB)!
        let bgColors = [
            CGColor(srgbRed: 0.03, green: 0.05, blue: 0.11, alpha: 1),
            CGColor(srgbRed: 0.07, green: 0.09, blue: 0.18, alpha: 1),
            CGColor(srgbRed: 0.05, green: 0.05, blue: 0.09, alpha: 1),
        ] as CFArray
        if let grad = CGGradient(colorsSpace: cs, colors: bgColors, locations: [0, 0.55, 1]) {
            ctx.drawLinearGradient(grad, start: .zero, end: CGPoint(x: 0, y: size.height), options: [])
        }

        // Urban building silhouettes
        let buildings: [(CGFloat, CGFloat, CGFloat)] = [
            (0.0, 0.22, 0.14), (0.13, 0.12, 0.15), (0.27, 0.26, 0.12),
            (0.62, 0.18, 0.14), (0.75, 0.09, 0.14), (0.88, 0.20, 0.14),
        ]
        for (bx, by, bw) in buildings {
            ctx.setFillColor(CGColor(srgbRed: 0.05, green: 0.06, blue: 0.10, alpha: 1))
            ctx.fill(CGRect(x: size.width * bx, y: size.height * by, width: size.width * bw, height: size.height * 0.62))
        }

        // f/1.8 1-inch sensor bokeh orbs (cyan, magenta, crimson, warm sodium)
        let orbs: [(CGFloat, CGFloat, CGFloat, (CGFloat, CGFloat, CGFloat), CGFloat)] = [
            (0.22, 0.42, 85, (0.98, 0.22, 0.36), 0.55),
            (0.31, 0.48, 62, (1.00, 0.68, 0.18), 0.62),
            (0.46, 0.52, 48, (0.18, 0.82, 0.96), 0.58),
            (0.55, 0.49, 54, (0.95, 0.32, 0.75), 0.50),
            (0.69, 0.41, 92, (0.16, 0.76, 0.95), 0.56),
            (0.78, 0.46, 70, (1.00, 0.50, 0.16), 0.60),
            (0.40, 0.44, 38, (1.00, 0.92, 0.62), 0.70),
            (0.61, 0.45, 42, (0.25, 0.95, 0.68), 0.48),
        ]

        for (ox, oy, radius, rgb, alpha) in orbs {
            let center = CGPoint(x: size.width * ox, y: size.height * oy)
            let colors = [
                CGColor(srgbRed: rgb.0, green: rgb.1, blue: rgb.2, alpha: alpha),
                CGColor(srgbRed: rgb.0, green: rgb.1, blue: rgb.2, alpha: alpha * 0.65),
                CGColor(srgbRed: rgb.0, green: rgb.1, blue: rgb.2, alpha: 0.0),
            ] as CFArray
            if let g = CGGradient(colorsSpace: cs, colors: colors, locations: [0, 0.72, 1.0]) {
                ctx.drawRadialGradient(g, startCenter: center, startRadius: 2, endCenter: center, endRadius: radius, options: [])
            }
            // Wet asphalt reflection streak below horizon
            let reflY = size.height * 0.68
            let reflColors = [
                CGColor(srgbRed: rgb.0, green: rgb.1, blue: rgb.2, alpha: alpha * 0.45),
                CGColor(srgbRed: rgb.0, green: rgb.1, blue: rgb.2, alpha: 0.0),
            ] as CFArray
            if let rg = CGGradient(colorsSpace: cs, colors: reflColors, locations: [0, 1]) {
                ctx.saveGState()
                ctx.addRect(CGRect(x: center.x - radius * 0.65, y: reflY, width: radius * 1.3, height: size.height - reflY))
                ctx.clip()
                ctx.drawLinearGradient(rg, start: CGPoint(x: center.x, y: reflY), end: CGPoint(x: center.x, y: size.height), options: [])
                ctx.restoreGState()
            }
        }
    }

    private static func drawBokehPortraitScene(_ ctx: CGContext, _ size: CGSize) {
        let cs = CGColorSpace(name: CGColorSpace.sRGB)!
        let bg = [
            CGColor(srgbRed: 0.16, green: 0.24, blue: 0.20, alpha: 1),
            CGColor(srgbRed: 0.34, green: 0.28, blue: 0.22, alpha: 1),
            CGColor(srgbRed: 0.18, green: 0.14, blue: 0.14, alpha: 1),
        ] as CFArray
        if let g = CGGradient(colorsSpace: cs, colors: bg, locations: [0, 0.55, 1]) {
            ctx.drawLinearGradient(g, start: .zero, end: CGPoint(x: size.width, y: size.height), options: [])
        }

        // Creamy golden foliage bokeh circles behind subject
        for i in 0..<14 {
            let cx = size.width * (0.10 + CGFloat((i * 73) % 82) / 100.0)
            let cy = size.height * (0.12 + CGFloat((i * 41) % 64) / 100.0)
            let r = CGFloat(45 + (i * 19) % 65)
            ctx.setFillColor(CGColor(srgbRed: 0.98, green: 0.80, blue: 0.46, alpha: 0.18))
            ctx.fillEllipse(in: CGRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2))
        }

        // Warm lit subject bust silhouette & skin-tone study sphere for testing Portrait Glow skin HSL
        let cx = size.width * 0.5
        ctx.setFillColor(CGColor(srgbRed: 0.15, green: 0.17, blue: 0.22, alpha: 1.0))
        ctx.fillEllipse(in: CGRect(x: cx - 260, y: size.height * 0.58, width: 520, height: 520))

        let headCenter = CGPoint(x: cx, y: size.height * 0.40)
        let skinColors = [
            CGColor(srgbRed: 0.95, green: 0.76, blue: 0.64, alpha: 1.0),
            CGColor(srgbRed: 0.82, green: 0.57, blue: 0.45, alpha: 1.0),
            CGColor(srgbRed: 0.52, green: 0.33, blue: 0.26, alpha: 1.0),
        ] as CFArray
        ctx.saveGState()
        ctx.addEllipse(in: CGRect(x: headCenter.x - 135, y: headCenter.y - 155, width: 270, height: 310))
        ctx.clip()
        if let sg = CGGradient(colorsSpace: cs, colors: skinColors, locations: [0, 0.58, 1]) {
            ctx.drawRadialGradient(
                sg,
                startCenter: CGPoint(x: headCenter.x - 40, y: headCenter.y - 45),
                startRadius: 15,
                endCenter: headCenter,
                endRadius: 185,
                options: [.drawsAfterEndLocation]
            )
        }
        ctx.restoreGState()
    }

    private static func drawDaylightMountainCoast(_ ctx: CGContext, _ size: CGSize) {
        let cs = CGColorSpace(name: CGColorSpace.sRGB)!
        let sky = [
            CGColor(srgbRed: 0.12, green: 0.44, blue: 0.84, alpha: 1),
            CGColor(srgbRed: 0.38, green: 0.72, blue: 0.95, alpha: 1),
            CGColor(srgbRed: 0.78, green: 0.91, blue: 0.98, alpha: 1),
        ] as CFArray
        if let g = CGGradient(colorsSpace: cs, colors: sky, locations: [0, 0.6, 1]) {
            ctx.drawLinearGradient(g, start: .zero, end: CGPoint(x: 0, y: size.height * 0.55), options: [])
        }

        // Lush emerald hills & turquoise cove (tests Aqua/Blue/Green HSL channels)
        let hill = CGMutablePath()
        hill.move(to: CGPoint(x: 0, y: size.height * 0.58))
        hill.addQuadCurve(
            to: CGPoint(x: size.width * 0.58, y: size.height * 0.54),
            control: CGPoint(x: size.width * 0.26, y: size.height * 0.34)
        )
        hill.addQuadCurve(
            to: CGPoint(x: size.width, y: size.height * 0.50),
            control: CGPoint(x: size.width * 0.82, y: size.height * 0.38)
        )
        hill.addLine(to: CGPoint(x: size.width, y: size.height))
        hill.addLine(to: CGPoint(x: 0, y: size.height))
        hill.closeSubpath()
        ctx.setFillColor(CGColor(srgbRed: 0.16, green: 0.54, blue: 0.32, alpha: 1))
        ctx.addPath(hill)
        ctx.fillPath()

        let cove = [
            CGColor(srgbRed: 0.08, green: 0.68, blue: 0.74, alpha: 1),
            CGColor(srgbRed: 0.07, green: 0.38, blue: 0.64, alpha: 1),
        ] as CFArray
        ctx.saveGState()
        ctx.addRect(CGRect(x: 0, y: size.height * 0.62, width: size.width, height: size.height * 0.38))
        ctx.clip()
        if let cg = CGGradient(colorsSpace: cs, colors: cove, locations: [0, 1]) {
            ctx.drawLinearGradient(
                cg,
                start: CGPoint(x: 0, y: size.height * 0.62),
                end: CGPoint(x: size.width, y: size.height),
                options: []
            )
        }
        ctx.restoreGState()
    }
}
