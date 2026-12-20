import SwiftUI

/// Full-resolution single or batch exporter supporting JPEG, HEIC, and PNG with quality slider, EXIF preservation,
/// Save to Photos, and iOS Share Sheet.
struct ExportSheetView: View {
    let jobs: [ExportJobInput]

    @Environment(\.dismiss) private var dismiss

    @State private var selectedFormat: ExportFormat = .jpeg
    @State private var qualityPercent: Double = 92.0
    @State private var isExporting: Bool = false
    @State private var progressCompleted: Int = 0
    @State private var statusMessage: String?
    @State private var errorMessage: String?
    @State private var shareGroup: ShareableURLGroup?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    // Summary header
                    HStack(spacing: 12) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(AppTheme.canonRed.opacity(0.18))
                                .frame(width: 46, height: 46)
                            Image(systemName: jobs.count > 1 ? "square.stack.3d.up.fill" : "square.and.arrow.up")
                                .font(.title3.weight(.semibold))
                                .foregroundStyle(AppTheme.canonRed)
                        }
                        VStack(alignment: .leading, spacing: 3) {
                            Text(jobs.count == 1 ? "Full-Resolution Export" : "Batch Export (\(jobs.count) Photos)")
                                .font(.headline)
                                .foregroundStyle(AppTheme.textPrimary)
                            Text("Tiled GPU render • Display P3 • Keeps Canon EXIF")
                                .font(.caption)
                                .foregroundStyle(AppTheme.textSecondary)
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

                    // Format selector
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Format")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(AppTheme.textPrimary)

                        Picker("Export Format", selection: $selectedFormat) {
                            ForEach(ExportFormat.allCases) { fmt in
                                Text(fmt.rawValue).tag(fmt)
                            }
                        }
                        .pickerStyle(.segmented)

                        Text(formatDescription)
                            .font(.caption)
                            .foregroundStyle(AppTheme.textSecondary)
                    }
                    .padding(14)
                    .background(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(AppTheme.surface)
                    )

                    // Quality slider (for JPEG & HEIC)
                    if selectedFormat.supportsQualitySlider {
                        VStack(alignment: .leading, spacing: 8) {
                            CameraSliderRow(
                                title: "Compression Quality",
                                symbol: "dial.medium.fill",
                                value: $qualityPercent,
                                range: 15...100,
                                defaultValue: 92,
                                step: 1,
                                format: "%.0f",
                                unitSuffix: "%",
                                accentColor: AppTheme.amberDial
                            )
                            Text("Higher values preserve fine 20.1MP Canon sensor micro-contrast; 85–95% balances quality and file size.")
                                .font(.caption2)
                                .foregroundStyle(AppTheme.textMuted)
                        }
                        .padding(14)
                        .background(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .fill(AppTheme.surface)
                        )
                    }

                    // EXIF metadata preservation badge
                    HStack(spacing: 10) {
                        Image(systemName: "checkmark.shield.fill")
                            .foregroundStyle(.green)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("EXIF Metadata Preserved")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(AppTheme.textPrimary)
                            Text("Camera model, lens, ISO, shutter, aperture, focal length, and capture date are embedded in the exported file.")
                                .font(.caption2)
                                .foregroundStyle(AppTheme.textSecondary)
                        }
                    }
                    .padding(12)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(AppTheme.surface)
                            .overlay(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .strokeBorder(Color.green.opacity(0.25), lineWidth: 1)
                            )
                    )

                    if isExporting {
                        HStack(spacing: 10) {
                            ProgressView()
                                .tint(AppTheme.amberDial)
                            Text("Rendering \(progressCompleted + 1) of \(jobs.count) at full resolution…")
                                .font(.subheadline)
                                .foregroundStyle(AppTheme.textPrimary)
                        }
                        .padding(.vertical, 6)
                    }

                    if let statusMessage {
                        Label(statusMessage, systemImage: "checkmark.circle.fill")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.green)
                    }

                    if let errorMessage {
                        Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                            .font(.caption)
                            .foregroundStyle(AppTheme.canonRed)
                    }

                    // Action buttons
                    VStack(spacing: 12) {
                        Button {
                            Task { await performExport(saveToPhotos: true) }
                        } label: {
                            HStack {
                                Image(systemName: "photo.badge.arrow.down.fill")
                                Text(jobs.count == 1 ? "Save to Photos" : "Save \(jobs.count) Photos to Library")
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
                        .disabled(isExporting || jobs.isEmpty)

                        Button {
                            Task { await performExport(saveToPhotos: false) }
                        } label: {
                            HStack {
                                Image(systemName: "square.and.arrow.up")
                                Text(jobs.count == 1 ? "Share / Save to Files…" : "Share \(jobs.count) Files…")
                                    .fontWeight(.semibold)
                            }
                            .font(.subheadline)
                            .foregroundStyle(AppTheme.textPrimary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(AppTheme.surfaceElevated)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                                            .strokeBorder(AppTheme.surfaceStroke, lineWidth: 1)
                                    )
                            )
                        }
                        .disabled(isExporting || jobs.isEmpty)
                    }
                }
                .padding(16)
            }
            .background(AppTheme.canvas.ignoresSafeArea())
            .navigationTitle("Export")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Close") { dismiss() }
                        .foregroundStyle(AppTheme.amberDial)
                }
            }
            .sheet(item: $shareGroup) { group in
                ActivityShareSheet(activityItems: group.urls)
            }
        }
        .preferredColorScheme(.dark)
    }

    private var formatDescription: String {
        switch selectedFormat {
        case .jpeg:
            "Universal compatibility across social apps, web, and devices."
        case .heic:
            "High-efficiency Apple format (~45% smaller than JPEG at equivalent visual quality)."
        case .png:
            "Lossless 8-bit/channel compression with zero generation loss."
        }
    }

    private func performExport(saveToPhotos: Bool) async {
        isExporting = true
        progressCompleted = 0
        statusMessage = nil
        errorMessage = nil

        let fmt = selectedFormat
        let quality = qualityPercent / 100.0
        let inputs = jobs

        do {
            var exportedURLs: [URL] = []
            for (index, item) in inputs.enumerated() {
                progressCompleted = index
                let url = try await Task.detached(priority: .userInitiated) {
                    try PhotoExportService.exportPhoto(item, format: fmt, quality: quality)
                }.value
                exportedURLs.append(url)
            }

            if saveToPhotos {
                try await PhotoExportService.saveToPhotosLibrary(fileURLs: exportedURLs)
                statusMessage = exportedURLs.count == 1
                    ? "Saved full-resolution \(fmt.rawValue) to Photos."
                    : "Saved \(exportedURLs.count) full-resolution photos to Photos."
                HapticsEngine.mediumTick()
            } else {
                shareGroup = ShareableURLGroup(urls: exportedURLs)
                statusMessage = "Prepared \(exportedURLs.count) exported file(s)."
            }
        } catch {
            errorMessage = error.localizedDescription
        }

        isExporting = false
    }
}
