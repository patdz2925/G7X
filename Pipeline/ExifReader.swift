import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Reads EXIF, TIFF, and file-level metadata using Apple's ImageIO framework without decoding full bitmap pixels.
enum ExifReader {
    private static let rawExtensions: Set<String> = [
        "cr3", "cr2", "dng", "nef", "arw", "orf", "rw2", "raf"
    ]

    static func isRawFilename(_ filename: String) -> Bool {
        let ext = (filename as NSString).pathExtension.lowercased()
        return rawExtensions.contains(ext)
    }

    static func formatBadge(for filename: String, uti: String?) -> (badge: String, isRaw: Bool) {
        let ext = (filename as NSString).pathExtension.lowercased()
        if ext == "cr3" || (uti?.lowercased().contains("cr3") == true) {
            return ("CR3 RAW", true)
        }
        if rawExtensions.contains(ext) || (uti.flatMap { UTType($0)?.conforms(to: .rawImage) } == true) {
            return (ext.isEmpty ? "RAW" : "\(ext.uppercased()) RAW", true)
        }
        if ext == "heic" || ext == "heif" || (uti?.lowercased().contains("heic") == true) {
            return ("HEIC", false)
        }
        if ext == "png" || (uti?.lowercased().contains("png") == true) {
            return ("PNG", false)
        }
        return ("JPEG", false)
    }

    static func extract(from fileURL: URL, originalFilename: String? = nil) -> ExifMetadata {
        let name = originalFilename ?? fileURL.lastPathComponent
        let fileSize: Int64 = (try? FileManager.default.attributesOfItem(atPath: fileURL.path)[.size] as? Int64) ?? 0

        let options: [CFString: Any] = [kCGImageSourceShouldCache: false]
        guard let source = CGImageSourceCreateWithURL(fileURL as CFURL, options as CFDictionary) else {
            let fmt = formatBadge(for: name, uti: nil)
            return ExifMetadata(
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
                fileSizeBytes: fileSize,
                formatBadge: fmt.badge,
                isRaw: fmt.isRaw
            )
        }

        let uti = CGImageSourceGetType(source) as String?
        let fmt = formatBadge(for: name, uti: uti)
        let props = (CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]) ?? [:]
        return parseProperties(props, fileSizeBytes: fileSize, formatBadge: fmt.badge, isRaw: fmt.isRaw)
    }

    /// Reads raw property dictionary from file URL for preserving EXIF/TIFF/GPS metadata during full-res export.
    static func copyRawImageProperties(from fileURL: URL) -> [CFString: Any] {
        let options: [CFString: Any] = [kCGImageSourceShouldCache: false]
        guard let source = CGImageSourceCreateWithURL(fileURL as CFURL, options as CFDictionary),
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        else {
            return [:]
        }
        return props
    }

    private static func parseProperties(
        _ props: [CFString: Any],
        fileSizeBytes: Int64,
        formatBadge: String,
        isRaw: Bool
    ) -> ExifMetadata {
        let exif = (props[kCGImagePropertyExifDictionary] as? [CFString: Any]) ?? [:]
        let tiff = (props[kCGImagePropertyTIFFDictionary] as? [CFString: Any]) ?? [:]

        let make = (tiff[kCGImagePropertyTIFFMake] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let model = (tiff[kCGImagePropertyTIFFModel] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let lens = (exif[kCGImagePropertyExifLensModel] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)

        let isoArray = exif[kCGImagePropertyExifISOSpeedRatings] as? [NSNumber]
        let isoSingle = exif[kCGImagePropertyExifISOSpeed] as? NSNumber
        let iso = isoArray?.first?.intValue ?? isoSingle?.intValue

        let shutter = (exif[kCGImagePropertyExifExposureTime] as? NSNumber)?.doubleValue
        let aperture = (exif[kCGImagePropertyExifFNumber] as? NSNumber)?.doubleValue
        let focalLength = (exif[kCGImagePropertyExifFocalLength] as? NSNumber)?.doubleValue
        let focal35 = (exif[kCGImagePropertyExifFocalLenIn35mmFilm] as? NSNumber)?.intValue

        let width = (props[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue
        let height = (props[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue

        let dateString = (exif[kCGImagePropertyExifDateTimeOriginal] as? String)
            ?? (tiff[kCGImagePropertyTIFFDateTime] as? String)
        let captureDate = dateString.flatMap(parseExifDate)

        return ExifMetadata(
            cameraMake: make,
            cameraModel: model,
            lensModel: lens,
            iso: iso,
            shutterSpeedSeconds: shutter,
            aperture: aperture,
            focalLengthMM: focalLength,
            focalLength35mmEquiv: focal35,
            captureDate: captureDate,
            pixelWidth: width,
            pixelHeight: height,
            fileSizeBytes: fileSizeBytes,
            formatBadge: formatBadge,
            isRaw: isRaw
        )
    }

    private static func parseExifDate(_ raw: String) -> Date? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy:MM:dd HH:mm:ss"
        if let parsed = formatter.date(from: raw) {
            return parsed
        }
        let isoFormatter = ISO8601DateFormatter()
        return isoFormatter.date(from: raw)
    }
}
