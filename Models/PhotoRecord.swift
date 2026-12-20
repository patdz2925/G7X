import Foundation
import SwiftData

/// Persistent non-destructive photo entry in the G7X Studio library.
/// Original image bytes (JPEG, HEIC, or Canon CR3 RAW) live untouched in Application Support/Originals/<relativeFilename>,
/// while edits and full undo/redo history are persisted as JSON parameter stacks in SwiftData.
@Model
final class PhotoRecord {
    @Attribute(.unique) var uuid: UUID
    var originalFilename: String
    var storedRelativePath: String
    var thumbnailRelativePath: String?
    var importedAt: Date
    var updatedAt: Date
    var isFavorite: Bool

    var editParametersJSON: Data
    var undoHistoryJSON: Data
    var exifMetadataJSON: Data

    init(
        uuid: UUID = UUID(),
        originalFilename: String,
        storedRelativePath: String,
        thumbnailRelativePath: String? = nil,
        importedAt: Date = Date(),
        updatedAt: Date = Date(),
        isFavorite: Bool = false,
        editParameters: EditParameters = .neutral,
        undoHistory: [EditParameters] = [.neutral],
        exifMetadata: ExifMetadata = .empty
    ) {
        self.uuid = uuid
        self.originalFilename = originalFilename
        self.storedRelativePath = storedRelativePath
        self.thumbnailRelativePath = thumbnailRelativePath
        self.importedAt = importedAt
        self.updatedAt = updatedAt
        self.isFavorite = isFavorite
        self.editParametersJSON = (try? JSONEncoder().encode(editParameters)) ?? Data()
        self.undoHistoryJSON = (try? JSONEncoder().encode(undoHistory)) ?? Data()
        self.exifMetadataJSON = (try? JSONEncoder().encode(exifMetadata)) ?? Data()
    }

    var editParameters: EditParameters {
        get {
            (try? JSONDecoder().decode(EditParameters.self, from: editParametersJSON)) ?? .neutral
        }
        set {
            editParametersJSON = (try? JSONEncoder().encode(newValue)) ?? Data()
            updatedAt = Date()
        }
    }

    var undoHistory: [EditParameters] {
        get {
            (try? JSONDecoder().decode([EditParameters].self, from: undoHistoryJSON)) ?? [editParameters]
        }
        set {
            // Cap persisted history to 50 snapshots so SwiftData rows stay compact
            let trimmed = Array(newValue.suffix(50))
            undoHistoryJSON = (try? JSONEncoder().encode(trimmed)) ?? Data()
        }
    }

    var exifMetadata: ExifMetadata {
        get {
            (try? JSONDecoder().decode(ExifMetadata.self, from: exifMetadataJSON)) ?? .empty
        }
        set {
            exifMetadataJSON = (try? JSONEncoder().encode(newValue)) ?? Data()
        }
    }
}

/// User-created preset stored in SwiftData and exportable/importable as JSON (no iCloud needed).
@Model
final class UserPresetRecord {
    @Attribute(.unique) var uuid: UUID
    var name: String
    var createdAt: Date
    var parametersJSON: Data

    init(
        uuid: UUID = UUID(),
        name: String,
        createdAt: Date = Date(),
        parameters: EditParameters
    ) {
        self.uuid = uuid
        self.name = name
        self.createdAt = createdAt
        var cleaned = parameters
        cleaned.activePresetID = "user.\(uuid.uuidString)"
        cleaned.activePresetStrength = 100.0
        self.parametersJSON = (try? JSONEncoder().encode(cleaned)) ?? Data()
    }

    var parameters: EditParameters {
        get {
            (try? JSONDecoder().decode(EditParameters.self, from: parametersJSON)) ?? .neutral
        }
        set {
            parametersJSON = (try? JSONEncoder().encode(newValue)) ?? Data()
        }
    }

    var asPhotoPreset: PhotoPreset {
        var params = parameters
        let presetID = "user.\(uuid.uuidString)"
        params.activePresetID = presetID
        return PhotoPreset(
            id: presetID,
            name: name,
            subtitle: "Custom user preset",
            symbolName: "slider.horizontal.below.square.and.square.filled",
            isBuiltIn: false,
            parameters: params
        )
    }
}
