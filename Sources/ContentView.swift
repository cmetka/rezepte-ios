import SwiftUI
import SwiftData

struct ContentView: View {
    @Environment(\.modelContext) private var context

    var body: some View {
        TabView {
            PlanView()
                .tabItem { Label("Plan", systemImage: "calendar") }
            RecipesView()
                .tabItem { Label("Rezepte", systemImage: "book.closed") }
            ShoppingView()
                .tabItem { Label("Einkauf", systemImage: "cart") }
        }
        .task {
            SeedData.seedIfNeeded(context: context)
            CatalogImporter.importIfNeeded(context: context)
        }
    }
}
