import CoreGraphics
import CoreImage
import ImageIO
import Metal
import UIKit

/// GPU-accelerated non-destructive Core Image pipeline backed by Metal.
///
/// Filter Chain Order:
///   0. Source Decode: `CIRAWFilter` for Canon CR3 RAW (with lens correction & sensor NR) or ImageIO for JPEG/HEIC/PNG.
///   1. Exposure & White Balance: `CIExposureAdjust` (EV stops) -> `CITemperatureAndTint` (Kelvin & green/magenta tint).
///   2. Tonal Range: `CIHighlightShadowAdjust` (highlights/shadows) -> `CIToneCurve` (5-point whites, blacks & matte fade)
///      -> `CIColorControls` (contrast & global saturation).
///   3. Vibrance: `CIVibrance` (adaptive skin-safe saturation boost).
///   4. 8-Channel HSL: `CIColorCubeWithColorSpace` (32³ 3D LUT covering Red, Orange, Yellow, Green, Aqua, Blue, Purple, Magenta).
///   5. Split-Toning: Luminance-masked `CISoftLightBlendMode` passes tinting highlights and shadows independently.
///   6. Detail & Texture: Chroma noise reduction (`CIColorBlendMode` Gaussian pass), luminance `CINoiseReduction`,
///      local-contrast Clarity (`CIUnsharpMask` / soft-light diffusion), `CISharpenLuminance`, and organic film Grain.
///   7. Vignette: `CIVignette` edge falloff.
///   8. Geometry: 90° quarter-turns, horizontal/vertical mirror flips, inscribed-zoom Straighten rotation, and aspect Crop.
final class CoreImagePipeline: @unchecked Sendable {
    static let shared = CoreImagePipeline()

    let metalDevice: MTLDevice?
    /// Interactive preview context using extended linear working space and Display P3 output.
    let previewContext: CIContext
    /// Export context with `cacheIntermediates: false` so 20.1MP (5472×3648) CR3 renders tile cleanly without memory spikes.
    let exportContext: CIContext

    private let workingSpace: CGColorSpace
    private let outputSpace: CGColorSpace

    private init() {
        let device = MTLCreateSystemDefaultDevice()
        self.metalDevice = device
        let linear = CGColorSpace(name: CGColorSpace.extendedLinearSRGB) ?? CGColorSpaceCreateDeviceRGB()
        let p3 = CGColorSpace(name: CGColorSpace.displayP3) ?? CGColorSpaceCreateDeviceRGB()
        self.workingSpace = linear
        self.outputSpace = p3

        let previewOpts: [CIContextOption: Any] = [
            .workingColorSpace: linear,
            .outputColorSpace: p3,
            .useSoftwareRenderer: false,
        ]
        let exportOpts: [CIContextOption: Any] = [
            .workingColorSpace: linear,
            .outputColorSpace: p3,
            .cacheIntermediates: false,
            .highQualityDownsample: true,
        ]

        if let device {
            self.previewContext = CIContext(mtlDevice: device, options: previewOpts)
            self.exportContext = CIContext(mtlDevice: device, options: exportOpts)
        } else {
            self.previewContext = CIContext(options: previewOpts)
            self.exportContext = CIContext(options: exportOpts)
        }
    }

    // MARK: - Stage 0: Source Decode (CR3 RAW via CIRAWFilter + Downscaled Preview Support)

    /// Decodes a downscaled preview `CIImage` (capped at `maxDimension`, default 1600px) so interactive editing runs at 60fps.
    func loadPreviewCIImage(from fileURL: URL, isRaw: Bool, params: EditParameters, maxDimension: CGFloat = 1600) -> CIImage? {
        if isRaw, let rawFilter = CIRAWFilter(imageURL: fileURL) {
            let native = rawFilter.nativeSize
            let longest = max(native.width, native.height)
            if longest > 0 {
                let scale = min(1.0, max(0.15, maxDimension / longest))
                rawFilter.scaleFactor = Float(scale)
            } else {
                rawFilter.scaleFactor = 0.35
            }
            configureRawFilter(rawFilter, with: params)
            if let rawOutput = rawFilter.outputImage {
                return normalizeOrigin(rawOutput)
            }
        }

        // Fast ImageIO downsampled thumbnail decode for JPEG / HEIC / PNG (or fallback if CIRAWFilter unavailable)
        let thumbOptions: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: Int(maxDimension),
        ]
        if let source = CGImageSourceCreateWithURL(fileURL as CFURL, nil),
           let cgThumb = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbOptions as CFDictionary) {
            return CIImage(cgImage: cgThumb)
        }

        if let ci = CIImage(contentsOf: fileURL, options: [.applyOrientationProperty: true]) {
            let extent = ci.extent
            let longest = max(extent.width, extent.height)
            if longest > maxDimension, longest > 0 {
                let s = maxDimension / longest
                return normalizeOrigin(ci.transformed(by: CGAffineTransform(scaleX: s, y: s)))
            }
            return normalizeOrigin(ci)
        }
        return nil
    }

    /// Decodes the full-resolution source `CIImage` (e.g. 5472×3648 20.1MP Canon G7 X Mark III CR3/JPEG) for final export.
    func loadFullResolutionCIImage(from fileURL: URL, isRaw: Bool, params: EditParameters) -> CIImage? {
        if isRaw, let rawFilter = CIRAWFilter(imageURL: fileURL) {
            rawFilter.scaleFactor = 1.0
            configureRawFilter(rawFilter, with: params)
            if let rawOutput = rawFilter.outputImage {
                return normalizeOrigin(rawOutput)
            }
        }
        if let ci = CIImage(contentsOf: fileURL, options: [.applyOrientationProperty: true]) {
            return normalizeOrigin(ci)
        }
        return nil
    }

    private func configureRawFilter(_ rawFilter: CIRAWFilter, with params: EditParameters) {
        if rawFilter.isLensCorrectionSupported {
            rawFilter.isLensCorrectionEnabled = true
        }
        if rawFilter.isLuminanceNoiseReductionSupported {
            rawFilter.luminanceNoiseReductionAmount = Float(min(1.0, max(0.0, params.luminanceNoiseReduction / 100.0)))
        }
        if rawFilter.isColorNoiseReductionSupported {
            rawFilter.colorNoiseReductionAmount = Float(min(1.0, max(0.0, params.colorNoiseReduction / 100.0)))
        }
        if rawFilter.isSharpnessSupported {
            rawFilter.sharpnessAmount = Float(min(1.0, max(0.0, params.sharpness / 100.0)))
        }
    }

    // MARK: - Complete Non-Destructive Filter Graph

    func applyEdits(
        _ params: EditParameters,
        to inputImage: CIImage,
        isRawSource: Bool = false
    ) -> CIImage {
        var current = normalizeOrigin(inputImage)
        let refDimension = max(current.extent.width, current.extent.height)
        // Normalize kernel radii relative to a 1600px preview baseline so preview and 20.1MP export match visually
        let radiusScale = max(0.5, refDimension / 1600.0)

        // Stage 1A: Exposure (in photographic EV stops)
        if abs(params.exposure) > 0.005,
           let filter = CIFilter(name: "CIExposureAdjust") {
            filter.setValue(current, forKey: kCIInputImageKey)
            filter.setValue(params.exposure, forKey: kCIInputEVKey)
            if let out = filter.outputImage { current = out }
        }

        // Stage 1B: White Balance Temperature & Tint
        // Shifting inputNeutral higher in Kelvin warms the image toward amber; negative tint shifts green, positive magenta.
        if abs(params.temperature) > 0.05 || abs(params.tint) > 0.05,
           let filter = CIFilter(name: "CITemperatureAndTint") {
            filter.setValue(current, forKey: kCIInputImageKey)
            let sourceKelvin = 6500.0 + params.temperature * 28.0
            let sourceTint = -params.tint * 0.85
            filter.setValue(CIVector(x: sourceKelvin, y: sourceTint), forKey: "inputNeutral")
            filter.setValue(CIVector(x: 6500.0, y: 0.0), forKey: "inputTargetNeutral")
            if let out = filter.outputImage { current = out }
        }

        // Stage 2A: Highlight recovery & Shadow lift
        if abs(params.highlights) > 0.05 || abs(params.shadows) > 0.05,
           let filter = CIFilter(name: "CIHighlightShadowAdjust") {
            filter.setValue(current, forKey: kCIInputImageKey)
            let highlightVal = 1.0 + (params.highlights / 100.0) * 0.75
            let shadowVal = params.shadows / 100.0
            filter.setValue(highlightVal, forKey: "inputHighlightAmount")
            filter.setValue(shadowVal, forKey: "inputShadowAmount")
            if let out = filter.outputImage { current = out }
        }

        // Stage 2B: 5-Point Spline Tone Curve for Whites, Blacks, and Matte Film Fade
        if abs(params.whites) > 0.05 || abs(params.blacks) > 0.05 || params.fade > 0.05,
           let filter = CIFilter(name: "CIToneCurve") {
            let fadeLift = (params.fade / 100.0) * 0.17
            let blackShift = (params.blacks / 100.0) * 0.09
            let whiteShift = (params.whites / 100.0) * 0.11

            let p0y = min(0.32, max(0.0, fadeLift + max(0.0, blackShift * 0.6)))
            let p1y = min(0.50, max(p0y + 0.04, 0.25 + blackShift + fadeLift * 0.42))
            let p2y = 0.50 + (whiteShift + blackShift) * 0.18 + fadeLift * 0.15
            let p3y = min(0.96, max(p2y + 0.05, 0.75 + whiteShift * 0.72))
            let p4y = min(1.0, max(0.84, 1.0 + whiteShift))

            filter.setValue(current, forKey: kCIInputImageKey)
            filter.setValue(CIVector(x: 0.00, y: p0y), forKey: "inputPoint0")
            filter.setValue(CIVector(x: 0.25, y: p1y), forKey: "inputPoint1")
            filter.setValue(CIVector(x: 0.50, y: p2y), forKey: "inputPoint2")
            filter.setValue(CIVector(x: 0.75, y: p3y), forKey: "inputPoint3")
            filter.setValue(CIVector(x: 1.00, y: p4y), forKey: "inputPoint4")
            if let out = filter.outputImage { current = out }
        }

        // Stage 2C: Global Contrast & Saturation
        if abs(params.contrast) > 0.05 || abs(params.saturation) > 0.05,
           let filter = CIFilter(name: "CIColorControls") {
            filter.setValue(current, forKey: kCIInputImageKey)
            let contrastFactor = params.contrast >= 0
                ? 1.0 + (params.contrast / 100.0) * 0.46
                : 1.0 + (params.contrast / 100.0) * 0.34
            let saturationFactor = max(0.0, 1.0 + (params.saturation / 100.0))
            filter.setValue(contrastFactor, forKey: kCIInputContrastKey)
            filter.setValue(saturationFactor, forKey: kCIInputSaturationKey)
            filter.setValue(0.0, forKey: kCIInputBrightnessKey)
            if let out = filter.outputImage { current = out }
        }

        // Stage 3: Vibrance (boosts muted colors while protecting skin saturation)
        if abs(params.vibrance) > 0.05,
           let filter = CIFilter(name: "CIVibrance") {
            filter.setValue(current, forKey: kCIInputImageKey)
            filter.setValue(params.vibrance / 100.0, forKey: "inputAmount")
            if let out = filter.outputImage { current = out }
        }

        // Stage 4: 8-Channel Per-Color HSL via 32×32×32 GPU Color Cube LUT
        if params.hasHSLModifications,
           let srgb = CGColorSpace(name: CGColorSpace.sRGB),
           let filter = CIFilter(name: "CIColorCubeWithColorSpace") {
            let cubeData = HSLColorCubeGenerator.shared.cubeData(for: params)
            filter.setValue(current, forKey: kCIInputImageKey)
            filter.setValue(HSLColorCubeGenerator.cubeDimension, forKey: "inputCubeDimension")
            filter.setValue(cubeData, forKey: "inputCubeData")
            filter.setValue(srgb, forKey: "inputColorSpace")
            if let out = filter.outputImage { current = out }
        }

        // Stage 5: Split-Toning for Highlights and Shadows via luminance-masked Soft-Light passes
        if params.highlightToneStrength > 0.2 {
            current = applySplitTone(
                to: current,
                hueDegrees: params.highlightToneHue,
                strength: params.highlightToneStrength / 100.0,
                isHighlight: true
            )
        }
        if params.shadowToneStrength > 0.2 {
            current = applySplitTone(
                to: current,
                hueDegrees: params.shadowToneHue,
                strength: params.shadowToneStrength / 100.0,
                isHighlight: false
            )
        }

        // Stage 6A: Chroma & Luminance Noise Reduction (supplementing CIRAWFilter or cleaning JPEG/HEIC files)
        if !isRawSource && params.colorNoiseReduction > 0.5 {
            // Blurring a copy and blending via CIColorBlendMode smooths chroma blotches while keeping 100% sharp luminance
            let extent = current.extent
            let chromaRadius = (params.colorNoiseReduction / 100.0) * 2.6 * radiusScale
            if let blur = CIFilter(name: "CIGaussianBlur"),
               let colorBlend = CIFilter(name: "CIColorBlendMode") {
                blur.setValue(current.clampedToExtent(), forKey: kCIInputImageKey)
                blur.setValue(chromaRadius, forKey: kCIInputRadiusKey)
                if let blurred = blur.outputImage?.cropped(to: extent) {
                    colorBlend.setValue(blurred, forKey: kCIInputImageKey)
                    colorBlend.setValue(current, forKey: kCIInputBackgroundImageKey)
                    if let out = colorBlend.outputImage?.cropped(to: extent) {
                        current = out
                    }
                }
            }
        }

        if params.luminanceNoiseReduction > 0.5,
           let filter = CIFilter(name: "CINoiseReduction") {
            // Apply lighter pass on RAW since CIRAWFilter already denoised at demosaic stage
            let multiplier = isRawSource ? 0.025 : 0.055
            let noiseLevel = (params.luminanceNoiseReduction / 100.0) * multiplier
            let sharpKeep = 0.40 + (params.sharpness / 100.0) * 0.45
            filter.setValue(current, forKey: kCIInputImageKey)
            filter.setValue(noiseLevel, forKey: "inputNoiseLevel")
            filter.setValue(sharpKeep, forKey: kCIInputSharpnessKey)
            if let out = filter.outputImage?.cropped(to: current.extent) {
                current = out
            }
        }

        // Stage 6B: Clarity (midtone local contrast via wide-radius unsharp mask or soft diffusion when negative)
        if params.clarity > 0.5,
           let filter = CIFilter(name: "CIUnsharpMask") {
            filter.setValue(current, forKey: kCIInputImageKey)
            filter.setValue(18.0 * radiusScale, forKey: kCIInputRadiusKey)
            filter.setValue((params.clarity / 100.0) * 0.75, forKey: kCIInputIntensityKey)
            if let out = filter.outputImage?.cropped(to: current.extent) {
                current = out
            }
        } else if params.clarity < -0.5 {
            let extent = current.extent
            let amount = min(0.45, abs(params.clarity) / 180.0)
            if let blur = CIFilter(name: "CIGaussianBlur"),
               let dissolve = CIFilter(name: "CIDissolveTransition") {
                blur.setValue(current.clampedToExtent(), forKey: kCIInputImageKey)
                blur.setValue(10.0 * radiusScale, forKey: kCIInputRadiusKey)
                if let softened = blur.outputImage?.cropped(to: extent) {
                    dissolve.setValue(current, forKey: kCIInputImageKey)
                    dissolve.setValue(softened, forKey: kCIInputTargetImageKey)
                    dissolve.setValue(amount, forKey: kCIInputTimeKey)
                    if let out = dissolve.outputImage?.cropped(to: extent) {
                        current = out
                    }
                }
            }
        }

        // Stage 6C: Luminance Sharpening
        if params.sharpness > 0.5,
           let filter = CIFilter(name: "CISharpenLuminance") {
            let amount = (params.sharpness / 100.0) * (isRawSource ? 0.65 : 0.95)
            filter.setValue(current, forKey: kCIInputImageKey)
            filter.setValue(amount, forKey: kCIInputSharpnessKey)
            filter.setValue(1.5 * radiusScale, forKey: kCIInputRadiusKey)
            if let out = filter.outputImage?.cropped(to: current.extent) {
                current = out
            }
        }

        // Stage 6D: Film Grain (monochrome silver-halide noise centered around 50% gray blended via Soft Light)
        if params.grain > 0.5 {
            current = applyFilmGrain(to: current, amount: params.grain / 100.0, radiusScale: radiusScale)
        }

        // Stage 7: Lens Vignette (negative slider darkens corners; positive brightens corners)
        if abs(params.vignette) > 0.5,
           let filter = CIFilter(name: "CIVignette") {
            filter.setValue(current, forKey: kCIInputImageKey)
            filter.setValue(-(params.vignette / 100.0) * 1.65, forKey: kCIInputIntensityKey)
            filter.setValue(1.35, forKey: kCIInputRadiusKey)
            if let out = filter.outputImage?.cropped(to: current.extent) {
                current = out
            }
        }

        // Stage 8: Geometry (Quarter-Turns, Flip, Inscribed-Zoom Straighten, and Normalized Crop)
        if params.hasGeometryModifications {
            current = applyGeometry(params, to: current)
        }

        return normalizeOrigin(current)
    }

    // MARK: - Render Helpers

    func renderPreviewCGImage(from ciImage: CIImage) -> CGImage? {
        previewContext.createCGImage(ciImage, from: ciImage.extent, format: .RGBA8, colorSpace: outputSpace)
    }

    func renderFullResolutionCGImage(from ciImage: CIImage) -> CGImage? {
        exportContext.createCGImage(ciImage, from: ciImage.extent, format: .RGBA8, colorSpace: outputSpace)
    }

    // MARK: - Sub-Pipeline Helpers

    private func applySplitTone(
        to image: CIImage,
        hueDegrees: Double,
        strength: Double,
        isHighlight: Bool
    ) -> CIImage {
        let extent = image.extent
        let uiColor = UIColor(
            hue: CGFloat(hueDegrees / 360.0),
            saturation: 0.72,
            brightness: isHighlight ? 0.68 : 0.42,
            alpha: 1.0
        )
        let toneSheet = CIImage(color: CIColor(color: uiColor)).cropped(to: extent)

        guard let softLight = CIFilter(name: "CISoftLightBlendMode"),
              let maskMatrix = CIFilter(name: "CIColorMatrix"),
              let blendMask = CIFilter(name: "CIBlendWithMask")
        else {
            return image
        }

        softLight.setValue(toneSheet, forKey: kCIInputImageKey)
        softLight.setValue(image, forKey: kCIInputBackgroundImageKey)
        guard let tinted = softLight.outputImage?.cropped(to: extent) else { return image }

        // Build luminance mask scaled by split-tone strength: Y for highlights, (1 - Y) for shadows
        let s = CGFloat(min(0.85, strength * 0.75))
        maskMatrix.setValue(image, forKey: kCIInputImageKey)
        if isHighlight {
            let rW = 0.2126 * s
            let gW = 0.7152 * s
            let bW = 0.0722 * s
            maskMatrix.setValue(CIVector(x: rW, y: gW, z: bW, w: 0), forKey: "inputRVector")
            maskMatrix.setValue(CIVector(x: rW, y: gW, z: bW, w: 0), forKey: "inputGVector")
            maskMatrix.setValue(CIVector(x: rW, y: gW, z: bW, w: 0), forKey: "inputBVector")
            maskMatrix.setValue(CIVector(x: 0, y: 0, z: 0, w: 1), forKey: "inputAVector")
            maskMatrix.setValue(CIVector(x: 0, y: 0, z: 0, w: 0), forKey: "inputBiasVector")
        } else {
            let rW = -0.2126 * s
            let gW = -0.7152 * s
            let bW = -0.0722 * s
            maskMatrix.setValue(CIVector(x: rW, y: gW, z: bW, w: 0), forKey: "inputRVector")
            maskMatrix.setValue(CIVector(x: rW, y: gW, z: bW, w: 0), forKey: "inputGVector")
            maskMatrix.setValue(CIVector(x: rW, y: gW, z: bW, w: 0), forKey: "inputBVector")
            maskMatrix.setValue(CIVector(x: 0, y: 0, z: 0, w: 1), forKey: "inputAVector")
            maskMatrix.setValue(CIVector(x: s, y: s, z: s, w: 0), forKey: "inputBiasVector")
        }

        guard let mask = maskMatrix.outputImage?.cropped(to: extent) else { return image }
        blendMask.setValue(tinted, forKey: kCIInputImageKey)
        blendMask.setValue(image, forKey: kCIInputBackgroundImageKey)
        blendMask.setValue(mask, forKey: kCIInputMaskImageKey)
        return blendMask.outputImage?.cropped(to: extent) ?? image
    }

    private func applyFilmGrain(to image: CIImage, amount: Double, radiusScale: CGFloat) -> CIImage {
        let extent = image.extent
        guard let random = CIFilter(name: "CIRandomGenerator")?.outputImage,
              let mono = CIFilter(name: "CIColorMatrix"),
              let blur = CIFilter(name: "CIGaussianBlur"),
              let softLight = CIFilter(name: "CISoftLightBlendMode")
        else {
            return image
        }

        // Convert RGB noise to centered monochrome deviation around 0.5 gray scaled by grain strength
        let amp = CGFloat(amount * 0.42)
        let bias = 0.5 - amp * 0.5
        let rW = 0.299 * amp
        let gW = 0.587 * amp
        let bW = 0.114 * amp

        mono.setValue(random.cropped(to: extent), forKey: kCIInputImageKey)
        mono.setValue(CIVector(x: rW, y: gW, z: bW, w: 0), forKey: "inputRVector")
        mono.setValue(CIVector(x: rW, y: gW, z: bW, w: 0), forKey: "inputGVector")
        mono.setValue(CIVector(x: rW, y: gW, z: bW, w: 0), forKey: "inputBVector")
        mono.setValue(CIVector(x: 0, y: 0, z: 0, w: 1), forKey: "inputAVector")
        mono.setValue(CIVector(x: bias, y: bias, z: bias, w: 0), forKey: "inputBiasVector")
        guard let monoGrain = mono.outputImage?.cropped(to: extent) else { return image }

        blur.setValue(monoGrain.clampedToExtent(), forKey: kCIInputImageKey)
        blur.setValue(0.62 * max(0.8, min(2.2, radiusScale)), forKey: kCIInputRadiusKey)
        guard let organicGrain = blur.outputImage?.cropped(to: extent) else { return image }

        softLight.setValue(organicGrain, forKey: kCIInputImageKey)
        softLight.setValue(image, forKey: kCIInputBackgroundImageKey)
        return softLight.outputImage?.cropped(to: extent) ?? image
    }

    private func applyGeometry(_ params: EditParameters, to image: CIImage) -> CIImage {
        var current = normalizeOrigin(image)

        // 1. Quarter-turn clockwise rotations
        let turns = ((params.quarterTurns % 4) + 4) % 4
        switch turns {
        case 1: current = normalizeOrigin(current.oriented(.right))
        case 2: current = normalizeOrigin(current.oriented(.down))
        case 3: current = normalizeOrigin(current.oriented(.left))
        default: break
        }

        // 2. Horizontal / Vertical Flips
        if params.flipHorizontal {
            current = normalizeOrigin(current.oriented(.upMirrored))
        }
        if params.flipVertical {
            current = normalizeOrigin(current.oriented(.downMirrored))
        }

        // 3. Straighten rotation with automatic inscribed-rectangle zoom (no empty corner triangles)
        if abs(params.straightenDegrees) > 0.01 {
            let w = current.extent.width
            let h = current.extent.height
            if w > 1 && h > 1 {
                let radians = CGFloat(-params.straightenDegrees * .pi / 180.0)
                let zoom = Self.inscribedZoomScale(width: w, height: h, angleRadians: abs(radians))
                let cx = w * 0.5
                let cy = h * 0.5

                var transform = CGAffineTransform.identity
                transform = transform.translatedBy(x: cx, y: cy)
                transform = transform.rotated(by: radians)
                transform = transform.scaledBy(x: zoom, y: zoom)
                transform = transform.translatedBy(x: -cx, y: -cy)

                let rotated = current.transformed(by: transform)
                current = normalizeOrigin(rotated.cropped(to: CGRect(x: 0, y: 0, width: w, height: h)))
            }
        }

        // 4. Normalized Crop (convert top-left UI coordinates to Core Image bottom-left coordinates)
        let crop = params.cropRect.clamped()
        if !crop.isFull {
            let w = current.extent.width
            let h = current.extent.height
            let cropW = max(2.0, CGFloat(crop.width) * w)
            let cropH = max(2.0, CGFloat(crop.height) * h)
            let cropX = CGFloat(crop.x) * w
            let cropY = CGFloat(1.0 - crop.y - crop.height) * h
            let rect = CGRect(x: cropX, y: cropY, width: cropW, height: cropH)
                .intersection(current.extent)
            if rect.width >= 2 && rect.height >= 2 {
                current = normalizeOrigin(current.cropped(to: rect))
            }
        }

        return current
    }

    /// Computes minimal scale factor so an axis-aligned W×H rectangle stays completely inside the rotated W×H image.
    static func inscribedZoomScale(width: CGFloat, height: CGFloat, angleRadians: CGFloat) -> CGFloat {
        guard width > 0, height > 0, angleRadians > 0.0001 else { return 1.0 }
        let sinA = abs(sin(angleRadians))
        let cosA = abs(cos(angleRadians))
        let ratio = width / height
        let invRatio = height / width
        let scaleW = cosA + sinA * invRatio
        let scaleH = cosA + sinA * ratio
        return max(scaleW, scaleH)
    }

    private func normalizeOrigin(_ image: CIImage) -> CIImage {
        let ext = image.extent
        guard !ext.isInfinite, (ext.origin.x != 0 || ext.origin.y != 0) else {
            return image
        }
        return image.transformed(by: CGAffineTransform(translationX: -ext.origin.x, y: -ext.origin.y))
    }
}
