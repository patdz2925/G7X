import SwiftUI

/// Detailed camera & EXIF metadata panel parsed via ImageIO, plus EXIF-driven Canon preset recommendation.
struct ExifInfoSheet: View {
    let filename: String
    let exif: ExifMetadata
    let suggestion: PresetSuggestion
    var onApplySuggestion: (() -> Void)? = nil

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    // Camera body header card
                    HStack(spacing: 14) {
                        ZStack {
                            Circle()
                                .fill(AppTheme.canonRed.opacity(0.18))
                                .frame(width: 48, height: 48)
                            Image(systemName: "camera.aperture")
                                .font(.title3.weight(.semibold))
                                .foregroundStyle(AppTheme.canonRed)
                        }

                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 8) {
                                Text(exif.cameraSummary)
                                    .font(.headline)
                                    .foregroundStyle(AppTheme.textPrimary)
                                Text(exif.formatBadge)
                                    .font(.caption2.weight(.bold))
                                    .foregroundStyle(exif.isRaw ? AppTheme.rawCyan : AppTheme.amberDial)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2)
                                    .background(
                                        Capsule()
                                            .fill((exif.isRaw ? AppTheme.rawCyan : AppTheme.amberDial).opacity(0.16))
                                    )
                            }
                            Text(exif.lensModel ?? "1.0-inch CMOS • 24–100mm equiv ƒ/1.8–2.8")
                                .font(.caption)
                                .foregroundStyle(AppTheme.textSecondary)
                            Text(filename)
                                .font(.caption2.monospaced())
                                .foregroundStyle(AppTheme.textMuted)
                        }
                        Spacer()
                    }
                    .padding(14)
                    .background(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(AppTheme.surface)
                            .overlay(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .strokeBorder(AppTheme.surfaceStroke, lineWidth: 1)
                            )
                    )

                    // Primary 4-tile exposure grid
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                        metricTile(label: "ISO Sensitivity", value: exif.formattedISO, icon: "dial.high.fill")
                        metricTile(label: "Shutter Speed", value: exif.formattedShutter, icon: "timer")
                        metricTile(label: "Aperture", value: exif.formattedAperture, icon: "camera.aperture")
                        metricTile(
                            label: "35mm Equiv Focal",
                            value: exif.formattedEquivalentFocalLength,
                            icon: "scope"
                        )
                    }

                    // Detailed optical & file table
                    VStack(spacing: 0) {
                        detailRow(title: "Optical Focal Length", value: exif.formattedFocalLength)
                        Divider().overlay(AppTheme.surfaceStroke)
                        detailRow(title: "35mm Equivalent", value: exif.formattedEquivalentFocalLength)
                        Divider().overlay(AppTheme.surfaceStroke)
                        detailRow(title: "Resolution", value: exif.formattedDimensions)
                        Divider().overlay(AppTheme.surfaceStroke)
                        detailRow(title: "Captured", value: exif.formattedDate)
                        Divider().overlay(AppTheme.surfaceStroke)
                        detailRow(title: "File Size", value: exif.formattedFileSize)
                        Divider().overlay(AppTheme.surfaceStroke)
                        detailRow(title: "Decode Pipeline", value: exif.isRaw ? "Apple CIRAWFilter (Linear P3)" : "Core Image GPU (Linear P3)")
                    }
                    .background(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(AppTheme.surface)
                            .overlay(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .strokeBorder(AppTheme.surfaceStroke, lineWidth: 1)
                            )
                    )

                    // EXIF Smart Suggestion Card
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 8) {
                            Image(systemName: suggestion.preset.symbolName)
                                .foregroundStyle(AppTheme.amberDial)
                            Text("EXIF Preset Recommendation")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(AppTheme.textPrimary)
                        }
                        Text(suggestion.reason)
                            .font(.caption)
                            .foregroundStyle(AppTheme.textSecondary)

                        if let onApplySuggestion {
                            Button {
                                onApplySuggestion()
                                dismiss()
                            } label: {
                                HStack {
                                    Image(systemName: "wand.and.sparkles")
                                    Text("Apply \(suggestion.preset.name)")
                                        .fontWeight(.semibold)
                                }
                                .font(.subheadline)
                                .foregroundStyle(.black)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                                .background(Capsule().fill(AppTheme.amberDial))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(14)
                    .background(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(AppTheme.surface)
                            .overlay(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .strokeBorder(AppTheme.amberDial.opacity(0.35), lineWidth: 1)
                            )
                    )
                }
                .padding(16)
            }
            .background(AppTheme.canvas.ignoresSafeArea())
            .navigationTitle("Shot Metadata")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                        .foregroundStyle(AppTheme.amberDial)
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private func metricTile(label: String, value: String, icon: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.caption2)
                    .foregroundStyle(AppTheme.amberDial)
                Text(label)
                    .font(.caption2)
                    .foregroundStyle(AppTheme.textSecondary)
            }
            Text(value)
                .font(.headline.monospacedDigit())
                .foregroundStyle(AppTheme.textPrimary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(AppTheme.surface)
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(AppTheme.surfaceStroke, lineWidth: 1)
                )
        )
    }

    private func detailRow(title: String, value: String) -> some View {
        HStack {
            Text(title)
                .font(.subheadline)
                .foregroundStyle(AppTheme.textSecondary)
            Spacer()
            Text(value)
                .font(.subheadline.monospacedDigit().weight(.medium))
                .foregroundStyle(AppTheme.textPrimary)
                .multilineTextAlignment(.trailing)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
    }
}
