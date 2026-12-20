import Foundation

/// Structured EXIF and camera metadata parsed via ImageIO, tuned for Canon PowerShot G7 X Mark III shots.
struct ExifMetadata: Codable, Equatable, Hashable, Sendable {
    var cameraMake: String?
    var cameraModel: String?
    var lensModel: String?
    var iso: Int?
    var shutterSpeedSeconds: Double?
    var aperture: Double?
    var focalLengthMM: Double?
    var focalLength35mmEquiv: Int?
    var captureDate: Date?
    var pixelWidth: Int?
    var pixelHeight: Int?
    var fileSizeBytes: Int64
    var formatBadge: String // "CR3 RAW", "HEIC", "JPEG", "PNG"
    var isRaw: Bool

    static let empty = ExifMetadata(
        cameraMake: nil,
        cameraModel: nil,
        lensModel: nil,
        iso: nil,
        shutterSpeedSeconds: nil,
        aperture: nil,
        focalLengthMM: nil,
        focalLength35mmEquiv: nil,
        captureDate: nil,
        pixelWidth: nil,
        pixelHeight: nil,
        fileSizeBytes: 0,
        formatBadge: "JPEG",
        isRaw: false
    )

    /// Computes 35mm-equivalent focal length. For the Canon G7 X Mark III 1.0-inch sensor (8.8-36.8mm -> 24-100mm),
    /// if EXIF omits FocalLenIn35mmFilm, apply the 2.727x 1.0"-type crop factor when camera model matches G7 X.
    var resolved35mmEquivalent: Int? {
        if let equiv = focalLength35mmEquiv, equiv > 0 {
            return equiv
        }
        guard let fl = focalLengthMM, fl > 0 else { return nil }
        let modelUpper = (cameraModel ?? "").uppercased()
        if modelUpper.contains("G7 X") || modelUpper.contains("G7X") {
            return Int((fl * 2.72727).rounded())
        }
        return nil
    }

    var formattedISO: String {
        if let iso { return "ISO \(iso)" }
        return "ISO —"
    }

    var formattedShutter: String {
        guard let s = shutterSpeedSeconds, s > 0 else { return "— s" }
        if s >= 1.0 {
            return String(format: "%.1fs", s)
        }
        let denom = Int((1.0 / s).rounded())
        return "1/\(max(1, denom))s"
    }

    var formattedAperture: String {
        guard let f = aperture, f > 0 else { return "ƒ/—" }
        return String(format: "ƒ/%.1f", f)
    }

    var formattedFocalLength: String {
        guard let fl = focalLengthMM, fl > 0 else { return "— mm" }
        return String(format: "%.1fmm", fl)
    }

    var formattedEquivalentFocalLength: String {
        if let eq = resolved35mmEquivalent {
            return "\(eq)mm eq"
        }
        return "— mm eq"
    }

    var formattedDimensions: String {
        guard let w = pixelWidth, let h = pixelHeight, w > 0, h > 0 else {
            return "—"
        }
        let mp = Double(w * h) / 1_000_000.0
        return String(format: "%d × %d (%.1f MP)", w, h, mp)
    }

    var formattedFileSize: String {
        ByteCountFormatter.string(fromByteCount: fileSizeBytes, countStyle: .file)
    }

    var formattedDate: String {
        guard let captureDate else { return "Unknown date" }
        return captureDate.formatted(date: .abbreviated, time: .shortened)
    }

    var cameraSummary: String {
        if let model = cameraModel, !model.isEmpty {
            return model
        }
        if let make = cameraMake, !make.isEmpty {
            return make
        }
        return "Camera Metadata"
    }

    var compactShootingStrip: String {
        [formattedEquivalentFocalLength, formattedAperture, formattedShutter, formattedISO]
            .joined(separator: "  •  ")
    }
}
