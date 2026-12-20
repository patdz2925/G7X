import Foundation
import Observation

/// Portable JSON envelope for exporting & importing custom user presets without requiring iCloud entitlements.
struct PortablePresetPack: Codable, Sendable {
    var app: String = "G7X Studio"
    var version: Int = 1
    var exportedAt: Date = Date()
    var presets: [PortablePresetItem]
}

struct PortablePresetItem: Codable, Sendable {
    var name: String
    var parameters: EditParameters
}

/// Manages in-app Copy / Paste Edits clipboard and batch edit application across multiple photos.
@MainActor
@Observable
final class EditClipboardService {
    static let shared = EditClipboardService()

    private(set) var copiedParameters: EditParameters?
    private(set) var sourcePhotoName: String?
    var includeCropAndGeometryWhenPasting: Bool = false

    var hasCopiedEdits: Bool {
        copiedParameters != nil
    }

    func copy(from parameters: EditParameters, photoName: String) {
        self.copiedParameters = parameters
        self.sourcePhotoName = photoName
    }

    /// Merges copied edits onto an existing photo's parameter stack, preserving its crop/orientation unless opted in.
    func mergedParameters(onto target: EditParameters) -> EditParameters? {
        guard var copied = copiedParameters else { return nil }
        if !includeCropAndGeometryWhenPasting {
            copied.cropAspect = target.cropAspect
            copied.cropTranspose = target.cropTranspose
            copied.cropRect = target.cropRect
            copied.quarterTurns = target.quarterTurns
            copied.straightenDegrees = target.straightenDegrees
            copied.flipHorizontal = target.flipHorizontal
            copied.flipVertical = target.flipVertical
        }
        return copied.clamped()
    }
}
