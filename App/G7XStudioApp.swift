import SwiftData
import SwiftUI

@main
struct G7XStudioApp: App {
    private let modelContainer: ModelContainer
    private let launchConfiguration: LaunchConfiguration

    init() {
        let config = LaunchConfiguration.current
        let container = PersistenceController.shared

        if config.loadSampleData {
            SamplePhotoSeeder.seedSamplePhotosIfEmpty(in: container.mainContext)
        }

        self.launchConfiguration = config
        self.modelContainer = container
    }

    var body: some Scene {
        WindowGroup {
            ContentView(initialScreen: launchConfiguration.initialScreen)
                .preferredColorScheme(.dark)
                .environment(\.studioAnimationsDisabled, launchConfiguration.disableAnimations)
        }
        .modelContainer(modelContainer)
    }
}
