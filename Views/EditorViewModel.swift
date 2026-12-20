import CoreGraphics
import CoreImage
import Foundation
import Observation
import SwiftData

enum EditorToolTab: String, CaseIterable, Identifiable, Sendable {
    case light
    case color
    case detail
    case effects
    case crop
    case presets

    var id: String { rawValue }

    var title: String {
        switch self {
        case .light: "Light"
        case .color: "Color"
        case .detail: "Detail"
        case .effects: "Effects"
        case .crop: "Crop"
        case .presets: "Presets"
        }
    }

    var symbol: String {
        switch self {
        case .light: "sun.max.fill"
        case .color: "paintpalette.fill"
        case .detail: "sparkle.magnifyingglass"
        case .effects: "camera.filters"
        case .crop: "crop.rotate"
        case .presets: "dial.low.fill"
        }
    }
}

/// Dedicated background render actor caching the decoded preview CIImage so slider drags render on Metal at 60fps.
actor PreviewRenderActor {
    private var cachedURL: URL?
    private var cachedIsRaw: Bool = false
    private var cachedRawKey: String = ""
    private var cachedBaseCI: CIImage?
    private var cachedThumbCI: CIImage?

    private func rawKey(for params: EditParameters, isRaw: Bool) -> String {
        guard isRaw else { return "bitmap" }
        let lnr = Int((params.luminanceNoiseReduction / 5.0).rounded())
        let cnr = Int((params.colorNoiseReduction / 5.0).rounded())
        let shp = Int((params.sharpness / 5.0).rounded())
        return "raw_\(lnr)_\(cnr)_\(shp)"
    }

    func loadOriginalPreview(url: URL, isRaw: Bool) -> CGImage? {
        guard let base = CoreImagePipeline.shared.loadPreviewCIImage(
            from: url,
            isRaw: isRaw,
            params: .neutral,
            maxDimension: 1500
        ) else {
            return nil
        }
        cachedURL = url
        cachedIsRaw = isRaw
        cachedRawKey = rawKey(for: .neutral, isRaw: isRaw)
        cachedBaseCI = base

        let scale = min(1.0, 220.0 / max(1.0, max(base.extent.width, base.extent.height)))
        cachedThumbCI = base.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        return CoreImagePipeline.shared.renderPreviewCGImage(from: base)
    }

    func renderEdited(
        url: URL,
        isRaw: Bool,
        params: EditParameters,
        includeUncroppedFrame: Bool
    ) -> (finalImage: CGImage?, uncroppedImage: CGImage?, histogram: HistogramData) {
        let key = rawKey(for: params, isRaw: isRaw)
        let baseCI: CIImage
        if cachedURL == url, cachedIsRaw == isRaw, cachedRawKey == key, let existing = cachedBaseCI {
            baseCI = existing
        } else {
            guard let loaded = CoreImagePipeline.shared.loadPreviewCIImage(
                from: url,
                isRaw: isRaw,
                params: params,
                maxDimension: 1500
            ) else {
                return (nil, nil, .empty)
            }
            cachedURL = url
            cachedIsRaw = isRaw
            cachedRawKey = key
            cachedBaseCI = loaded
            if cachedThumbCI == nil {
                let scale = min(1.0, 220.0 / max(1.0, max(loaded.extent.width, loaded.extent.height)))
                cachedThumbCI = loaded.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
            }
            baseCI = loaded
        }

        let editedCI = CoreImagePipeline.shared.applyEdits(params, to: baseCI, isRawSource: isRaw)
        let finalCG = CoreImagePipeline.shared.renderPreviewCGImage(from: editedCI)
        let histogram = finalCG.map(HistogramAnalyzer.compute) ?? .empty

        var uncroppedCG: CGImage? = nil
        if includeUncroppedFrame {
            var noCrop = params
            noCrop.cropRect = .full
            let uncroppedCI = CoreImagePipeline.shared.applyEdits(noCrop, to: baseCI, isRawSource: isRaw)
            uncroppedCG = CoreImagePipeline.shared.renderPreviewCGImage(from: uncroppedCI)
        }

        return (finalCG, uncroppedCG, histogram)
    }

    func renderPresetThumbnails(url: URL, isRaw: Bool, presets: [PhotoPreset]) -> [String: CGImage] {
        if cachedThumbCI == nil {
            _ = loadOriginalPreview(url: url, isRaw: isRaw)
        }
        guard let miniCI = cachedThumbCI else { return [:] }
        var map: [String: CGImage] = [:]
        for preset in presets {
            let ci = CoreImagePipeline.shared.applyEdits(preset.parameters, to: miniCI, isRawSource: isRaw)
            if let cg = CoreImagePipeline.shared.renderPreviewCGImage(from: ci) {
                map[preset.id] = cg
            }
        }
        return map
    }
}

@MainActor
@Observable
final class EditorViewModel {
    let photoRecord: PhotoRecord
    let originalURL: URL
    let exif: ExifMetadata
    let exifSuggestion: PresetSuggestion

    var selectedTab: EditorToolTab
    var selectedHSLChannel: HSLColorChannel = .orange
    var parameters: EditParameters

    var undoStack: [EditParameters]
    var redoStack: [EditParameters] = []

    var renderedCGImage: CGImage?
    var uncroppedCGImage: CGImage?
    var originalCGImage: CGImage?
    var histogram: HistogramData = .empty
    var presetThumbnails: [String: CGImage] = [:]

    var showHistogram: Bool = true
    var isHoldingBeforePreview: Bool = false
    var isAISuggestLoading: Bool = false
    var statusBannerMessage: String?

    /// Anchor target parameters when dragging the 0-100% Preset Strength slider
    private var presetTargetParameters: EditParameters?

    private let renderActor = PreviewRenderActor()
    private var renderGeneration: UInt64 = 0
    private var activeRenderTask: Task<Void, Never>?

    init(photoRecord: PhotoRecord, initialTab: EditorToolTab = .light) {
        self.photoRecord = photoRecord
        self.originalURL = PhotoStorageService.originalURL(for: photoRecord.storedRelativePath)
        self.exif = photoRecord.exifMetadata
        self.exifSuggestion = PresetCatalog.suggestPreset(for: photoRecord.exifMetadata)
        self.selectedTab = initialTab

        let currentParams = photoRecord.editParameters
        self.parameters = currentParams

        let savedHistory = photoRecord.undoHistory
        if savedHistory.isEmpty {
            self.undoStack = [currentParams]
        } else if savedHistory.last == currentParams {
            self.undoStack = savedHistory
        } else {
            self.undoStack = savedHistory + [currentParams]
        }

        if let activeID = currentParams.activePresetID,
           let preset = PresetCatalog.preset(withID: activeID) {
            self.presetTargetParameters = preset.parameters
        }
    }

    var canUndo: Bool { undoStack.count > 1 }
    var canRedo: Bool { !redoStack.isEmpty }

    var uncroppedAspectRatio: CGFloat {
        if let cg = uncroppedCGImage ?? renderedCGImage ?? originalCGImage, cg.height > 0 {
            return CGFloat(cg.width) / CGFloat(cg.height)
        }
        return 1.5
    }

    func startInitialLoad(userPresets: [PhotoPreset]) {
        let url = originalURL
        let isRaw = exif.isRaw
        let allPresets = PresetCatalog.builtInPresets + userPresets
        let snapParams = parameters
        let wantsUncropped = (selectedTab == .crop)

        Task {
            let orig = await renderActor.loadOriginalPreview(url: url, isRaw: isRaw)
            self.originalCGImage = orig

            let initialOutput = await renderActor.renderEdited(
                url: url,
                isRaw: isRaw,
                params: snapParams,
                includeUncroppedFrame: wantsUncropped
            )
            if let cg = initialOutput.finalImage {
                self.renderedCGImage = cg
            }
            if let uncropped = initialOutput.uncroppedImage {
                self.uncroppedCGImage = uncropped
            }
            self.histogram = initialOutput.histogram

            let thumbs = await renderActor.renderPresetThumbnails(url: url, isRaw: isRaw, presets: allPresets)
            self.presetThumbnails = thumbs
        }
    }

    func refreshPresetThumbnails(userPresets: [PhotoPreset]) {
        let url = originalURL
        let isRaw = exif.isRaw
        let allPresets = PresetCatalog.builtInPresets + userPresets
        Task {
            let thumbs = await renderActor.renderPresetThumbnails(url: url, isRaw: isRaw, presets: allPresets)
            self.presetThumbnails = thumbs
        }
    }

    func scheduleRender(immediate: Bool = false) {
        renderGeneration &+= 1
        let generation = renderGeneration
        let snapParams = parameters
        let url = originalURL
        let isRaw = exif.isRaw
        let wantsUncropped = (selectedTab == .crop)

        activeRenderTask?.cancel()
        activeRenderTask = Task {
            if !immediate {
                try? await Task.sleep(for: .milliseconds(12))
            }
            if Task.isCancelled || generation != self.renderGeneration { return }

            let output = await renderActor.renderEdited(
                url: url,
                isRaw: isRaw,
                params: snapParams,
                includeUncroppedFrame: wantsUncropped
            )
            if Task.isCancelled || generation != self.renderGeneration { return }

            if let cg = output.finalImage {
                self.renderedCGImage = cg
            }
            if let uncropped = output.uncroppedImage {
                self.uncroppedCGImage = uncropped
            }
            self.histogram = output.histogram
        }
    }

    // MARK: - Undo / Redo & Persistence

    func commitCheckpoint(in context: ModelContext? = nil) {
        if undoStack.last != parameters {
            undoStack.append(parameters)
            if undoStack.count > 50 {
                undoStack.removeFirst(undoStack.count - 50)
            }
            redoStack.removeAll()
        }
        persistToRecord(in: context, refreshThumb: false)
    }

    func undo(in context: ModelContext? = nil) {
        guard undoStack.count > 1 else { return }
        let current = undoStack.removeLast()
        redoStack.append(current)
        if let previous = undoStack.last {
            parameters = previous
            scheduleRender(immediate: true)
            persistToRecord(in: context, refreshThumb: false)
            HapticsEngine.lightTick()
        }
    }

    func redo(in context: ModelContext? = nil) {
        guard let next = redoStack.popLast() else { return }
        undoStack.append(next)
        parameters = next
        scheduleRender(immediate: true)
        persistToRecord(in: context, refreshThumb: false)
        HapticsEngine.lightTick()
    }

    func resetAll(in context: ModelContext? = nil) {
        guard parameters.isModified else { return }
        parameters = .neutral
        presetTargetParameters = nil
        scheduleRender(immediate: true)
        commitCheckpoint(in: context)
        showBanner("Reset to original")
        HapticsEngine.mediumTick()
    }

    func persistToRecord(in context: ModelContext?, refreshThumb: Bool) {
        photoRecord.editParameters = parameters
        photoRecord.undoHistory = undoStack
        if refreshThumb {
            let storedPath = photoRecord.storedRelativePath
            let existingThumb = photoRecord.thumbnailRelativePath
            let isRaw = exif.isRaw
            let snap = parameters
            let newThumb = PhotoStorageService.refreshThumbnail(
                storedRelativePath: storedPath,
                existingThumbRelative: existingThumb,
                isRaw: isRaw,
                params: snap
            )
            if let newThumb {
                photoRecord.thumbnailRelativePath = newThumb
            }
        }
        try? context?.save()
    }

    // MARK: - Presets, Auto-Enhance, Copy/Paste & Optional Gemini AI

    func applyPreset(_ preset: PhotoPreset, targetOverride: EditParameters? = nil, strength: Double = 100.0, in context: ModelContext? = nil) {
        var target = targetOverride ?? preset.parameters
        target.activePresetID = preset.id
        presetTargetParameters = target
        parameters = EditParameters.blended(
            from: .neutral,
            toward: target,
            strengthPercent: strength,
            preservingGeometryFrom: parameters
        )
        scheduleRender(immediate: true)
        commitCheckpoint(in: context)
        HapticsEngine.mediumTick()
    }

    func updatePresetStrength(_ newStrength: Double, userPresets: [PhotoPreset], onEnded: Bool, in context: ModelContext? = nil) {
        if presetTargetParameters == nil,
           let id = parameters.activePresetID,
           let preset = PresetCatalog.preset(withID: id, userPresets: userPresets) {
            presetTargetParameters = preset.parameters
        }
        guard let target = presetTargetParameters else { return }
        parameters = EditParameters.blended(
            from: .neutral,
            toward: target,
            strengthPercent: newStrength,
            preservingGeometryFrom: parameters
        )
        scheduleRender()
        if onEnded {
            commitCheckpoint(in: context)
        }
    }

    func applyExifSuggestedPreset(in context: ModelContext? = nil) {
        applyPreset(
            exifSuggestion.preset,
            targetOverride: exifSuggestion.tunedParameters,
            strength: 100.0,
            in: context
        )
        showBanner("Applied \(exifSuggestion.preset.name) from EXIF")
    }

    func applyAutoEnhance(in context: ModelContext? = nil) {
        guard let sourceCG = originalCGImage ?? renderedCGImage else { return }
        parameters = HistogramAnalyzer.autoEnhanceParameters(
            for: sourceCG,
            preserving: parameters,
            exif: exif
        )
        presetTargetParameters = nil
        scheduleRender(immediate: true)
        commitCheckpoint(in: context)
        showBanner("Auto-Enhanced tone & color")
        HapticsEngine.mediumTick()
    }

    func applyAspectRatio(_ aspect: CropAspectPreset, transpose: Bool? = nil, in context: ModelContext? = nil) {
        let shouldTranspose = transpose ?? parameters.cropTranspose
        parameters.cropAspect = aspect
        parameters.cropTranspose = shouldTranspose

        if let rawRatio = aspect.aspectRatio {
            let desired = shouldTranspose ? (1.0 / rawRatio) : rawRatio
            let imgRatio = Double(max(0.1, uncroppedAspectRatio))
            // Normalized W/H so that (W * imgRatio) / H == desired
            let normWH = desired / imgRatio
            let newW: Double
            let newH: Double
            if normWH >= 1.0 {
                newW = 1.0
                newH = min(1.0, 1.0 / normWH)
            } else {
                newH = 1.0
                newW = min(1.0, normWH)
            }
            parameters.cropRect = NormalizedCropRect(
                x: (1.0 - newW) * 0.5,
                y: (1.0 - newH) * 0.5,
                width: newW,
                height: newH
            ).clamped()
        } else {
            parameters.cropRect = .full
        }

        scheduleRender(immediate: true)
        commitCheckpoint(in: context)
        HapticsEngine.selectionTick()
    }

    func runGeminiAISuggest(in context: ModelContext? = nil) async throws {
        guard let sourceCG = originalCGImage ?? renderedCGImage else {
            throw GeminiAIError.previewEncodingFailed
        }
        isAISuggestLoading = true
        defer { isAISuggestLoading = false }

        let suggestion = try await GeminiAIService.requestSliderSuggestion(
            unprocessedPreviewCGImage: sourceCG,
            exif: exif,
            preservingGeometryFrom: parameters
        )
        parameters = suggestion.parameters
        presetTargetParameters = nil
        scheduleRender(immediate: true)
        commitCheckpoint(in: context)
        showBanner("AI Suggest: \(suggestion.summary)")
        HapticsEngine.mediumTick()
    }

    func showBanner(_ text: String) {
        statusBannerMessage = text
        Task {
            try? await Task.sleep(for: .seconds(2.8))
            if self.statusBannerMessage == text {
                self.statusBannerMessage = nil
            }
        }
    }
}
