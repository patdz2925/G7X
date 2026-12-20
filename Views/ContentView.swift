import SwiftData
import SwiftUI

/// Root view routing normal interactive launches to `LibraryView` and CI screenshot arguments (`-screen <name>`)
/// directly to any target editor tab, EXIF inspector, export sheet, batch view, or settings screen.
struct ContentView: View {
    let initialScreen: LaunchScreen?
    @Query(sort: \PhotoRecord.importedAt, order: .reverse) private var photos: [PhotoRecord]

    var body: some View {
        switch initialScreen {
        case .none, .library:
            LibraryView(startInBatchMode: false)
        case .batch:
            LibraryView(startInBatchMode: true)
        case .settings:
            SettingsView()
        case .editorLight:
            editorOrLibraryFallback(tab: .light)
        case .editorColor:
            editorOrLibraryFallback(tab: .color)
        case .editorDetail:
            editorOrLibraryFallback(tab: .detail)
        case .editorEffects:
            editorOrLibraryFallback(tab: .effects)
        case .editorCrop:
            editorOrLibraryFallback(tab: .crop)
        case .editorPresets:
            editorOrLibraryFallback(tab: .presets)
        case .exifInfo:
            editorOrLibraryFallback(tab: .light, openExif: true)
        case .exportSheet:
            editorOrLibraryFallback(tab: .presets, openExport: true)
        }
    }

    @ViewBuilder
    private func editorOrLibraryFallback(
        tab: EditorToolTab,
        openExif: Bool = false,
        openExport: Bool = false
    ) -> some View {
        if let first = photos.first {
            PhotoEditorView(
                photoRecord: first,
                initialTab: tab,
                openExifOnAppear: openExif,
                openExportOnAppear: openExport
            )
        } else {
            LibraryView(startInBatchMode: false)
        }
    }
}
