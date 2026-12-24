import SwiftUI
import SwiftData

struct ContentView: View {
    @Environment(\.modelContext) private var context
    @AppStorage("hasCompletedOnboarding") private var hasCompletedOnboarding = false
    @State private var showOnboarding = false

    var body: some View {
        TabView {
            PlanView()
                .tabItem { Label("Plan", systemImage: "calendar") }
            RecipesView()
                .tabItem { Label("Rezepte", systemImage: "book.closed") }
            ShoppingView()
                .tabItem { Label("Einkauf", systemImage: "cart") }
        }
        .tint(Theme.accent)
        .task {
            SeedData.seedIfNeeded(context: context)
            CatalogImporter.importIfNeeded(context: context)
            if !hasCompletedOnboarding {
                showOnboarding = true
            }
        }
        .fullScreenCover(isPresented: $showOnboarding) {
            OnboardingWizardView(firstLaunch: true)
        }
    }
}
