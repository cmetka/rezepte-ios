import SwiftUI
import SwiftData

@main
struct RezepteApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
        }
        .modelContainer(for: [Recipe.self, PlanEntry.self, CatalogPrice.self,
                              PriceOverride.self, HouseholdsProfile.self])
    }
}
