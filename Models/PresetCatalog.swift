import Foundation

/// A built-in or user-saved photo preset backed by editable EditParameters.
struct PhotoPreset: Codable, Equatable, Hashable, Identifiable, Sendable {
    var id: String
    var name: String
    var subtitle: String
    var symbolName: String
    var isBuiltIn: Bool
    var parameters: EditParameters
}

struct PresetSuggestion: Equatable, Sendable {
    let preset: PhotoPreset
    let tunedParameters: EditParameters
    let reason: String
}

enum PresetCatalog {
    static let canonPunchID = "builtin.canon_punch"
    static let vlogPopID = "builtin.vlog_pop"
    static let softFilmID = "builtin.soft_film"
    static let nightCleanID = "builtin.night_clean"
    static let portraitGlowID = "builtin.portrait_glow"
    static let monoID = "builtin.mono"

    static let builtInPresets: [PhotoPreset] = [
        PhotoPreset(
            id: canonPunchID,
            name: "Canon Punch",
            subtitle: "Warm, punchy DIGIC color science",
            symbolName: "camera.aperture",
            isBuiltIn: true,
            parameters: {
                var p = EditParameters.neutral
                p.activePresetID = canonPunchID
                p.exposure = 0.08
                p.contrast = 18
                p.highlights = -16
                p.shadows = 12
                p.whites = 12
                p.blacks = -10
                p.temperature = 9
                p.tint = 2
                p.vibrance = 24
                p.saturation = 10
                p.hslRed = HSLAdjustment(hue: 3, saturation: 10, luminance: 2)
                p.hslOrange = HSLAdjustment(hue: 2, saturation: 6, luminance: 5)
                p.hslBlue = HSLAdjustment(hue: -4, saturation: 16, luminance: -8)
                p.hslGreen = HSLAdjustment(hue: 4, saturation: 8, luminance: -2)
                p.clarity = 12
                p.sharpness = 20
                return p
            }()
        ),
        PhotoPreset(
            id: vlogPopID,
            name: "Vlog Pop",
            subtitle: "Bright, clean, lifted shadows for 24mm G7X shots",
            symbolName: "sparkles.tv",
            isBuiltIn: true,
            parameters: {
                var p = EditParameters.neutral
                p.activePresetID = vlogPopID
                p.exposure = 0.25
                p.contrast = 8
                p.highlights = -24
                p.shadows = 34
                p.whites = 14
                p.blacks = 8
                p.temperature = 4
                p.vibrance = 20
                p.saturation = 4
                p.hslOrange = HSLAdjustment(hue: 2, saturation: -2, luminance: 8)
                p.hslAqua = HSLAdjustment(hue: -4, saturation: 12, luminance: 4)
                p.clarity = 8
                p.sharpness = 16
                p.luminanceNoiseReduction = 14
                p.colorNoiseReduction = 18
                return p
            }()
        ),
        PhotoPreset(
            id: softFilmID,
            name: "Soft Film",
            subtitle: "Faded matte blacks with gentle 35mm grain",
            symbolName: "film",
            isBuiltIn: true,
            parameters: {
                var p = EditParameters.neutral
                p.activePresetID = softFilmID
                p.exposure = 0.10
                p.contrast = -10
                p.highlights = -22
                p.shadows = 24
                p.whites = -4
                p.blacks = 16
                p.temperature = 10
                p.tint = 4
                p.vibrance = -6
                p.saturation = -10
                p.hslGreen = HSLAdjustment(hue: 12, saturation: -22, luminance: -4)
                p.hslYellow = HSLAdjustment(hue: -8, saturation: -10, luminance: 4)
                p.grain = 26
                p.fade = 30
                p.vignette = -18
                p.highlightToneHue = 42
                p.highlightToneStrength = 16
                p.shadowToneHue = 205
                p.shadowToneStrength = 12
                return p
            }()
        ),
        PhotoPreset(
            id: nightCleanID,
            name: "Night Clean",
            subtitle: "High-ISO 1-inch sensor denoise & shadow recovery",
            symbolName: "moon.stars.fill",
            isBuiltIn: true,
            parameters: {
                var p = EditParameters.neutral
                p.activePresetID = nightCleanID
                p.exposure = 0.20
                p.contrast = 10
                p.highlights = -30
                p.shadows = 42
                p.whites = 6
                p.blacks = -6
                p.temperature = -4
                p.vibrance = 12
                p.luminanceNoiseReduction = 58
                p.colorNoiseReduction = 68
                p.sharpness = 22
                p.clarity = 10
                return p
            }()
        ),
        PhotoPreset(
            id: portraitGlowID,
            name: "Portrait Glow",
            subtitle: "Soft contrast & warm flattering skin tones",
            symbolName: "person.crop.circle.badge.sparkles",
            isBuiltIn: true,
            parameters: {
                var p = EditParameters.neutral
                p.activePresetID = portraitGlowID
                p.exposure = 0.18
                p.contrast = -12
                p.highlights = -24
                p.shadows = 28
                p.whites = 8
                p.blacks = 6
                p.temperature = 12
                p.tint = 5
                p.vibrance = 12
                p.saturation = -2
                p.hslRed = HSLAdjustment(hue: 4, saturation: -4, luminance: 8)
                p.hslOrange = HSLAdjustment(hue: 3, saturation: -6, luminance: 14)
                p.clarity = -14
                p.sharpness = 14
                p.vignette = -14
                p.highlightToneHue = 34
                p.highlightToneStrength = 15
                return p
            }()
        ),
        PhotoPreset(
            id: monoID,
            name: "Mono",
            subtitle: "Rich silver-halide black & white with contrast",
            symbolName: "circle.lefthalf.filled",
            isBuiltIn: true,
            parameters: {
                var p = EditParameters.neutral
                p.activePresetID = monoID
                p.exposure = 0.05
                p.contrast = 28
                p.highlights = -16
                p.shadows = 12
                p.whites = 18
                p.blacks = -16
                p.saturation = -100
                p.clarity = 22
                p.sharpness = 20
                p.grain = 14
                p.vignette = -22
                return p
            }()
        ),
    ]

    static func preset(withID id: String, userPresets: [PhotoPreset] = []) -> PhotoPreset? {
        if let builtIn = builtInPresets.first(where: { $0.id == id }) {
            return builtIn
        }
        return userPresets.first(where: { $0.id == id })
    }

    /// Inspects EXIF shooting data (ISO, equivalent focal length, aperture, shutter) to suggest a Canon-tuned preset
    /// and dynamically scales noise reduction for high-ISO G7 X Mark III frames.
    static func suggestPreset(for exif: ExifMetadata) -> PresetSuggestion {
        let iso = exif.iso ?? 125
        let equiv = exif.resolved35mmEquivalent ?? 24
        let aperture = exif.aperture ?? 2.8

        if iso >= 1600 {
            let preset = builtInPresets.first { $0.id == nightCleanID }!
            var tuned = preset.parameters
            // Scale luminance & chroma noise reduction up further for ISO 3200 / 6400 / 12800 G7X frames
            let extraFactor = min(Double(iso - 1600) / 4800.0, 1.0)
            tuned.luminanceNoiseReduction = min(88, (58 + extraFactor * 26).rounded())
            tuned.colorNoiseReduction = min(92, (68 + extraFactor * 22).rounded())
            return PresetSuggestion(
                preset: preset,
                tunedParameters: tuned,
                reason: "ISO \(iso) detected — Night Clean + boosted NR (\(Int(tuned.luminanceNoiseReduction)))"
            )
        }

        if equiv >= 50 && aperture <= 2.8 {
            let preset = builtInPresets.first { $0.id == portraitGlowID }!
            var tuned = preset.parameters
            if iso >= 800 {
                tuned.luminanceNoiseReduction = 28
                tuned.colorNoiseReduction = 35
            }
            return PresetSuggestion(
                preset: preset,
                tunedParameters: tuned,
                reason: "\(equiv)mm \(String(format: "ƒ/%.1f", aperture)) telephoto — Portrait Glow"
            )
        }

        if equiv <= 26 && aperture <= 2.2 {
            let preset = builtInPresets.first { $0.id == vlogPopID }!
            var tuned = preset.parameters
            if iso >= 800 {
                tuned.luminanceNoiseReduction = 30
                tuned.colorNoiseReduction = 36
            }
            return PresetSuggestion(
                preset: preset,
                tunedParameters: tuned,
                reason: "\(equiv)mm wide \(String(format: "ƒ/%.1f", aperture)) — Vlog Pop"
            )
        }

        if iso >= 640 {
            let preset = builtInPresets.first { $0.id == softFilmID }!
            var tuned = preset.parameters
            tuned.luminanceNoiseReduction = 26
            tuned.colorNoiseReduction = 34
            return PresetSuggestion(
                preset: preset,
                tunedParameters: tuned,
                reason: "ISO \(iso) indoor/ambient — Soft Film"
            )
        }

        let preset = builtInPresets.first { $0.id == canonPunchID }!
        return PresetSuggestion(
            preset: preset,
            tunedParameters: preset.parameters,
            reason: "Low-ISO \(iso) daylight — Canon Punch"
        )
    }
}
