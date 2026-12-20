import CoreTransferable
import Foundation
import ImageIO
import PhotosUI
import SwiftData
import UIKit
import UniformTypeIdentifiers

/// Custom Transferable wrapper prioritizing untouched Canon CR3 / RAW file bytes over transcoded JPEG representations.
struct ImportedPhotoFile: Transferable, Sendable {
    let fileURL: URL
    let originalFilename: String

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .rawImage) { received in
            try copyReceivedFile(received.file)
        }
        FileRepresentation(importedContentType: .heic) { received in
            try copyReceivedFile(received.file)
        }
        FileRepresentation(importedContentType: .jpeg) { received in
            try copyReceivedFile(received.file)
        }
        FileRepresentation(importedContentType: .png) { received in
            try copyReceivedFile(received.file)
        }
        FileRepresentation(importedContentType: .image) { received in
            try copyReceivedFile(received.file)
        }
    }

    private static func copyReceivedFile(_ sourceURL: URL) throws -> ImportedPhotoFile {
        let fm = FileManager.default
        let stagingDir = fm.temporaryDirectory.appendingPathComponent("G7XImportStaging", isDirectory: true)
        try fm.createDirectory(at: stagingDir, withIntermediateDirectories: true)
        let ext = sourceURL.pathExtension.isEmpty ? "jpg" : sourceURL.pathExtension
        let destURL = stagingDir.appendingPathComponent("\(UUID().uuidString).\(ext)")
        try fm.copyItem(at: sourceURL, to: destURL)
        return ImportedPhotoFile(fileURL: destURL, originalFilename: sourceURL.lastPathComponent)
    }
}

/// Manages untouched original photo files and rendered grid thumbnails inside Application Support.
enum PhotoStorageService {
    static var rootDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let dir = base.appendingPathComponent("G7XStudio", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    static var originalsDirectory: URL {
        let dir = rootDirectory.appendingPathComponent("Originals", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    static var thumbnailsDirectory: URL {
        let dir = rootDirectory.appendingPathComponent("Thumbnails", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    static func originalURL(for relativePath: String) -> URL {
        originalsDirectory.appendingPathComponent(relativePath)
    }

    static func thumbnailURL(for relativePath: String?) -> URL? {
        guard let relativePath, !relativePath.isEmpty else { return nil }
        return thumbnailsDirectory.appendingPathComponent(relativePath)
    }

    /// Imports an external URL (from Files / SD card / Photos staging), extracts EXIF, and renders a grid thumbnail.
    static func storeImportedFile(
        from sourceURL: URL,
        preferredFilename: String? = nil,
        isSecurityScoped: Bool = false
    ) throws -> (storedRelative: String, thumbRelative: String?, originalName: String, exif: ExifMetadata) {
        let didAccess = isSecurityScoped ? sourceURL.startAccessingSecurityScopedResource() : false
        defer {
            if didAccess { sourceURL.stopAccessingSecurityScopedResource() }
        }

        let originalName = preferredFilename ?? sourceURL.lastPathComponent
        let ext = (originalName as NSString).pathExtension.isEmpty
            ? (sourceURL.pathExtension.isEmpty ? "jpg" : sourceURL.pathExtension)
            : (originalName as NSString).pathExtension
        let uuid = UUID()
        let storedRelative = "\(uuid.uuidString).\(ext.lowercased())"
        let destURL = originalURL(for: storedRelative)

        if FileManager.default.fileExists(atPath: destURL.path) {
            try FileManager.default.removeItem(at: destURL)
        }
        try FileManager.default.copyItem(at: sourceURL, to: destURL)

        let exif = ExifReader.extract(from: destURL, originalFilename: originalName)
        let thumbRelative = renderThumbnail(
            originalURL: destURL,
            isRaw: exif.isRaw,
            params: .neutral,
            targetName: "\(uuid.uuidString)_thumb.jpg"
        )
        return (storedRelative, thumbRelative, originalName, exif)
    }

    /// Updates the cached grid thumbnail whenever a photo's non-destructive parameter stack changes.
    @discardableResult
    static func refreshThumbnail(
        storedRelativePath: String,
        existingThumbRelative: String?,
        isRaw: Bool,
        params: EditParameters
    ) -> String? {
        let origURL = originalURL(for: storedRelativePath)
        let thumbName = existingThumbRelative ?? "\((storedRelativePath as NSString).deletingPathExtension)_thumb.jpg"
        return renderThumbnail(originalURL: origURL, isRaw: isRaw, params: params, targetName: thumbName)
    }

    static func renderThumbnail(
        originalURL: URL,
        isRaw: Bool,
        params: EditParameters,
        targetName: String,
        maxDimension: CGFloat = 560
    ) -> String? {
        autoreleasepool {
            guard let previewCI = CoreImagePipeline.shared.loadPreviewCIImage(
                from: originalURL,
                isRaw: isRaw,
                params: params,
                maxDimension: maxDimension
            ) else {
                return nil
            }
            let editedCI = CoreImagePipeline.shared.applyEdits(params, to: previewCI, isRawSource: isRaw)
            guard let cgImage = CoreImagePipeline.shared.renderPreviewCGImage(from: editedCI) else {
                return nil
            }

            let outURL = thumbnailsDirectory.appendingPathComponent(targetName)
            guard let dest = CGImageDestinationCreateWithURL(
                outURL as CFURL,
                UTType.jpeg.identifier as CFString,
                1,
                nil
            ) else {
                return nil
            }
            let opts: [CFString: Any] = [kCGImageDestinationLossyCompressionQuality: 0.84]
            CGImageDestinationAddImage(dest, cgImage, opts as CFDictionary)
            guard CGImageDestinationFinalize(dest) else { return nil }
            return targetName
        }
    }

    static func deleteFiles(storedRelativePath: String, thumbnailRelativePath: String?) {
        let orig = originalURL(for: storedRelativePath)
        try? FileManager.default.removeItem(at: orig)
        if let thumbURL = thumbnailURL(for: thumbnailRelativePath) {
            try? FileManager.default.removeItem(at: thumbURL)
        }
    }

    /// Supported UTTypes for `.fileImporter` including Canon `.cr3` RAW, DNG, HEIC, JPEG, and PNG.
    static var supportedImportTypes: [UTType] {
        var types: [UTType] = [.rawImage, .jpeg, .heic, .png, .image]
        if let cr3 = UTType(filenameExtension: "cr3"), !types.contains(cr3) {
            types.insert(cr3, at: 0)
        }
        return types
    }
}
