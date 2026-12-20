import PhotosUI
import SwiftData
import SwiftUI

enum LibraryFilter: String, CaseIterable, Identifiable {
    case all = "All"
    case raw = "CR3 RAW"
    case edited = "Edited"
    case favorites = "Favorites"

    var id: String { rawValue }
}

/// Home screen photo library grid with multi-select PhotosPicker, Files CR3 importer, batch preset/paste/export dock,
/// and full-screen darkroom editor launch.
struct LibraryView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \PhotoRecord.importedAt, order: .reverse) private var photos: [PhotoRecord]

    @State private var selectedFilter: LibraryFilter = .all
    @State private var pickerItems: [PhotosPickerItem] = []
    @State private var showFileImporter: Bool = false
    @State private var isImporting: Bool = false

    @State private var isBatchMode: Bool
    @State private var selectedPhotoIDs: Set<UUID> = []

    @State private var activeEditorPhoto: PhotoRecord?
    @State private var showSettingsSheet: Bool = false
    @State private var showBatchPresetSheet: Bool = false
    @State private var batchExportJobs: [ExportJobInput]?
    @State private var showDeleteConfirm: Bool = false
    @State private var toastMessage: String?

    init(startInBatchMode: Bool = false) {
        _isBatchMode = State(initialValue: startInBatchMode)
    }

    private var filteredPhotos: [PhotoRecord] {
        photos.filter { record in
            switch selectedFilter {
            case .all: true
            case .raw: record.exifMetadata.isRaw
            case .edited: record.editParameters.isModified
            case .favorites: record.isFavorite
            }
        }
    }

    private var selectedRecords: [PhotoRecord] {
        photos.filter { selectedPhotoIDs.contains($0.uuid) }
    }

    var body: some View {
        NavigationStack {
            ZStack(alignment: .bottom) {
                VStack(spacing: 0) {
                    headerToolbar
                    filterBar

                    if isImporting {
                        HStack(spacing: 8) {
                            ProgressView().tint(AppTheme.amberDial)
                            Text("Importing & reading Canon EXIF…")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(AppTheme.textSecondary)
                        }
                        .padding(.vertical, 8)
                    }

                    if photos.isEmpty {
                        emptyLibraryState
                    } else if filteredPhotos.isEmpty {
                        ContentUnavailableView(
                            "No Matching Shots",
                            systemImage: "camera.metering.unknown",
                            description: Text("No photos match the \"\(selectedFilter.rawValue)\" filter.")
                        )
                    } else {
                        photoGrid
                    }
                }

                if isBatchMode && !selectedPhotoIDs.isEmpty {
                    batchActionDock
                } else if let toastMessage {
                    Text(toastMessage)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(AppTheme.textPrimary)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(
                            Capsule()
                                .fill(AppTheme.surfaceElevated)
                                .overlay(Capsule().strokeBorder(AppTheme.amberDial.opacity(0.45), lineWidth: 1))
                        )
                        .padding(.bottom, 16)
                }
            }
            .background(AppTheme.canvas.ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
        }
        .preferredColorScheme(.dark)
        .onAppear {
            if isBatchMode && selectedPhotoIDs.isEmpty {
                selectedPhotoIDs = Set(photos.prefix(3).map(\.uuid))
            }
        }
        .onChange(of: pickerItems) { _, newItems in
            guard !newItems.isEmpty else { return }
            Task { await importFromPhotosPicker(newItems) }
        }
        .fileImporter(
            isPresented: $showFileImporter,
            allowedContentTypes: PhotoStorageService.supportedImportTypes,
            allowsMultipleSelection: true
        ) { result in
            if case .success(let urls) = result {
                Task { await importFromFiles(urls) }
            }
        }
        .fullScreenCover(item: $activeEditorPhoto) { photo in
            PhotoEditorView(photoRecord: photo)
        }
        .sheet(isPresented: $showSettingsSheet) {
            SettingsView()
        }
        .sheet(isPresented: $showBatchPresetSheet) {
            BatchPresetSheet(targetPhotos: selectedRecords) { message in
                showToast(message)
            }
            .presentationDetents([.medium, .large])
        }
        .sheet(
            isPresented: Binding(
                get: { batchExportJobs != nil },
                set: { if !$0 { batchExportJobs = nil } }
            )
        ) {
            if let jobs = batchExportJobs {
                ExportSheetView(jobs: jobs)
                    .presentationDetents([.medium, .large])
            }
        }
        .confirmationDialog(
            "Remove \(selectedPhotoIDs.count) photo(s) from G7X Studio?",
            isPresented: $showDeleteConfirm,
            titleVisibility: .visible
        ) {
            Button("Delete Selected", role: .destructive) {
                deleteSelectedPhotos()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Deletes the copies imported into G7X Studio and their edit history. Photos in your iOS Photos library remain untouched.")
        }
    }

    // MARK: - Top Camera Header Bar

    private var headerToolbar: some View {
        HStack(spacing: 10) {
            // Brand mark with Canon-style crimson ring dot
            HStack(spacing: 8) {
                ZStack {
                    Circle()
                        .strokeBorder(AppTheme.canonRed, lineWidth: 2.2)
                        .frame(width: 28, height: 28)
                    Image(systemName: "camera.aperture")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(AppTheme.textPrimary)
                }
                VStack(alignment: .leading, spacing: 0) {
                    Text("G7X Studio")
                        .font(.headline.weight(.bold))
                        .foregroundStyle(AppTheme.textPrimary)
                    Text("1.0\" RAW & JPEG DARKROOM")
                        .font(.system(size: 9, weight: .bold, design: .monospaced))
                        .foregroundStyle(AppTheme.textMuted)
                }
            }

            Spacer()

            // Multi-select Photos library picker
            PhotosPicker(
                selection: $pickerItems,
                maxSelectionCount: 30,
                matching: .images,
                photoLibrary: .shared()
            ) {
                Image(systemName: "photo.on.rectangle.angled")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(AppTheme.textPrimary)
                    .frame(width: 34, height: 34)
                    .background(Circle().fill(AppTheme.surfaceElevated))
            }
            .accessibilityLabel("Import from Photos Library")

            // Files / SD card CR3 importer
            Button {
                showFileImporter = true
            } label: {
                Image(systemName: "folder.badge.plus")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(AppTheme.rawCyan)
                    .frame(width: 34, height: 34)
                    .background(Circle().fill(AppTheme.surfaceElevated))
            }
            .accessibilityLabel("Import CR3 or photos from Files")

            if !photos.isEmpty {
                Button {
                    isBatchMode.toggle()
                    if !isBatchMode {
                        selectedPhotoIDs.removeAll()
                    }
                    HapticsEngine.selectionTick()
                } label: {
                    Text(isBatchMode ? "Done" : "Select")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(isBatchMode ? .black : AppTheme.textPrimary)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 7)
                        .background(
                            Capsule().fill(isBatchMode ? AppTheme.amberDial : AppTheme.surfaceElevated)
                        )
                }
                .buttonStyle(.plain)
            }

            Button {
                showSettingsSheet = true
            } label: {
                Image(systemName: "gearshape.fill")
                    .font(.subheadline)
                    .foregroundStyle(AppTheme.textSecondary)
                    .frame(width: 34, height: 34)
                    .background(Circle().fill(AppTheme.surface))
            }
            .accessibilityLabel("Studio Settings")
        }
        .padding(.horizontal, 14)
        .padding(.top, 10)
        .padding(.bottom, 8)
    }

    // MARK: - Filter & Selection Strip

    private var filterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(LibraryFilter.allCases) { filter in
                    let active = selectedFilter == filter
                    Button {
                        selectedFilter = filter
                        HapticsEngine.selectionTick()
                    } label: {
                        Text(filter.rawValue)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(active ? .white : AppTheme.textSecondary)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(
                                Capsule()
                                    .fill(active ? AppTheme.canonRed : AppTheme.surface)
                            )
                    }
                    .buttonStyle(.plain)
                }

                if isBatchMode {
                    Divider().frame(height: 18)
                    Button {
                        if selectedPhotoIDs.count == filteredPhotos.count {
                            selectedPhotoIDs.removeAll()
                        } else {
                            selectedPhotoIDs = Set(filteredPhotos.map(\.uuid))
                        }
                    } label: {
                        Text(selectedPhotoIDs.count == filteredPhotos.count ? "Clear All" : "Select All (\(filteredPhotos.count))")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(AppTheme.amberDial)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(Capsule().fill(AppTheme.surfaceElevated))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 10)
        }
    }

    // MARK: - Photo Grid

    private var photoGrid: some View {
        let columns = [
            GridItem(.adaptive(minimum: 155, maximum: 240), spacing: 10)
        ]

        return ScrollView {
            LazyVGrid(columns: columns, spacing: 10) {
                ForEach(filteredPhotos, id: \.uuid) { record in
                    PhotoGridCell(
                        record: record,
                        isBatchMode: isBatchMode,
                        isSelected: selectedPhotoIDs.contains(record.uuid)
                    )
                    .onTapGesture {
                        if isBatchMode {
                            toggleSelection(record.uuid)
                        } else {
                            activeEditorPhoto = record
                        }
                    }
                    .contextMenu {
                        Button {
                            EditClipboardService.shared.copy(
                                from: record.editParameters,
                                photoName: record.originalFilename
                            )
                            showToast("Copied edits from \(record.originalFilename)")
                        } label: {
                            Label("Copy Edits", systemImage: "doc.on.doc")
                        }

                        if EditClipboardService.shared.hasCopiedEdits {
                            Button {
                                pasteEdits(onto: [record])
                            } label: {
                                Label("Paste Edits", systemImage: "doc.on.clipboard")
                            }
                        }

                        Button {
                            record.isFavorite.toggle()
                            try? modelContext.save()
                        } label: {
                            Label(
                                record.isFavorite ? "Unfavorite" : "Favorite",
                                systemImage: record.isFavorite ? "heart.slash" : "heart"
                            )
                        }

                        Divider()

                        Button(role: .destructive) {
                            PhotoStorageService.deleteFiles(
                                storedRelativePath: record.storedRelativePath,
                                thumbnailRelativePath: record.thumbnailRelativePath
                            )
                            modelContext.delete(record)
                            try? modelContext.save()
                        } label: {
                            Label("Delete", systemImage: "trash")
                        }
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.bottom, isBatchMode ? 110 : 28)
        }
    }

    // MARK: - Empty State

    private var emptyLibraryState: some View {
        ScrollView {
            VStack(spacing: 18) {
                Spacer(minLength: 28)

                ZStack {
                    Circle()
                        .fill(AppTheme.surface)
                        .frame(width: 96, height: 96)
                        .overlay(
                            Circle()
                                .strokeBorder(AppTheme.canonRed, lineWidth: 2.5)
                        )
                    Image(systemName: "camera.aperture")
                        .font(.system(size: 38, weight: .semibold))
                        .foregroundStyle(AppTheme.textPrimary)
                }

                VStack(spacing: 6) {
                    Text("Canon G7 X Mark III Darkroom")
                        .font(.title3.weight(.bold))
                        .foregroundStyle(AppTheme.textPrimary)
                    Text("20.1MP 1.0\" CMOS • 24–100mm ƒ/1.8–2.8 • 14-bit CR3 RAW & JPEG")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(AppTheme.textSecondary)
                        .multilineTextAlignment(.center)
                }

                VStack(spacing: 10) {
                    PhotosPicker(
                        selection: $pickerItems,
                        maxSelectionCount: 30,
                        matching: .images,
                        photoLibrary: .shared()
                    ) {
                        Label("Import from Photos Library", systemImage: "photo.stack.fill")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 13)
                            .background(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(AppTheme.canonRed)
                            )
                    }

                    Button {
                        showFileImporter = true
                    } label: {
                        Label("Import CR3 RAW / JPEG from Files", systemImage: "sdcard.fill")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(AppTheme.rawCyan)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 13)
                            .background(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(AppTheme.surface)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                                            .strokeBorder(AppTheme.rawCyan.opacity(0.35), lineWidth: 1)
                                    )
                            )
                    }
                    .buttonStyle(.plain)

                    Button {
                        SamplePhotoSeeder.seedSamplePhotos(in: modelContext)
                        HapticsEngine.mediumTick()
                    } label: {
                        Label("Load Sample G7X Shots", systemImage: "sparkles.rectangle.stack")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(AppTheme.amberDial)
                            .padding(.vertical, 8)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 24)
            }
            .padding(16)
        }
    }

    // MARK: - Batch Action Floating Dock

    private var batchActionDock: some View {
        VStack(spacing: 8) {
            HStack {
                Text("\(selectedPhotoIDs.count) selected")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(AppTheme.amberDial)
                Spacer()
                if EditClipboardService.shared.hasCopiedEdits {
                    Toggle(
                        "Include Crop",
                        isOn: Binding(
                            get: { EditClipboardService.shared.includeCropAndGeometryWhenPasting },
                            set: { EditClipboardService.shared.includeCropAndGeometryWhenPasting = $0 }
                        )
                    )
                    .font(.caption2)
                    .toggleStyle(.switch)
                    .tint(AppTheme.amberDial)
                    .fixedSize()
                }
            }

            HStack(spacing: 8) {
                batchDockButton(title: "Preset", symbol: "dial.low.fill") {
                    showBatchPresetSheet = true
                }

                batchDockButton(
                    title: "Paste Edits",
                    symbol: "doc.on.clipboard.fill",
                    disabled: !EditClipboardService.shared.hasCopiedEdits
                ) {
                    pasteEdits(onto: selectedRecords)
                }

                batchDockButton(title: "Export", symbol: "square.and.arrow.up", accent: AppTheme.canonRed) {
                    batchExportJobs = selectedRecords.map { rec in
                        ExportJobInput(
                            originalURL: PhotoStorageService.originalURL(for: rec.storedRelativePath),
                            originalFilename: rec.originalFilename,
                            isRaw: rec.exifMetadata.isRaw,
                            parameters: rec.editParameters
                        )
                    }
                }

                Button {
                    showDeleteConfirm = true
                } label: {
                    Image(systemName: "trash")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(AppTheme.canonRed)
                        .frame(width: 38, height: 38)
                        .background(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(AppTheme.canonRed.opacity(0.15))
                        )
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Delete selected photos")
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(AppTheme.surface.opacity(0.97))
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.14), lineWidth: 1)
                )
                .shadow(color: .black.opacity(0.55), radius: 14, y: 4)
        )
        .padding(.horizontal, 14)
        .padding(.bottom, 10)
    }

    private func batchDockButton(
        title: String,
        symbol: String,
        accent: Color? = nil,
        disabled: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: symbol)
                Text(title)
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(disabled ? AppTheme.textMuted : .white)
            .frame(maxWidth: .infinity)
            .frame(height: 38)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(accent ?? AppTheme.surfaceElevated)
            )
        }
        .buttonStyle(.plain)
        .disabled(disabled)
    }

    // MARK: - Actions

    private func toggleSelection(_ id: UUID) {
        if selectedPhotoIDs.contains(id) {
            selectedPhotoIDs.remove(id)
        } else {
            selectedPhotoIDs.insert(id)
        }
        HapticsEngine.selectionTick()
    }

    private func pasteEdits(onto targets: [PhotoRecord]) {
        guard !targets.isEmpty else { return }
        var updatedCount = 0
        for record in targets {
            guard let merged = EditClipboardService.shared.mergedParameters(onto: record.editParameters) else {
                continue
            }
            var history = record.undoHistory
            history.append(merged)
            record.editParameters = merged
            record.undoHistory = history
            let thumb = PhotoStorageService.refreshThumbnail(
                storedRelativePath: record.storedRelativePath,
                existingThumbRelative: record.thumbnailRelativePath,
                isRaw: record.exifMetadata.isRaw,
                params: merged
            )
            if let thumb { record.thumbnailRelativePath = thumb }
            updatedCount += 1
        }
        try? modelContext.save()
        HapticsEngine.mediumTick()
        showToast("Pasted edits onto \(updatedCount) photo(s)")
    }

    private func deleteSelectedPhotos() {
        let targets = selectedRecords
        for record in targets {
            PhotoStorageService.deleteFiles(
                storedRelativePath: record.storedRelativePath,
                thumbnailRelativePath: record.thumbnailRelativePath
            )
            modelContext.delete(record)
        }
        try? modelContext.save()
        selectedPhotoIDs.removeAll()
        isBatchMode = false
    }

    private func importFromPhotosPicker(_ items: [PhotosPickerItem]) async {
        isImporting = true
        var importedCount = 0

        for item in items {
            if let file = try? await item.loadTransferable(type: ImportedPhotoFile.self),
               let stored = try? PhotoStorageService.storeImportedFile(
                   from: file.fileURL,
                   preferredFilename: file.originalFilename,
                   isSecurityScoped: false
               ) {
                try? FileManager.default.removeItem(at: file.fileURL)
                let record = PhotoRecord(
                    originalFilename: stored.originalName,
                    storedRelativePath: stored.storedRelative,
                    thumbnailRelativePath: stored.thumbRelative,
                    exifMetadata: stored.exif
                )
                modelContext.insert(record)
                importedCount += 1
            } else if let rawData = try? await item.loadTransferable(type: Data.self) {
                let tempURL = FileManager.default.temporaryDirectory
                    .appendingPathComponent("\(UUID().uuidString).jpg")
                try? rawData.write(to: tempURL)
                if let stored = try? PhotoStorageService.storeImportedFile(
                    from: tempURL,
                    preferredFilename: "IMG_\(Int.random(in: 1000...9999)).JPG",
                    isSecurityScoped: false
                ) {
                    let record = PhotoRecord(
                        originalFilename: stored.originalName,
                        storedRelativePath: stored.storedRelative,
                        thumbnailRelativePath: stored.thumbRelative,
                        exifMetadata: stored.exif
                    )
                    modelContext.insert(record)
                    importedCount += 1
                }
                try? FileManager.default.removeItem(at: tempURL)
            }
        }

        try? modelContext.save()
        pickerItems.removeAll()
        isImporting = false
        if importedCount > 0 {
            showToast("Imported \(importedCount) photo(s)")
            HapticsEngine.mediumTick()
        }
    }

    private func importFromFiles(_ urls: [URL]) async {
        isImporting = true
        var importedCount = 0
        for url in urls {
            if let stored = try? PhotoStorageService.storeImportedFile(
                from: url,
                preferredFilename: url.lastPathComponent,
                isSecurityScoped: true
            ) {
                let record = PhotoRecord(
                    originalFilename: stored.originalName,
                    storedRelativePath: stored.storedRelative,
                    thumbnailRelativePath: stored.thumbRelative,
                    exifMetadata: stored.exif
                )
                modelContext.insert(record)
                importedCount += 1
            }
        }
        try? modelContext.save()
        isImporting = false
        if importedCount > 0 {
            showToast("Imported \(importedCount) file(s)")
            HapticsEngine.mediumTick()
        }
    }

    private func showToast(_ text: String) {
        toastMessage = text
        Task {
            try? await Task.sleep(for: .seconds(2.6))
            if self.toastMessage == text {
                self.toastMessage = nil
            }
        }
    }
}

private struct PhotoGridCell: View {
    let record: PhotoRecord
    let isBatchMode: Bool
    let isSelected: Bool

    var body: some View {
        let exif = record.exifMetadata
        ZStack(alignment: .bottomLeading) {
            Group {
                if let thumbURL = PhotoStorageService.thumbnailURL(for: record.thumbnailRelativePath),
                   let uiImage = UIImage(contentsOfFile: thumbURL.path) {
                    Image(uiImage: uiImage)
                        .resizable()
                        .scaledToFill()
                } else {
                    Rectangle()
                        .fill(AppTheme.surface)
                        .overlay(
                            Image(systemName: "photo")
                                .foregroundStyle(AppTheme.textMuted)
                        )
                }
            }
            .frame(minWidth: 0, maxWidth: .infinity)
            .frame(height: 132)
            .clipped()

            // Bottom subtle dark vignette gradient for legible EXIF strip
            LinearGradient(
                colors: [.clear, Color.black.opacity(0.78)],
                startPoint: .center,
                endPoint: .bottom
            )
            .frame(height: 54)

            // Top badges
            VStack {
                HStack(spacing: 5) {
                    Text(exif.formatBadge)
                        .font(.system(size: 9, weight: .bold, design: .monospaced))
                        .foregroundStyle(exif.isRaw ? .black : AppTheme.textPrimary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(
                            Capsule().fill(exif.isRaw ? AppTheme.rawCyan : Color.black.opacity(0.65))
                        )

                    if record.editParameters.isModified {
                        Circle()
                            .fill(AppTheme.amberDial)
                            .frame(width: 7, height: 7)
                    }

                    Spacer()

                    if isBatchMode {
                        Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                            .font(.title3)
                            .foregroundStyle(isSelected ? AppTheme.amberDial : .white.opacity(0.85))
                            .shadow(radius: 2)
                    } else if record.isFavorite {
                        Image(systemName: "heart.fill")
                            .font(.caption)
                            .foregroundStyle(AppTheme.canonRed)
                    }
                }
                .padding(7)
                Spacer()
            }

            // Bottom shooting metadata strip
            HStack {
                Text("\(exif.formattedEquivalentFocalLength) • \(exif.formattedAperture) • \(exif.formattedISO)")
                    .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(Color.white.opacity(0.9))
                    .lineLimit(1)
                Spacer()
            }
            .padding(.horizontal, 7)
            .padding(.bottom, 6)
        }
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(
                    isBatchMode && isSelected ? AppTheme.amberDial : AppTheme.surfaceStroke,
                    lineWidth: isBatchMode && isSelected ? 2.2 : 1
                )
        )
    }
}
