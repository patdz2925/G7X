import SwiftData
import SwiftUI

/// Sheet for batch-applying any built-in Canon preset or custom user preset (with 0-100% strength) to multiple selected photos.
struct BatchPresetSheet: View {
    let targetPhotos: [PhotoRecord]
    var onCompleted: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \UserPresetRecord.createdAt, order: .reverse) private var userPresetRecords: [UserPresetRecord]

    @State private var selectedPresetID: String = PresetCatalog.canonPunchID
    @State private var strengthPercent: Double = 100.0
    @State private var isApplying: Bool = false

    private var allPresets: [PhotoPreset] {
        PresetCatalog.builtInPresets + userPresetRecords.map(\.asPhotoPreset)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Text("Apply non-destructive preset edits across \(targetPhotos.count) selected photo(s). Existing crops and rotations are preserved.")
                        .font(.caption)
                        .foregroundStyle(AppTheme.textSecondary)

                    CameraSliderRow(
                        title: "Preset Strength",
                        symbol: "dial.medium.fill",
                        value: $strengthPercent,
                        range: 0...100,
                        defaultValue: 100,
                        step: 1,
                        format: "%.0f",
                        unitSuffix: "%",
                        accentColor: AppTheme.canonRed
                    )
                    .padding(14)
                    .background(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(AppTheme.surface)
                    )

                    VStack(spacing: 8) {
                        ForEach(allPresets) { preset in
                            let selected = selectedPresetID == preset.id
                            Button {
                                selectedPresetID = preset.id
                                HapticsEngine.selectionTick()
                            } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: preset.symbolName)
                                        .font(.title3)
                                        .foregroundStyle(selected ? AppTheme.canonRed : AppTheme.amberDial)
                                        .frame(width: 32)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(preset.name)
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(AppTheme.textPrimary)
                                        Text(preset.subtitle)
                                            .font(.caption2)
                                            .foregroundStyle(AppTheme.textSecondary)
                                    }
                                    Spacer()
                                    Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                                        .foregroundStyle(selected ? AppTheme.canonRed : AppTheme.textMuted)
                                }
                                .padding(12)
                                .background(
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .fill(AppTheme.surface)
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                                .strokeBorder(selected ? AppTheme.canonRed : AppTheme.surfaceStroke, lineWidth: 1)
                                        )
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    Button {
                        applyBatchPreset()
                    } label: {
                        HStack {
                            if isApplying {
                                ProgressView().tint(.white)
                            } else {
                                Image(systemName: "wand.and.sparkles")
                            }
                            Text("Apply to \(targetPhotos.count) Photo(s)")
                                .fontWeight(.semibold)
                        }
                        .font(.subheadline)
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(AppTheme.canonRed)
                        )
                    }
                    .disabled(isApplying || targetPhotos.isEmpty)
                }
                .padding(16)
            }
            .background(AppTheme.canvas.ignoresSafeArea())
            .navigationTitle("Batch Apply Preset")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Cancel") { dismiss() }
                        .foregroundStyle(AppTheme.amberDial)
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private func applyBatchPreset() {
        guard let preset = allPresets.first(where: { $0.id == selectedPresetID }) else { return }
        isApplying = true
        for record in targetPhotos {
            let blended = EditParameters.blended(
                from: .neutral,
                toward: preset.parameters,
                strengthPercent: strengthPercent,
                preservingGeometryFrom: record.editParameters
            )
            var history = record.undoHistory
            history.append(blended)
            record.editParameters = blended
            record.undoHistory = history

            let thumb = PhotoStorageService.refreshThumbnail(
                storedRelativePath: record.storedRelativePath,
                existingThumbRelative: record.thumbnailRelativePath,
                isRaw: record.exifMetadata.isRaw,
                params: blended
            )
            if let thumb { record.thumbnailRelativePath = thumb }
        }
        try? modelContext.save()
        isApplying = false
        HapticsEngine.mediumTick()
        onCompleted("Applied \(preset.name) (\(Int(strengthPercent))%) to \(targetPhotos.count) photos")
        dismiss()
    }
}
