import Foundation

/// Eight HSL color channels for targeted hue, saturation, and luminance grading.
enum HSLColorChannel: String, CaseIterable, Codable, Identifiable, Sendable {
    case red
    case orange
    case yellow
    case green
    case aqua
    case blue
    case purple
    case magenta

    var id: String { rawValue }

    var label: String {
        switch self {
        case .red: "Red"
        case .orange: "Orange"
        case .yellow: "Yellow"
        case .green: "Green"
        case .aqua: "Aqua"
        case .blue: "Blue"
        case .purple: "Purple"
        case .magenta: "Magenta"
        }
    }

    var shortLabel: String {
        switch self {
        case .red: "R"
        case .orange: "O"
        case .yellow: "Y"
        case .green: "G"
        case .aqua: "A"
        case .blue: "B"
        case .purple: "P"
        case .magenta: "M"
        }
    }

    /// Center hue angle in degrees [0, 360) in HSV/HSL space.
    var centerHueDegrees: Double {
        switch self {
        case .red: 0.0
        case .orange: 30.0
        case .yellow: 60.0
        case .green: 120.0
        case .aqua: 180.0
        case .blue: 230.0
        case .purple: 275.0
        case .magenta: 320.0
        }
    }
}

struct HSLAdjustment: Codable, Equatable, Hashable, Sendable {
    var hue: Double = 0.0        // -100 ... 100
    var saturation: Double = 0.0 // -100 ... 100
    var luminance: Double = 0.0  // -100 ... 100

    static let neutral = HSLAdjustment()

    var isNeutral: Bool {
        abs(hue) < 0.01 && abs(saturation) < 0.01 && abs(luminance) < 0.01
    }

    func interpolated(from base: HSLAdjustment, factor: Double) -> HSLAdjustment {
        HSLAdjustment(
            hue: base.hue + (hue - base.hue) * factor,
            saturation: base.saturation + (saturation - base.saturation) * factor,
            luminance: base.luminance + (luminance - base.luminance) * factor
        )
    }
}

enum CropAspectPreset: String, CaseIterable, Codable, Identifiable, Sendable {
    case free = "free"
    case square = "1:1"
    case fourFive = "4:5"
    case threeTwo = "3:2"
    case sixteenNine = "16:9"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .free: "Free"
        case .square: "1:1"
        case .fourFive: "4:5"
        case .threeTwo: "3:2"
        case .sixteenNine: "16:9"
        }
    }

    /// Width / height ratio in portrait-or-landscape orientation, or nil for freeform.
    var aspectRatio: Double? {
        switch self {
        case .free: nil
        case .square: 1.0
        case .fourFive: 4.0 / 5.0
        case .threeTwo: 3.0 / 2.0
        case .sixteenNine: 16.0 / 9.0
        }
    }
}

/// Normalized crop rectangle [0, 1] in post-rotation image space.
struct NormalizedCropRect: Codable, Equatable, Hashable, Sendable {
    var x: Double = 0.0
    var y: Double = 0.0
    var width: Double = 1.0
    var height: Double = 1.0

    static let full = NormalizedCropRect()

    var isFull: Bool {
        abs(x) < 0.001 && abs(y) < 0.001 && abs(width - 1.0) < 0.001 && abs(height - 1.0) < 0.001
    }

    func clamped() -> NormalizedCropRect {
        let w = min(max(width, 0.1), 1.0)
        let h = min(max(height, 0.1), 1.0)
        let cx = min(max(x, 0.0), 1.0 - w)
        let cy = min(max(y, 0.0), 1.0 - h)
        return NormalizedCropRect(x: cx, y: cy, width: w, height: h)
    }
}

/// Complete non-destructive edit parameter stack persisted in SwiftData.
struct EditParameters: Codable, Equatable, Hashable, Sendable {
    // MARK: - Light
    var exposure: Double = 0.0     // -3.0 ... 3.0 EV
    var contrast: Double = 0.0     // -100 ... 100
    var highlights: Double = 0.0   // -100 ... 100
    var shadows: Double = 0.0      // -100 ... 100
    var whites: Double = 0.0       // -100 ... 100
    var blacks: Double = 0.0       // -100 ... 100

    // MARK: - Color
    var temperature: Double = 0.0  // -100 ... 100 (cool <-> warm)
    var tint: Double = 0.0         // -100 ... 100 (green <-> magenta)
    var vibrance: Double = 0.0     // -100 ... 100
    var saturation: Double = 0.0   // -100 ... 100

    // 8-channel HSL stored by channel rawValue for stable JSON serialization
    var hslRed: HSLAdjustment = .neutral
    var hslOrange: HSLAdjustment = .neutral
    var hslYellow: HSLAdjustment = .neutral
    var hslGreen: HSLAdjustment = .neutral
    var hslAqua: HSLAdjustment = .neutral
    var hslBlue: HSLAdjustment = .neutral
    var hslPurple: HSLAdjustment = .neutral
    var hslMagenta: HSLAdjustment = .neutral

    // MARK: - Detail
    var sharpness: Double = 0.0                // 0 ... 100
    var clarity: Double = 0.0                  // -100 ... 100
    var luminanceNoiseReduction: Double = 0.0  // 0 ... 100
    var colorNoiseReduction: Double = 0.0      // 0 ... 100
    var grain: Double = 0.0                    // 0 ... 100

    // MARK: - Effects
    var vignette: Double = 0.0                 // -100 ... 100
    var fade: Double = 0.0                     // 0 ... 100
    var highlightToneHue: Double = 42.0        // 0 ... 360 degrees
    var highlightToneStrength: Double = 0.0    // 0 ... 100
    var shadowToneHue: Double = 215.0          // 0 ... 360 degrees
    var shadowToneStrength: Double = 0.0       // 0 ... 100

    // MARK: - Geometry
    var cropAspect: CropAspectPreset = .free
    var cropTranspose: Bool = false
    var cropRect: NormalizedCropRect = .full
    var quarterTurns: Int = 0                  // 0, 1, 2, 3 (90° CW increments)
    var straightenDegrees: Double = 0.0        // -45 ... 45
    var flipHorizontal: Bool = false
    var flipVertical: Bool = false

    // MARK: - Preset Metadata
    var activePresetID: String? = nil
    var activePresetStrength: Double = 100.0   // 0 ... 100

    static let neutral = EditParameters()

    func hsl(for channel: HSLColorChannel) -> HSLAdjustment {
        switch channel {
        case .red: hslRed
        case .orange: hslOrange
        case .yellow: hslYellow
        case .green: hslGreen
        case .aqua: hslAqua
        case .blue: hslBlue
        case .purple: hslPurple
        case .magenta: hslMagenta
        }
    }

    mutating func setHSL(_ value: HSLAdjustment, for channel: HSLColorChannel) {
        switch channel {
        case .red: hslRed = value
        case .orange: hslOrange = value
        case .yellow: hslYellow = value
        case .green: hslGreen = value
        case .aqua: hslAqua = value
        case .blue: hslBlue = value
        case .purple: hslPurple = value
        case .magenta: hslMagenta = value
        }
    }

    var hasHSLModifications: Bool {
        HSLColorChannel.allCases.contains { !hsl(for: $0).isNeutral }
    }

    var hasGeometryModifications: Bool {
        !cropRect.isFull ||
        (quarterTurns % 4) != 0 ||
        abs(straightenDegrees) > 0.01 ||
        flipHorizontal ||
        flipVertical
    }

    var isModified: Bool {
        var stripped = self
        stripped.activePresetID = nil
        stripped.activePresetStrength = 100.0
        stripped.highlightToneHue = EditParameters.neutral.highlightToneHue
        stripped.shadowToneHue = EditParameters.neutral.shadowToneHue
        stripped.cropAspect = .free
        stripped.cropTranspose = false
        return stripped != EditParameters.neutral || highlightToneStrength > 0.01 || shadowToneStrength > 0.01
    }

    /// Blends tone/color/detail/effects sliders between `base` and `target` by `strengthPercent` (0...100),
    /// preserving existing crop and orientation geometry.
    static func blended(
        from base: EditParameters = .neutral,
        toward target: EditParameters,
        strengthPercent: Double,
        preservingGeometryFrom geometrySource: EditParameters? = nil
    ) -> EditParameters {
        let t = min(max(strengthPercent / 100.0, 0.0), 1.0)
        func lerp(_ a: Double, _ b: Double) -> Double { a + (b - a) * t }

        var out = EditParameters()
        out.exposure = lerp(base.exposure, target.exposure)
        out.contrast = lerp(base.contrast, target.contrast)
        out.highlights = lerp(base.highlights, target.highlights)
        out.shadows = lerp(base.shadows, target.shadows)
        out.whites = lerp(base.whites, target.whites)
        out.blacks = lerp(base.blacks, target.blacks)

        out.temperature = lerp(base.temperature, target.temperature)
        out.tint = lerp(base.tint, target.tint)
        out.vibrance = lerp(base.vibrance, target.vibrance)
        out.saturation = lerp(base.saturation, target.saturation)

        for channel in HSLColorChannel.allCases {
            let targetHSL = target.hsl(for: channel)
            let baseHSL = base.hsl(for: channel)
            out.setHSL(targetHSL.interpolated(from: baseHSL, factor: t), for: channel)
        }

        out.sharpness = lerp(base.sharpness, target.sharpness)
        out.clarity = lerp(base.clarity, target.clarity)
        out.luminanceNoiseReduction = lerp(base.luminanceNoiseReduction, target.luminanceNoiseReduction)
        out.colorNoiseReduction = lerp(base.colorNoiseReduction, target.colorNoiseReduction)
        out.grain = lerp(base.grain, target.grain)

        out.vignette = lerp(base.vignette, target.vignette)
        out.fade = lerp(base.fade, target.fade)
        out.highlightToneHue = target.highlightToneHue
        out.highlightToneStrength = lerp(base.highlightToneStrength, target.highlightToneStrength)
        out.shadowToneHue = target.shadowToneHue
        out.shadowToneStrength = lerp(base.shadowToneStrength, target.shadowToneStrength)

        if let geo = geometrySource {
            out.cropAspect = geo.cropAspect
            out.cropTranspose = geo.cropTranspose
            out.cropRect = geo.cropRect
            out.quarterTurns = geo.quarterTurns
            out.straightenDegrees = geo.straightenDegrees
            out.flipHorizontal = geo.flipHorizontal
            out.flipVertical = geo.flipVertical
        }

        out.activePresetID = target.activePresetID
        out.activePresetStrength = strengthPercent
        return out.clamped()
    }

    func clamped() -> EditParameters {
        var copy = self
        copy.exposure = min(max(copy.exposure, -3.0), 3.0)
        copy.contrast = min(max(copy.contrast, -100.0), 100.0)
        copy.highlights = min(max(copy.highlights, -100.0), 100.0)
        copy.shadows = min(max(copy.shadows, -100.0), 100.0)
        copy.whites = min(max(copy.whites, -100.0), 100.0)
        copy.blacks = min(max(copy.blacks, -100.0), 100.0)
        copy.temperature = min(max(copy.temperature, -100.0), 100.0)
        copy.tint = min(max(copy.tint, -100.0), 100.0)
        copy.vibrance = min(max(copy.vibrance, -100.0), 100.0)
        copy.saturation = min(max(copy.saturation, -100.0), 100.0)

        for channel in HSLColorChannel.allCases {
            var adj = copy.hsl(for: channel)
            adj.hue = min(max(adj.hue, -100.0), 100.0)
            adj.saturation = min(max(adj.saturation, -100.0), 100.0)
            adj.luminance = min(max(adj.luminance, -100.0), 100.0)
            copy.setHSL(adj, for: channel)
        }

        copy.sharpness = min(max(copy.sharpness, 0.0), 100.0)
        copy.clarity = min(max(copy.clarity, -100.0), 100.0)
        copy.luminanceNoiseReduction = min(max(copy.luminanceNoiseReduction, 0.0), 100.0)
        copy.colorNoiseReduction = min(max(copy.colorNoiseReduction, 0.0), 100.0)
        copy.grain = min(max(copy.grain, 0.0), 100.0)
        copy.vignette = min(max(copy.vignette, -100.0), 100.0)
        copy.fade = min(max(copy.fade, 0.0), 100.0)
        copy.highlightToneHue = (copy.highlightToneHue.truncatingRemainder(dividingBy: 360.0) + 360.0)
            .truncatingRemainder(dividingBy: 360.0)
        copy.highlightToneStrength = min(max(copy.highlightToneStrength, 0.0), 100.0)
        copy.shadowToneHue = (copy.shadowToneHue.truncatingRemainder(dividingBy: 360.0) + 360.0)
            .truncatingRemainder(dividingBy: 360.0)
        copy.shadowToneStrength = min(max(copy.shadowToneStrength, 0.0), 100.0)
        copy.cropRect = copy.cropRect.clamped()
        copy.quarterTurns = ((copy.quarterTurns % 4) + 4) % 4
        copy.straightenDegrees = min(max(copy.straightenDegrees, -45.0), 45.0)
        return copy
    }
}
