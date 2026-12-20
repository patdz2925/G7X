import Foundation
import SwiftUI

/// Launch arguments used by `.github/workflows/screenshots.yml` and local UI testing.
enum LaunchScreen: String, CaseIterable, Hashable, Sendable {
    case library = "library"
    case batch = "batch"
    case editorLight = "editor-light"
    case editorColor = "editor-color"
    case editorDetail = "editor-detail"
    case editorEffects = "editor-effects"
    case editorCrop = "editor-crop"
    case editorPresets = "editor-presets"
    case exifInfo = "exif-info"
    case exportSheet = "export"
    case settings = "settings"
}

struct LaunchConfiguration: Equatable, Sendable {
    let initialScreen: LaunchScreen?
    let loadSampleData: Bool
    let disableAnimations: Bool

    static let current = LaunchConfiguration(arguments: ProcessInfo.processInfo.arguments)

    init(
        initialScreen: LaunchScreen? = nil,
        loadSampleData: Bool = false,
        disableAnimations: Bool = false
    ) {
        self.initialScreen = initialScreen
        self.loadSampleData = loadSampleData
        self.disableAnimations = disableAnimations
    }

    init(arguments: [String]) {
        var parsedScreen: LaunchScreen?
        var shouldLoadSample = false
        var shouldDisableAnimations = false

        var index = 1
        while index < arguments.count {
            let arg = arguments[index]
            if arg == "-screen", index + 1 < arguments.count {
                let raw = arguments[index + 1].trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                parsedScreen = LaunchScreen(rawValue: raw)
                index += 2
                continue
            }
            if arg.hasPrefix("-screen=") {
                let raw = String(arg.dropFirst("-screen=".count))
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                    .lowercased()
                parsedScreen = LaunchScreen(rawValue: raw)
                index += 1
                continue
            }
            if arg == "-loadSampleData" {
                shouldLoadSample = true
            }
            if arg == "-noAnimation" {
                shouldDisableAnimations = true
            }
            index += 1
        }

        self.initialScreen = parsedScreen
        self.loadSampleData = shouldLoadSample
        self.disableAnimations = shouldDisableAnimations
    }
}

private struct StudioAnimationsDisabledKey: EnvironmentKey {
    static let defaultValue: Bool = false
}

extension EnvironmentValues {
    var studioAnimationsDisabled: Bool {
        get { self[StudioAnimationsDisabledKey.self] }
        set { self[StudioAnimationsDisabledKey.self] = newValue }
    }
}
