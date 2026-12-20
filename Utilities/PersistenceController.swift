import Foundation
import SwiftData

@MainActor
enum PersistenceController {
    static let shared: ModelContainer = {
        let schema = Schema([
            PhotoRecord.self,
            UserPresetRecord.self,
        ])
        let configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: false)
        do {
            return try ModelContainer(for: schema, configurations: [configuration])
        } catch {
            // Fallback to in-memory container rather than crashing if storage is corrupted
            let fallback = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
            return try! ModelContainer(for: schema, configurations: [fallback])
        }
    }()
}
