import SwiftData
import SwiftUI
import UniformTypeIdentifiers

/// Settings screen for optional Keychain-stored Gemini API key, AI privacy disclosure,
/// offline JSON preset pack backup (no paid iCloud entitlement required), and Sideloadly guidance.
struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \UserPresetRecord.createdAt, order: .reverse) private var userPresets: [UserPresetRecord]

    @State private var apiKeyInput: String = ""
    @State private var hasStoredKey: Bool = false
    @State private var revealKey: Bool = false
    @State private var feedbackMessage: String?
    @State private var shareGroup: ShareableURLGroup?
    @State private var showPresetImporter: Bool = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    // Optional Gemini AI Section
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Label("Optional Gemini AI Suggest", systemImage: "sparkles")
                                .font(.headline)
                                .foregroundStyle(AppTheme.textPrimary)
                            Spacer()
                            Text(hasStoredKey ? "Enabled" : "Off by Default")
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(hasStoredKey ? AppTheme.rawCyan : AppTheme.textSecondary)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(
                                    Capsule()
                                        .fill(hasStoredKey ? AppTheme.rawCyan.opacity(0.16) : AppTheme.surfaceElevated)
                                )
                        }

                        Text("G7X Studio works 100% offline without an API key. Adding a Gemini API key unlocks the optional \"AI Suggest\" button inside the editor.")
                            .font(.caption)
                            .foregroundStyle(AppTheme.textSecondary)

                        HStack(spacing: 8) {
                            Group {
                                if revealKey {
                                    TextField("Paste Gemini API key (AIza…)", text: $apiKeyInput)
                                        .textInputAutocapitalization(.never)
                                        .autocorrectionDisabled()
                                } else {
                                    SecureField("Paste Gemini API key (AIza…)", text: $apiKeyInput)
                                        .textInputAutocapitalization(.never)
                                        .autocorrectionDisabled()
                                }
                            }
                            .font(.subheadline.monospaced())
                            .foregroundStyle(AppTheme.textPrimary)

                            Button {
                                revealKey.toggle()
                            } label: {
                                Image(systemName: revealKey ? "eye.slash.fill" : "eye.fill")
                                    .foregroundStyle(AppTheme.textSecondary)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(revealKey ? "Hide API key" : "Show API key")
                        }
                        .padding(11)
                        .background(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(AppTheme.surfaceElevated)
                        )

                        HStack(spacing: 10) {
                            Button {
                                KeychainHelper.saveGeminiAPIKey(apiKeyInput)
                                let loaded = KeychainHelper.loadGeminiAPIKey()
                                hasStoredKey = !loaded.isEmpty
                                feedbackMessage = hasStoredKey
                                    ? "Gemini API key saved securely in local iOS Keychain."
                                    : "Gemini API key cleared. AI Suggest is disabled."
                                HapticsEngine.mediumTick()
                            } label: {
                                Label("Save to Keychain", systemImage: "key.fill")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.black)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 10)
                                    .background(Capsule().fill(AppTheme.amberDial))
                            }
                            .buttonStyle(.plain)

                            if hasStoredKey {
                                Button {
                                    apiKeyInput = ""
                                    KeychainHelper.deleteGeminiAPIKey()
                                    hasStoredKey = false
                                    feedbackMessage = "Removed API key from Keychain."
                                } label: {
                                    Text("Clear")
                                        .font(.subheadline.weight(.medium))
                                        .foregroundStyle(AppTheme.canonRed)
                                        .padding(.horizontal, 14)
                                        .padding(.vertical, 10)
                                        .background(
                                            Capsule().fill(AppTheme.canonRed.opacity(0.15))
                                        )
                                }
                                .buttonStyle(.plain)
                            }
                        }

                        // Privacy disclosure card
                        VStack(alignment: .leading, spacing: 6) {
                            Label("What gets sent when you tap AI Suggest", systemImage: "lock.shield.fill")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(AppTheme.rawCyan)
                            Text("• Only a downscaled 768px JPEG preview stripped of GPS location and filename.\n• Basic shooting EXIF (ISO, shutter speed, aperture, 35mm-equiv focal length).\n• Never sends your full-resolution 20.1MP JPEG/HEIC or Canon CR3 RAW file, and never sends anything automatically.")
                                .font(.caption2)
                                .foregroundStyle(AppTheme.textSecondary)
                        }
                        .padding(11)
                        .background(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(AppTheme.canvas.opacity(0.75))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .strokeBorder(AppTheme.rawCyan.opacity(0.25), lineWidth: 1)
                                )
                        )
                    }
                    .padding(16)
                    .background(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(AppTheme.surface)
                            .overlay(
                                RoundedRectangle(cornerRadius: 16, style: .continuous)
                                    .strokeBorder(AppTheme.surfaceStroke, lineWidth: 1)
                            )
                    )

                    // Offline Preset Backup (Free-Account Alternative to iCloud Sync)
                    VStack(alignment: .leading, spacing: 12) {
                        Label("Custom Presets Backup (No iCloud Needed)", systemImage: "slider.horizontal.3")
                            .font(.headline)
                            .foregroundStyle(AppTheme.textPrimary)

                        Text("Because free Apple IDs sideloaded via Sideloadly cannot use paid iCloud/CloudKit entitlements, you can export and import your saved presets (\(userPresets.count) saved) as a portable JSON file.")
                            .font(.caption)
                            .foregroundStyle(AppTheme.textSecondary)

                        HStack(spacing: 10) {
                            Button {
                                exportPresetsJSON()
                            } label: {
                                Label("Export Presets", systemImage: "square.and.arrow.up")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(AppTheme.textPrimary)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 10)
                                    .background(
                                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                                            .fill(AppTheme.surfaceElevated)
                                    )
                            }
                            .buttonStyle(.plain)
                            .disabled(userPresets.isEmpty)

                            Button {
                                showPresetImporter = true
                            } label: {
                                Label("Import JSON", systemImage: "square.and.arrow.down")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(AppTheme.textPrimary)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 10)
                                    .background(
                                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                                            .fill(AppTheme.surfaceElevated)
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(16)
                    .background(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(AppTheme.surface)
                            .overlay(
                                RoundedRectangle(cornerRadius: 16, style: .continuous)
                                    .strokeBorder(AppTheme.surfaceStroke, lineWidth: 1)
                            )
                    )

                    // Sideloadly & Canon G7X Tips
                    VStack(alignment: .leading, spacing: 8) {
                        Label("Canon G7 X Mark III & Sideloadly Tips", systemImage: "camera.on.rectangle.fill")
                            .font(.headline)
                            .foregroundStyle(AppTheme.textPrimary)

                        Text("• Importing CR3 RAW: Connect an SD card reader or open files saved from Canon Camera Connect via the \"Files\" button (or Photos picker) to decode 14-bit CR3 files directly with Apple CIRAWFilter.\n• 7-Day Free Signing Refresh: Re-sideload the .ipa in Sideloadly over the same Apple ID every 7 days without uninstalling first — your SwiftData edit stacks, photos, and Keychain settings stay intact.")
                            .font(.caption)
                            .foregroundStyle(AppTheme.textSecondary)
                    }
                    .padding(16)
                    .background(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(AppTheme.surface)
                            .overlay(
                                RoundedRectangle(cornerRadius: 16, style: .continuous)
                                    .strokeBorder(AppTheme.surfaceStroke, lineWidth: 1)
                            )
                    )

                    if let feedbackMessage {
                        Text(feedbackMessage)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(AppTheme.amberDial)
                            .padding(.horizontal, 4)
                    }
                }
                .padding(16)
            }
            .background(AppTheme.canvas.ignoresSafeArea())
            .navigationTitle("Studio Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                        .foregroundStyle(AppTheme.amberDial)
                }
            }
            .onAppear {
                let stored = KeychainHelper.loadGeminiAPIKey()
                apiKeyInput = stored
                hasStoredKey = !stored.isEmpty
            }
            .sheet(item: $shareGroup) { group in
                ActivityShareSheet(activityItems: group.urls)
            }
            .fileImporter(
                isPresented: $showPresetImporter,
                allowedContentTypes: [.json],
                allowsMultipleSelection: false
            ) { result in
                if case .success(let urls) = result, let first = urls.first {
                    importPresetsJSON(from: first)
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private func exportPresetsJSON() {
        let pack = PortablePresetPack(
            presets: userPresets.map { PortablePresetItem(name: $0.name, parameters: $0.parameters) }
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(pack) else { return }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("G7XStudio-Presets.json")
        try? data.write(to: url, options: .atomic)
        shareGroup = ShareableURLGroup(urls: [url])
    }

    private func importPresetsJSON(from url: URL) {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let data = try? Data(contentsOf: url),
              let pack = try? decoder.decode(PortablePresetPack.self, from: data)
        else {
            feedbackMessage = "Could not parse preset JSON file."
            return
        }
        let existingNames = Set(userPresets.map { $0.name.lowercased() })
        var imported = 0
        for item in pack.presets where !existingNames.contains(item.name.lowercased()) {
            modelContext.insert(UserPresetRecord(name: item.name, parameters: item.parameters))
            imported += 1
        }
        try? modelContext.save()
        feedbackMessage = "Imported \(imported) preset(s)."
    }
}
