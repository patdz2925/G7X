import CoreGraphics
import Foundation
import ImageIO
import Photos
import UniformTypeIdentifiers

enum ExportFormat: String, CaseIterable, Codable, Identifiable, Sendable {
    case jpeg = "JPEG"
    case heic = "HEIC"
    case png = "PNG"

    var id: String { rawValue }

    var fileExtension: String {
        switch self {
        case .jpeg: "jpg"
        case .heic: "heic"
        case .png: "png"
        }
    }

    var utType: UTType {
        switch self {
        case .jpeg: .jpeg
        case .heic: .heic
        case .png: .png
        }
    }

    var supportsQualitySlider: Bool {
        switch self {
        case .jpeg, .heic: true
        case .png: false
        }
    }
}

enum ExportError: LocalizedError, Sendable {
    case sourceMissing
    case decodeFailed
    case encodeFailed
    case photosPermissionDenied

    var errorDescription: String? {
        switch self {
        case .sourceMissing:
            "Original photo file could not be found on disk."
        case .decodeFailed:
            "Could not decode full-resolution source image."
        case .encodeFailed:
            "Could not encode exported image in the selected format."
        case .photosPermissionDenied:
            "Photos library access was denied. Enable Add Photos permission in iOS Settings or use Share Sheet instead."
        }
    }
}

struct ExportJobInput: Sendable {
    let originalURL: URL
    let originalFilename: String
    let isRaw: Bool
    let parameters: EditParameters
}

/// Renders full-resolution 20.1MP exports using tiled Core Image evaluation while preserving EXIF/TIFF/GPS metadata.
enum PhotoExportService {
    static func exportPhoto(
        _ job: ExportJobInput,
        format: ExportFormat,
        quality: Double // 0.1 ... 1.0
    ) throws -> URL {
        guard FileManager.default.fileExists(atPath: job.originalURL.path) else {
            throw ExportError.sourceMissing
        }

        return try autoreleasepool {
            guard let fullCI = CoreImagePipeline.shared.loadFullResolutionCIImage(
                from: job.originalURL,
                isRaw: job.isRaw,
                params: job.parameters
            ) else {
                throw ExportError.decodeFailed
            }

            let editedCI = CoreImagePipeline.shared.applyEdits(
                job.parameters,
                to: fullCI,
                isRawSource: job.isRaw
            )

            guard let cgImage = CoreImagePipeline.shared.renderFullResolutionCGImage(from: editedCI) else {
                throw ExportError.decodeFailed
            }

            // Copy original EXIF/TIFF/GPS metadata and update orientation + pixel dimensions to match baked pixels
            var metadata = ExifReader.copyRawImageProperties(from: job.originalURL)
            metadata[kCGImagePropertyOrientation] = 1
            metadata[kCGImagePropertyPixelWidth] = cgImage.width
            metadata[kCGImagePropertyPixelHeight] = cgImage.height

            var exifDict = (metadata[kCGImagePropertyExifDictionary] as? [CFString: Any]) ?? [:]
            exifDict[kCGImagePropertyExifPixelXDimension] = cgImage.width
            exifDict[kCGImagePropertyExifPixelYDimension] = cgImage.height
            metadata[kCGImagePropertyExifDictionary] = exifDict

            var tiffDict = (metadata[kCGImagePropertyTIFFDictionary] as? [CFString: Any]) ?? [:]
            tiffDict[kCGImagePropertyTIFFOrientation] = 1
            tiffDict[kCGImagePropertyTIFFSoftware] = "G7X Studio 1.0"
            metadata[kCGImagePropertyTIFFDictionary] = tiffDict

            if format.supportsQualitySlider {
                metadata[kCGImageDestinationLossyCompressionQuality] = min(max(quality, 0.1), 1.0)
            }

            let exportDir = FileManager.default.temporaryDirectory
                .appendingPathComponent("G7XExports", isDirectory: true)
            try FileManager.default.createDirectory(at: exportDir, withIntermediateDirectories: true)

            let stem = (job.originalFilename as NSString).deletingPathExtension
            let cleanStem = stem.isEmpty ? "G7X_Photo" : stem
            let outURL = exportDir.appendingPathComponent("\(cleanStem)_G7X.\(format.fileExtension)")
            if FileManager.default.fileExists(atPath: outURL.path) {
                try FileManager.default.removeItem(at: outURL)
            }

            // Fall back cleanly to JPEG if simulator host lacks HEIC hardware encoder
            var destination = CGImageDestinationCreateWithURL(
                outURL as CFURL,
                format.utType.identifier as CFString,
                1,
                nil
            )
            var finalURL = outURL
            if destination == nil && format == .heic {
                finalURL = exportDir.appendingPathComponent("\(cleanStem)_G7X.jpg")
                try? FileManager.default.removeItem(at: finalURL)
                destination = CGImageDestinationCreateWithURL(
                    finalURL as CFURL,
                    UTType.jpeg.identifier as CFString,
                    1,
                    nil
                )
            }

            guard let destination else {
                throw ExportError.encodeFailed
            }

            CGImageDestinationAddImage(destination, cgImage, metadata as CFDictionary)
            guard CGImageDestinationFinalize(destination) else {
                throw ExportError.encodeFailed
            }
            return finalURL
        }
    }

    /// Saves exported file URLs directly into Apple Photos while keeping embedded EXIF metadata intact.
    static func saveToPhotosLibrary(fileURLs: [URL]) async throws {
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else {
            throw ExportError.photosPermissionDenied
        }

        try await PHPhotoLibrary.shared().performChanges {
            for url in fileURLs {
                let request = PHAssetCreationRequest.forAsset()
                request.addResource(with: .photo, fileURL: url, options: nil)
            }
        }
    }
}
