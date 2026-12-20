import SwiftData
import SwiftUI

/// Full-screen GPU-accelerated dark camera darkroom editor for G7X Studio.
struct PhotoEditorView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \UserPresetRecord.createdAt, order: .reverse) private var userPresetRecords: [UserPresetRecord]

    @State private var viewModel: EditorViewModel
    @State private var showExifSheet: Bool
    @State private var showExportSheet: Bool
    @State private var showSettingsSheet: Bool = false
    @State private var showSavePresetAlert: Bool = false
    @State private var newPresetName: String = ""
    @State private var aiAlertTitle: String = ""
    @State private var showAIAlert: Bool = false
    @State private var aiAlertMessage: String = ""
    @State private var aiMissingKeyPrompt: Bool = false
    @AppStorage("g7x_has_acknowledged_ai_privacy") private var acknowledgedAIPrivacy: Bool = false
    @State private var showAIPrivacyConfirm: Bool = false

    @State private var zoomScale: CGFloat = 1.0
    @State private var lastZoomScale: CGFloat = 1.0

    init(
        photoRecord: PhotoRecord,
        initialTab: EditorToolTab = .light,
        openExifOnAppear: Bool = false,
        openExportOnAppear: Bool = false
    ) {
        _viewModel = State(initialValue: EditorViewModel(photoRecord: photoRecord, initialTab: initialTab))
        _showExifSheet = State(initialValue: openExifOnAppear)
        _showExportSheet = State(initialValue: openExportOnAppear)
    }

    private var userPresets: [PhotoPreset] {
        userPresetRecords.map(\.asPhotoPreset)
    }

    var body: some View {
        VStack(spacing: 0) {
            topHUDBar
            quickAssistStrip
            photoViewport
            toolPanelContainer
            bottomToolTabBar
        }
        .background(AppTheme.canvas.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .onAppear {
            viewModel.startInitialLoad(userPresets: userPresets)
        }
        .onChange(of: userPresetRecords.count) { _, _ in
            viewModel.refreshPresetThumbnails(userPresets: userPresets)
        }
        .sheet(isPresented: $showExifSheet) {
            ExifInfoSheet(
                filename: viewModel.photoRecord.originalFilename,
                exif: viewModel.exif,
                suggestion: viewModel.exifSuggestion,
                onApplySuggestion: {
                    viewModel.applyExifSuggestedPreset(in: modelContext)
                }
            )
            .presentationDetents([.medium, .large])
        }
        .sheet(isPresented: $showExportSheet) {
            ExportSheetView(
                jobs: [
                    ExportJobInput(
                        originalURL: viewModel.originalURL,
                        originalFilename: viewModel.photoRecord.originalFilename,
                        isRaw: viewModel.exif.isRaw,
                        parameters: viewModel.parameters
                    )
                ]
            )
            .presentationDetents([.medium, .large])
        }
        .sheet(isPresented: $showSettingsSheet) {
            SettingsView()
        }
        .alert("Save Custom Preset", isPresented: $showSavePresetAlert) {
            TextField("Preset Name (e.g. G7X Street Warm)", text: $newPresetName)
            Button("Cancel", role: .cancel) { newPresetName = "" }
            Button("Save") {
                saveCustomPreset()
            }
        } message: {
            Text("Saves your current tone, color, HSL, detail, and effects sliders as a reusable preset.")
        }
        .alert("AI Suggest Privacy Note", isPresented: $showAIPrivacyConfirm) {
            Button("Cancel", role: .cancel) {}
            Button("Send Preview & Suggest") {
                acknowledgedAIPrivacy = true
                triggerAISuggest()
            }
        } message: {
            Text("AI Suggest sends ONLY a downscaled 768px JPEG preview (stripped of GPS & filename) plus ISO, shutter, aperture, and focal length to the Gemini API. Your original photo never leaves your iPhone.")
        }
        .alert(aiAlertTitle, isPresented: $showAIAlert) {
            if aiMissingKeyPrompt {
                Button("Open Settings") { showSettingsSheet = true }
                Button("Cancel", role: .cancel) {}
            } else {
                Button("OK", role: .cancel) {}
            }
        } message: {
            Text(aiAlertMessage)
        }
    }

    // MARK: - Top Camera Viewfinder HUD

    private var topHUDBar: some View {
        HStack(spacing: 12) {
            Button {
                viewModel.persistToRecord(in: modelContext, refreshThumb: true)
                dismiss()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "chevron.left")
                        .font(.subheadline.weight(.bold))
                    Text("Library")
                        .font(.subheadline.weight(.medium))
                }
                .foregroundStyle(AppTheme.textPrimary)
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(Capsule().fill(AppTheme.surfaceElevated))
            }
            .buttonStyle(.plain)

            Spacer()

            // Undo / Redo Stack Controls
            HStack(spacing: 4) {
                Button {
                    viewModel.undo(in: modelContext)
                } label: {
                    Image(systemName: "arrow.uturn.backward")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(viewModel.canUndo ? AppTheme.textPrimary : AppTheme.textMuted.opacity(0.45))
                        .frame(width: 32, height: 32)
                }
                .disabled(!viewModel.canUndo)
                .accessibilityLabel("Undo")

                Button {
                    viewModel.redo(in: modelContext)
                } label: {
                    Image(systemName: "arrow.uturn.forward")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(viewModel.canRedo ? AppTheme.textPrimary : AppTheme.textMuted.opacity(0.45))
                        .frame(width: 32, height: 32)
                }
                .disabled(!viewModel.canRedo)
                .accessibilityLabel("Redo")
            }
            .background(Capsule().fill(AppTheme.surface))

            Button {
                viewModel.showHistogram.toggle()
                HapticsEngine.selectionTick()
            } label: {
                Image(systemName: "chart.bar.xaxis")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(viewModel.showHistogram ? AppTheme.amberDial : AppTheme.textSecondary)
                    .frame(width: 32, height: 32)
                    .background(Circle().fill(AppTheme.surface))
            }
            .accessibilityLabel("Toggle live histogram")

            Button {
                showExifSheet = true
            } label: {
                Image(systemName: "info.circle")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(AppTheme.textPrimary)
                    .frame(width: 32, height: 32)
                    .background(Circle().fill(AppTheme.surface))
            }
            .accessibilityLabel("EXIF camera metadata")

            Menu {
                Button {
                    EditClipboardService.shared.copy(
                        from: viewModel.parameters,
                        photoName: viewModel.photoRecord.originalFilename
                    )
                    viewModel.showBanner("Copied edits to clipboard")
                    HapticsEngine.lightTick()
                } label: {
                    Label("Copy Edits", systemImage: "doc.on.doc")
                }

                if EditClipboardService.shared.hasCopiedEdits {
                    Button {
                        if let merged = EditClipboardService.shared.mergedParameters(onto: viewModel.parameters) {
                            viewModel.parameters = merged
                            viewModel.scheduleRender(immediate: true)
                            viewModel.commitCheckpoint(in: modelContext)
                            viewModel.showBanner("Pasted edits")
                            HapticsEngine.mediumTick()
                        }
                    } label: {
                        Label("Paste Edits", systemImage: "doc.on.clipboard.fill")
                    }
                }

                Button {
                    viewModel.photoRecord.isFavorite.toggle()
                    try? modelContext.save()
                    HapticsEngine.lightTick()
                } label: {
                    Label(
                        viewModel.photoRecord.isFavorite ? "Unfavorite" : "Mark Favorite",
                        systemImage: viewModel.photoRecord.isFavorite ? "heart.slash" : "heart"
                    )
                }

                Button {
                    showSettingsSheet = true
                } label: {
                    Label("Studio Settings & AI Key", systemImage: "gearshape")
                }

                Divider()

                Button(role: .destructive) {
                    viewModel.resetAll(in: modelContext)
                } label: {
                    Label("Reset All Edits", systemImage: "arrow.counterclockwise")
                }
                .disabled(!viewModel.parameters.isModified)
            } label: {
                Image(systemName: "ellipsis.circle")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(AppTheme.textPrimary)
                    .frame(width: 32, height: 32)
                    .background(Circle().fill(AppTheme.surface))
            }
            .accessibilityLabel("More edit actions")

            Button {
                viewModel.persistToRecord(in: modelContext, refreshThumb: true)
                showExportSheet = true
            } label: {
                Image(systemName: "square.and.arrow.up")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(.white)
                    .frame(width: 34, height: 32)
                    .background(Capsule().fill(AppTheme.canonRed))
            }
            .accessibilityLabel("Export full-resolution photo")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    // MARK: - Quick Assist Strip (Auto-Enhance, EXIF Smart Preset, Optional AI Suggest)

    private var quickAssistStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                // Format & EXIF badge
                Button {
                    showExifSheet = true
                } label: {
                    HStack(spacing: 5) {
                        Text(viewModel.exif.formatBadge)
                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                            .foregroundStyle(viewModel.exif.isRaw ? AppTheme.rawCyan : AppTheme.amberDial)
                        Text(viewModel.exif.compactShootingStrip)
                            .font(.system(size: 10, weight: .medium, design: .monospaced))
                            .foregroundStyle(AppTheme.textSecondary)
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(
                        Capsule()
                            .fill(AppTheme.surface)
                            .overlay(Capsule().strokeBorder(AppTheme.surfaceStroke, lineWidth: 0.8))
                    )
                }
                .buttonStyle(.plain)

                // Auto-Enhance button
                Button {
                    viewModel.applyAutoEnhance(in: modelContext)
                } label: {
                    Label("Auto", systemImage: "wand.and.stars")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(AppTheme.textPrimary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(
                            Capsule()
                                .fill(AppTheme.surfaceElevated)
                                .overlay(Capsule().strokeBorder(AppTheme.surfaceStroke, lineWidth: 0.8))
                        )
                }
                .buttonStyle(.plain)

                // EXIF Smart Suggestion chip
                Button {
                    viewModel.applyExifSuggestedPreset(in: modelContext)
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: viewModel.exifSuggestion.preset.symbolName)
                        Text("Suggest: \(viewModel.exifSuggestion.preset.name)")
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(AppTheme.amberDial)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(
                        Capsule()
                            .fill(AppTheme.amberDial.opacity(0.14))
                            .overlay(Capsule().strokeBorder(AppTheme.amberDial.opacity(0.32), lineWidth: 0.8))
                    )
                }
                .buttonStyle(.plain)

                // Optional Gemini AI Suggest button
                Button {
                    handleAISuggestTap()
                } label: {
                    HStack(spacing: 4) {
                        if viewModel.isAISuggestLoading {
                            ProgressView()
                                .controlSize(.mini)
                                .tint(AppTheme.rawCyan)
                        } else {
                            Image(systemName: "sparkles")
                        }
                        Text("AI Suggest")
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(AppTheme.rawCyan)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(
                        Capsule()
                            .fill(AppTheme.rawCyan.opacity(0.13))
                            .overlay(Capsule().strokeBorder(AppTheme.rawCyan.opacity(0.30), lineWidth: 0.8))
                    )
                }
                .buttonStyle(.plain)
                .disabled(viewModel.isAISuggestLoading)
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 6)
        }
    }

    // MARK: - Live GPU Viewfinder Viewport (with Press-and-Hold Before/After & Histogram)

    private var photoViewport: some View {
        ZStack {
            Color.black

            if viewModel.selectedTab == .crop {
                // Crop mode shows full uncropped oriented preview with interactive rule-of-thirds overlay
                if let cg = viewModel.uncroppedCGImage ?? viewModel.renderedCGImage {
                    ZStack {
                        Image(decorative: cg, scale: 1.0)
                            .resizable()
                            .scaledToFit()

                        CropOverlayView(
                            cropRect: Binding(
                                get: { viewModel.parameters.cropRect },
                                set: { newRect in
                                    viewModel.parameters.cropRect = newRect
                                    viewModel.scheduleRender()
                                }
                            ),
                            aspectPreset: viewModel.parameters.cropAspect,
                            transposeAspect: viewModel.parameters.cropTranspose,
                            imageAspectRatio: viewModel.uncroppedAspectRatio,
                            onCropEnded: {
                                viewModel.commitCheckpoint(in: modelContext)
                            }
                        )
                    }
                    .padding(12)
                } else {
                    ProgressView()
                        .tint(AppTheme.amberDial)
                }
            } else {
                let displayedCG = (viewModel.isHoldingBeforePreview ? viewModel.originalCGImage : viewModel.renderedCGImage)
                    ?? viewModel.renderedCGImage
                    ?? viewModel.originalCGImage

                if let cg = displayedCG {
                    Image(decorative: cg, scale: 1.0)
                        .resizable()
                        .scaledToFit()
                        .scaleEffect(zoomScale)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 4)
                        .contentShape(Rectangle())
                        .gesture(
                            MagnificationGesture()
                                .onChanged { val in
                                    zoomScale = min(max(1.0, lastZoomScale * val), 4.0)
                                }
                                .onEnded { _ in
                                    if zoomScale < 1.05 { zoomScale = 1.0 }
                                    lastZoomScale = zoomScale
                                }
                        )
                        .onTapGesture(count: 2) {
                            withAnimation(.easeInOut(duration: 0.2)) {
                                zoomScale = zoomScale > 1.05 ? 1.0 : 2.0
                                lastZoomScale = zoomScale
                            }
                        }
                        .onLongPressGesture(
                            minimumDuration: 0.12,
                            maximumDistance: 45,
                            pressing: { pressing in
                                if viewModel.isHoldingBeforePreview != pressing {
                                    viewModel.isHoldingBeforePreview = pressing
                                    if pressing { HapticsEngine.lightTick() }
                                }
                            },
                            perform: {}
                        )
                } else {
                    ProgressView()
                        .tint(AppTheme.amberDial)
                }
            }

            // Overlays: Before/After Indicator, Live Histogram, Status Toast
            VStack {
                HStack(alignment: .top) {
                    if viewModel.isHoldingBeforePreview {
                        Text("BEFORE (ORIGINAL)")
                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                            .foregroundStyle(.black)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Capsule().fill(AppTheme.amberDial))
                            .padding(10)
                    } else if viewModel.selectedTab != .crop && viewModel.parameters.isModified {
                        Text("HOLD PHOTO FOR BEFORE")
                            .font(.system(size: 9, weight: .semibold, design: .monospaced))
                            .foregroundStyle(Color.white.opacity(0.55))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(Capsule().fill(Color.black.opacity(0.45)))
                            .padding(10)
                    }

                    Spacer()

                    if viewModel.showHistogram {
                        HistogramOverlayView(data: viewModel.histogram)
                            .padding(10)
                    }
                }

                Spacer()

                if let banner = viewModel.statusBannerMessage {
                    Text(banner)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(AppTheme.textPrimary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(
                            Capsule()
                                .fill(Color.black.opacity(0.78))
                                .overlay(Capsule().strokeBorder(AppTheme.amberDial.opacity(0.4), lineWidth: 1))
                        )
                        .padding(.bottom, 8)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipped()
    }

    // MARK: - Active Tool Tray Container

    private var toolPanelContainer: some View {
        VStack(spacing: 0) {
            Divider().overlay(AppTheme.surfaceStroke)

            ScrollView(.vertical, showsIndicators: false) {
                Group {
                    switch viewModel.selectedTab {
                    case .light:
                        lightToolPanel
                    case .color:
                        colorToolPanel
                    case .detail:
                        detailToolPanel
                    case .effects:
                        effectsToolPanel
                    case .crop:
                        cropToolPanel
                    case .presets:
                        presetsToolPanel
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }
            .frame(height: 238)
            .background(AppTheme.surface)
        }
    }

    // MARK: - Tab 1: Light

    private var lightToolPanel: some View {
        VStack(spacing: 8) {
            CameraSliderRow(
                title: "Exposure",
                symbol: "plusminus.circle",
                value: sliderBinding(\.exposure),
                range: -3.0...3.0,
                defaultValue: 0.0,
                step: 0.05,
                format: "%.2f",
                unitSuffix: " EV",
                onEditingEnded: { viewModel.commitCheckpoint(in: modelContext) }
            )
            CameraSliderRow(
                title: "Contrast",
                symbol: "circle.lefthalf.filled",
                value: sliderBinding(\.contrast),
                range: -100...100,
                onEditingEnded: { viewModel.commitCheckpoint(in: modelContext) }
            )
            CameraSliderRow(
                title: "Highlights",
                symbol: "sun.max",
                value: sliderBinding(\.highlights),
                range: -100...100,
                onEditingEnded: { viewModel.commitCheckpoint(in: modelContext) }
            )
            CameraSliderRow(
                title: "Shadows",
                symbol: "circle.righthalf.filled",
                value: sliderBinding(\.shadows),
                range: -100...100,
                onEditingEnded: { viewModel.commitCheckpoint(in: modelContext) }
            )
            CameraSliderRow(
                title: "Whites",
                symbol: "sparkle",
                value: sliderBinding(\.whites),
                range: -100...100,
                onEditingEnded: { viewModel.commitCheckpoint(in: modelContext) }
            )
            CameraSliderRow(
                title: "Blacks",
                symbol: "moon.fill",
                value: sliderBinding(\.blacks),
                range: -100...100,
                onEditingEnded: { viewModel.commitCheckpoint(in: modelContext) }
            )
        }
    }

    // MARK: - Tab 2: Color + 8-Channel Per-Color HSL

    private var colorToolPanel: some View {
        VStack(alignment: .leading, spacing: 10) {
            CameraSliderRow(
                title: "Temperature",
                symbol: "thermometer.medium",
                value: sliderBinding(\.temperature),
                range: -100...100,
                accentColor: Color(red: 0.98, green: 0.64, blue: 0.16),
                onEditingEnded: { viewModel.commitCheckpoint(in: modelContext) }
            )
            CameraSliderRow(
                title: "Tint",
                symbol: "drop.halffull",
                value: sliderBinding(\.tint),
                range: -100...100,
                accentColor: Color(red: 0.92, green: 0.36, blue: 0.78),
                onEditingEnded: { viewModel.commitCheckpoint(in: modelContext) }
            )
            CameraSliderRow(
                title: "Vibrance",
                symbol: "wand.and.rays",
                value: sliderBinding(\.vibrance),
                range: -100...100,
                onEditingEnded: { viewModel.commitCheckpoint(in: modelContext) }
            )
            CameraSliderRow(
                title: "Saturation",
                symbol: "paintpalette",
                value: sliderBinding(\.saturation),
                range: -100...100,
                onEditingEnded: { viewModel.commitCheckpoint(in: modelContext) }
            )

            Divider().overlay(AppTheme.surfaceStroke).padding(.vertical, 4)

            // 8-Channel HSL Color Mixer
            HStack {
                Text("HSL Color Mixer (8 Channels)")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(AppTheme.textPrimary)
                Spacer()
                if !viewModel.parameters.hsl(for: viewModel.selectedHSLChannel).isNeutral {
                    Button("Reset \(viewModel.selectedHSLChannel.label)") {
                        viewModel.parameters.setHSL(.neutral, for: viewModel.selectedHSLChannel)
                        viewModel.scheduleRender(immediate: true)
                        viewModel.commitCheckpoint(in: modelContext)
                        HapticsEngine.lightTick()
                    }
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(AppTheme.amberDial)
                }
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(HSLColorChannel.allCases) { channel in
                        let selected = viewModel.selectedHSLChannel == channel
                        let modified = !viewModel.parameters.hsl(for: channel).isNeutral
                        let swatch = AppTheme.channelColor(channel)

                        Button {
                            viewModel.selectedHSLChannel = channel
                            HapticsEngine.selectionTick()
                        } label: {
                            VStack(spacing: 3) {
                                Circle()
                                    .fill(swatch)
                                    .frame(width: 24, height: 24)
                                    .overlay(
                                        Circle()
                                            .strokeBorder(selected ? Color.white : Color.clear, lineWidth: 2.2)
                                    )
                                Text(channel.shortLabel)
                                    .font(.system(size: 10, weight: selected ? .bold : .medium, design: .monospaced))
                                    .foregroundStyle(selected ? AppTheme.textPrimary : AppTheme.textSecondary)
                                Circle()
                                    .fill(modified ? swatch : Color.clear)
                                    .frame(width: 4, height: 4)
                            }
                            .padding(.horizontal, 5)
                            .padding(.vertical, 4)
                            .background(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(selected ? AppTheme.surfaceElevated : Color.clear)
                            )
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(channel.label) HSL channel")
                    }
                }
            }

            let activeChannel = viewModel.selectedHSLChannel
            let channelAccent = AppTheme.channelColor(activeChannel)

            CameraSliderRow(
                title: "\(activeChannel.label) Hue",
                symbol: "circle.hexagongrid",
                value: hslBinding(channel: activeChannel, keyPath: \.hue),
                range: -100...100,
                accentColor: channelAccent,
                onEditingEnded: { viewModel.commitCheckpoint(in: modelContext) }
            )
            CameraSliderRow(
                title: "\(activeChannel.label) Saturation",
                symbol: "drop.fill",
                value: hslBinding(channel: activeChannel, keyPath: \.saturation),
                range: -100...100,
                accentColor: channelAccent,
                onEditingEnded: { viewModel.commitCheckpoint(in: modelContext) }
            )
            CameraSliderRow(
                title: "\(activeChannel.label) Luminance",
                symbol: "sun.min.fill",
                value: hslBinding(channel: activeChannel, keyPath: \.luminance),
                range: -100...100,
                accentColor: channelAccent,
                onEditingEnded: { viewModel.commitCheckpoint(in: modelContext) }
            )
        }
    }

    // MARK: - Tab 3: Detail

    private var detailToolPanel: some View {
        VStack(spacing: 8) {
            if viewModel.exif.isRaw {
                HStack(spacing: 6) {
                    Image(systemName: "cpu")
                        .font(.caption2)
                        .foregroundStyle(AppTheme.rawCyan)
                    Text("CR3 RAW active — Noise Reduction & Sharpness feed directly into CIRAWFilter.")
                        .font(.caption2)
                        .foregroundStyle(AppTheme.textSecondary)
                    Spacer()
                }
                .padding(.bottom, 2)
            }

            CameraSliderRow(
                title: "Sharpness",
                symbol: "triangle",
                value: sliderBinding(\.sharpness),
                range: 0...100,
                defaultValue: 0,
                onEditingEnded: { viewModel.commitCheckpoint(in: modelContext) }
            )
            CameraSliderRow(
                title: "Clarity (Local Contrast)",
                symbol: "circle.grid.cross",
                value: sliderBinding(\.clarity),
                range: -100...100,
                onEditingEnded: { viewModel.commitCheckpoint(in: modelContext) }
            )
            CameraSliderRow(
                title: "Luminance Noise Reduction",
                symbol: "waveform.path.ecg",
                value: sliderBinding(\.luminanceNoiseReduction),
                range: 0...100,
                defaultValue: 0,
                accentColor: AppTheme.rawCyan,
                onEditingEnded: { viewModel.commitCheckpoint(in: modelContext) }
            )
            CameraSliderRow(
                title: "Color Noise Reduction",
                symbol: "aqi.medium",
                value: sliderBinding(\.colorNoiseReduction),
                range: 0...100,
                defaultValue: 0,
                accentColor: AppTheme.rawCyan,
                onEditingEnded: { viewModel.commitCheckpoint(in: modelContext) }
            )
            CameraSliderRow(
                title: "Film Grain",
                symbol: "circle.dotted",
                value: sliderBinding(\.grain),
                range: 0...100,
                defaultValue: 0,
                onEditingEnded: { viewModel.commitCheckpoint(in: modelContext) }
            )
        }
    }

    // MARK: - Tab 4: Effects & Split-Toning

    private var effectsToolPanel: some View {
        VStack(alignment: .leading, spacing: 10) {
            CameraSliderRow(
                title: "Vignette",
                symbol: "camera.metering.center.weighted",
                value: sliderBinding(\.vignette),
                range: -100...100,
                onEditingEnded: { viewModel.commitCheckpoint(in: modelContext) }
            )
            CameraSliderRow(
                title: "Fade (Matte Blacks)",
                symbol: "aqi.low",
                value: sliderBinding(\.fade),
                range: 0...100,
                defaultValue: 0,
                onEditingEnded: { viewModel.commitCheckpoint(in: modelContext) }
            )

            Divider().overlay(AppTheme.surfaceStroke).padding(.vertical, 4)

            Text("Split-Toning")
                .font(.caption.weight(.semibold))
                .foregroundStyle(AppTheme.textPrimary)

            CameraSliderRow(
                title: "Highlight Tone Hue",
                symbol: "sun.max.trianglebadge.exclamationmark",
                value: sliderBinding(\.highlightToneHue),
                range: 0...359,
                defaultValue: 42,
                unitSuffix: "°",
                accentColor: Color(hue: viewModel.parameters.highlightToneHue / 360.0, saturation: 0.78, brightness: 0.95),
                onEditingEnded: { viewModel.commitCheckpoint(in: modelContext) }
            )
            CameraSliderRow(
                title: "Highlight Tone Amount",
                symbol: "circle.tophalf.filled",
                value: sliderBinding(\.highlightToneStrength),
                range: 0...100,
                defaultValue: 0,
                unitSuffix: "%",
                accentColor: Color(hue: viewModel.parameters.highlightToneHue / 360.0, saturation: 0.78, brightness: 0.95),
                onEditingEnded: { viewModel.commitCheckpoint(in: modelContext) }
            )

            CameraSliderRow(
                title: "Shadow Tone Hue",
                symbol: "moon.haze.fill",
                value: sliderBinding(\.shadowToneHue),
                range: 0...359,
                defaultValue: 215,
                unitSuffix: "°",
                accentColor: Color(hue: viewModel.parameters.shadowToneHue / 360.0, saturation: 0.78, brightness: 0.95),
                onEditingEnded: { viewModel.commitCheckpoint(in: modelContext) }
            )
            CameraSliderRow(
                title: "Shadow Tone Amount",
                symbol: "circle.bottomhalf.filled",
                value: sliderBinding(\.shadowToneStrength),
                range: 0...100,
                defaultValue: 0,
                unitSuffix: "%",
                accentColor: Color(hue: viewModel.parameters.shadowToneHue / 360.0, saturation: 0.78, brightness: 0.95),
                onEditingEnded: { viewModel.commitCheckpoint(in: modelContext) }
            )
        }
    }

    // MARK: - Tab 5: Crop & Geometry

    private var cropToolPanel: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Aspect ratio presets (1:1, 4:5, 3:2, 16:9, Free) + Orientation transpose
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(CropAspectPreset.allCases) { preset in
                        let selected = viewModel.parameters.cropAspect == preset
                        Button {
                            viewModel.applyAspectRatio(preset, in: modelContext)
                        } label: {
                            Text(preset.label)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(selected ? .black : AppTheme.textPrimary)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 7)
                                .background(
                                    Capsule()
                                        .fill(selected ? AppTheme.amberDial : AppTheme.surfaceElevated)
                                )
                        }
                        .buttonStyle(.plain)
                    }

                    if viewModel.parameters.cropAspect != .free && viewModel.parameters.cropAspect != .square {
                        Button {
                            viewModel.applyAspectRatio(
                                viewModel.parameters.cropAspect,
                                transpose: !viewModel.parameters.cropTranspose,
                                in: modelContext
                            )
                        } label: {
                            Label(
                                viewModel.parameters.cropTranspose ? "Portrait" : "Landscape",
                                systemImage: "rectangle.portrait.rotate"
                            )
                            .font(.caption.weight(.medium))
                            .foregroundStyle(AppTheme.amberDial)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
                            .background(Capsule().fill(AppTheme.surfaceElevated))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            // Straighten dial
            CameraSliderRow(
                title: "Straighten",
                symbol: "level",
                value: sliderBinding(\.straightenDegrees),
                range: -45...45,
                defaultValue: 0,
                step: 0.25,
                format: "%.1f",
                unitSuffix: "°",
                onEditingEnded: { viewModel.commitCheckpoint(in: modelContext) }
            )

            // Rotate 90°, Flip Horizontal, Flip Vertical, Reset Geometry
            HStack(spacing: 10) {
                geometryButton(title: "Rotate 90°", symbol: "rotate.right") {
                    viewModel.parameters.quarterTurns = (viewModel.parameters.quarterTurns + 1) % 4
                    viewModel.scheduleRender(immediate: true)
                    viewModel.commitCheckpoint(in: modelContext)
                }
                geometryButton(
                    title: "Flip H",
                    symbol: "arrow.left.and.right.righttriangle.left.righttriangle.right",
                    isActive: viewModel.parameters.flipHorizontal
                ) {
                    viewModel.parameters.flipHorizontal.toggle()
                    viewModel.scheduleRender(immediate: true)
                    viewModel.commitCheckpoint(in: modelContext)
                }
                geometryButton(
                    title: "Flip V",
                    symbol: "arrow.up.and.down.righttriangle.up.righttriangle.down",
                    isActive: viewModel.parameters.flipVertical
                ) {
                    viewModel.parameters.flipVertical.toggle()
                    viewModel.scheduleRender(immediate: true)
                    viewModel.commitCheckpoint(in: modelContext)
                }
                if viewModel.parameters.hasGeometryModifications {
                    geometryButton(title: "Reset", symbol: "arrow.counterclockwise") {
                        viewModel.parameters.cropAspect = .free
                        viewModel.parameters.cropTranspose = false
                        viewModel.parameters.cropRect = .full
                        viewModel.parameters.quarterTurns = 0
                        viewModel.parameters.straightenDegrees = 0
                        viewModel.parameters.flipHorizontal = false
                        viewModel.parameters.flipVertical = false
                        viewModel.scheduleRender(immediate: true)
                        viewModel.commitCheckpoint(in: modelContext)
                    }
                }
            }
        }
    }

    private func geometryButton(title: String, symbol: String, isActive: Bool = false, action: @escaping () -> Void) -> some View {
        Button {
            HapticsEngine.lightTick()
            action()
        } label: {
            VStack(spacing: 4) {
                Image(systemName: symbol)
                    .font(.subheadline.weight(.semibold))
                Text(title)
                    .font(.system(size: 10, weight: .medium))
            }
            .foregroundStyle(isActive ? AppTheme.amberDial : AppTheme.textPrimary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(isActive ? AppTheme.amberDial.opacity(0.16) : AppTheme.surfaceElevated)
            )
        }
        .buttonStyle(.plain)
    }

    // MARK: - Tab 6: Canon-Style Presets & User Presets (with 0-100% Strength Slider)

    private var presetsToolPanel: some View {
        VStack(alignment: .leading, spacing: 12) {
            // 0-100% Preset Strength Slider when any preset is selected
            if let activeID = viewModel.parameters.activePresetID,
               let activePreset = PresetCatalog.preset(withID: activeID, userPresets: userPresets) {
                CameraSliderRow(
                    title: "\(activePreset.name) Strength",
                    symbol: "dial.medium.fill",
                    value: Binding(
                        get: { viewModel.parameters.activePresetStrength },
                        set: { newStrength in
                            viewModel.updatePresetStrength(
                                newStrength,
                                userPresets: userPresets,
                                onEnded: false,
                                in: modelContext
                            )
                        }
                    ),
                    range: 0...100,
                    defaultValue: 100,
                    step: 1,
                    format: "%.0f",
                    unitSuffix: "%",
                    accentColor: AppTheme.canonRed,
                    onEditingEnded: {
                        viewModel.commitCheckpoint(in: modelContext)
                    }
                )
            }

            // Built-in Canon Presets Carousel
            HStack {
                Text("Canon G7X Presets")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(AppTheme.textPrimary)
                Spacer()
                Button {
                    newPresetName = ""
                    showSavePresetAlert = true
                } label: {
                    Label("Save Preset", systemImage: "plus.circle.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(AppTheme.amberDial)
                }
                .buttonStyle(.plain)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(PresetCatalog.builtInPresets) { preset in
                        presetCard(preset: preset, isRecommended: preset.id == viewModel.exifSuggestion.preset.id)
                    }
                }
            }

            // User Saved Presets
            if !userPresetRecords.isEmpty {
                Text("My Saved Presets")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(AppTheme.textSecondary)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(userPresetRecords, id: \.uuid) { record in
                            let preset = record.asPhotoPreset
                            presetCard(preset: preset, isRecommended: false)
                                .contextMenu {
                                    Button(role: .destructive) {
                                        modelContext.delete(record)
                                        try? modelContext.save()
                                    } label: {
                                        Label("Delete Preset", systemImage: "trash")
                                    }
                                }
                        }
                    }
                }
            }
        }
    }

    private func presetCard(preset: PhotoPreset, isRecommended: Bool) -> some View {
        let isSelected = viewModel.parameters.activePresetID == preset.id
        return Button {
            if isRecommended && preset.id == viewModel.exifSuggestion.preset.id {
                viewModel.applyPreset(
                    preset,
                    targetOverride: viewModel.exifSuggestion.tunedParameters,
                    strength: 100.0,
                    in: modelContext
                )
            } else {
                viewModel.applyPreset(preset, strength: 100.0, in: modelContext)
            }
        } label: {
            VStack(spacing: 5) {
                ZStack(alignment: .topTrailing) {
                    if let cg = viewModel.presetThumbnails[preset.id] {
                        Image(decorative: cg, scale: 1.0)
                            .resizable()
                            .scaledToFill()
                            .frame(width: 82, height: 58)
                            .clipped()
                    } else {
                        Rectangle()
                            .fill(AppTheme.surfaceElevated)
                            .frame(width: 82, height: 58)
                            .overlay(
                                Image(systemName: preset.symbolName)
                                    .foregroundStyle(AppTheme.textSecondary)
                            )
                    }

                    if isRecommended {
                        Text("EXIF")
                            .font(.system(size: 8, weight: .bold, design: .monospaced))
                            .foregroundStyle(.black)
                            .padding(.horizontal, 4)
                            .padding(.vertical, 1.5)
                            .background(Capsule().fill(AppTheme.amberDial))
                            .padding(4)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(isSelected ? AppTheme.canonRed : AppTheme.surfaceStroke, lineWidth: isSelected ? 2 : 1)
                )

                Text(preset.name)
                    .font(.system(size: 11, weight: isSelected ? .bold : .medium))
                    .foregroundStyle(isSelected ? AppTheme.textPrimary : AppTheme.textSecondary)
                    .lineLimit(1)
            }
            .frame(width: 84)
        }
        .buttonStyle(.plain)
    }

    // MARK: - Bottom 6-Tab Camera Icon Tray

    private var bottomToolTabBar: some View {
        HStack(spacing: 0) {
            ForEach(EditorToolTab.allCases) { tab in
                let selected = viewModel.selectedTab == tab
                let hasEdits = tabHasActiveEdits(tab)

                Button {
                    viewModel.selectedTab = tab
                    viewModel.scheduleRender(immediate: true)
                    HapticsEngine.selectionTick()
                } label: {
                    VStack(spacing: 4) {
                        Image(systemName: tab.symbol)
                            .font(.system(size: 16, weight: selected ? .bold : .medium))
                        Text(tab.title)
                            .font(.system(size: 10, weight: selected ? .semibold : .regular))
                        Circle()
                            .fill(hasEdits ? AppTheme.amberDial : Color.clear)
                            .frame(width: 4, height: 4)
                    }
                    .foregroundStyle(selected ? AppTheme.amberDial : AppTheme.textSecondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 6)
        .background(
            AppTheme.canvas
                .overlay(alignment: .top) {
                    Divider().overlay(AppTheme.surfaceStroke)
                }
        )
    }

    // MARK: - Helpers

    private func sliderBinding(_ keyPath: WritableKeyPath<EditParameters, Double>) -> Binding<Double> {
        Binding(
            get: { viewModel.parameters[keyPath: keyPath] },
            set: { newVal in
                viewModel.parameters[keyPath: keyPath] = newVal
                viewModel.scheduleRender()
            }
        )
    }

    private func hslBinding(channel: HSLColorChannel, keyPath: WritableKeyPath<HSLAdjustment, Double>) -> Binding<Double> {
        Binding(
            get: { viewModel.parameters.hsl(for: channel)[keyPath: keyPath] },
            set: { newVal in
                var adj = viewModel.parameters.hsl(for: channel)
                adj[keyPath: keyPath] = newVal
                viewModel.parameters.setHSL(adj, for: channel)
                viewModel.scheduleRender()
            }
        )
    }

    private func tabHasActiveEdits(_ tab: EditorToolTab) -> Bool {
        let p = viewModel.parameters
        switch tab {
        case .light:
            return abs(p.exposure) > 0.01 || abs(p.contrast) > 0.5 || abs(p.highlights) > 0.5
                || abs(p.shadows) > 0.5 || abs(p.whites) > 0.5 || abs(p.blacks) > 0.5
        case .color:
            return abs(p.temperature) > 0.5 || abs(p.tint) > 0.5 || abs(p.vibrance) > 0.5
                || abs(p.saturation) > 0.5 || p.hasHSLModifications
        case .detail:
            return p.sharpness > 0.5 || abs(p.clarity) > 0.5 || p.luminanceNoiseReduction > 0.5
                || p.colorNoiseReduction > 0.5 || p.grain > 0.5
        case .effects:
            return abs(p.vignette) > 0.5 || p.fade > 0.5 || p.highlightToneStrength > 0.5 || p.shadowToneStrength > 0.5
        case .crop:
            return p.hasGeometryModifications
        case .presets:
            return p.activePresetID != nil
        }
    }

    private func saveCustomPreset() {
        let trimmed = newPresetName.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalName = trimmed.isEmpty ? "Custom Preset \(userPresetRecords.count + 1)" : trimmed
        let record = UserPresetRecord(name: finalName, parameters: viewModel.parameters)
        modelContext.insert(record)
        try? modelContext.save()
        viewModel.parameters.activePresetID = "user.\(record.uuid.uuidString)"
        viewModel.parameters.activePresetStrength = 100.0
        viewModel.commitCheckpoint(in: modelContext)
        viewModel.showBanner("Saved preset \"\(finalName)\"")
        newPresetName = ""
        HapticsEngine.mediumTick()
    }

    private func handleAISuggestTap() {
        let key = KeychainHelper.loadGeminiAPIKey().trimmingCharacters(in: .whitespacesAndNewlines)
        if key.isEmpty {
            aiMissingKeyPrompt = true
            aiAlertTitle = "Optional Gemini AI Suggest"
            aiAlertMessage = "AI Suggest is off by default so G7X Studio works 100% offline. Paste a Gemini API key in Settings to let Gemini analyze a downscaled 768px preview (never your original photo) and suggest starting slider values."
            showAIAlert = true
            return
        }

        if !acknowledgedAIPrivacy {
            showAIPrivacyConfirm = true
            return
        }

        triggerAISuggest()
    }

    private func triggerAISuggest() {
        Task {
            do {
                try await viewModel.runGeminiAISuggest(in: modelContext)
            } catch {
                aiMissingKeyPrompt = false
                aiAlertTitle = "AI Suggest Unavailable"
                aiAlertMessage = error.localizedDescription
                showAIAlert = true
            }
        }
    }
}
