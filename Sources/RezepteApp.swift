import SwiftUI
import SwiftData

@main
struct RezepteApp: App {
    @StateObject private var auth = AuthService()
    @StateObject private var sync = SyncService.shared

    var body: some Scene {
        WindowGroup {
            ContentView()
        }
        .modelContainer(for: [Recipe.self, PlanEntry.self, CatalogPrice.self,
                              PriceOverride.self, HouseholdsProfile.self])
        .environmentObject(auth)
        .environmentObject(sync)
    }
}
