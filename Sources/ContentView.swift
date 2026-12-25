import SwiftUI
import SwiftData

struct ContentView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase
    @EnvironmentObject private var auth: AuthService
    @EnvironmentObject private var sync: SyncService
    @AppStorage("hasCompletedOnboarding") private var hasCompletedOnboarding = false
    @AppStorage(AuthService.guestChoiceKey) private var guestChosen = false
    @State private var showOnboarding = false
    @State private var showLoginGate = false
    @State private var bootstrapped = false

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
            guard !bootstrapped else { return }
            bootstrapped = true
            MainContextHolder.context = context
            SeedData.seedIfNeeded(context: context)
            CatalogImporter.importIfNeeded(context: context)
            // Marktpreise (Samstagslauf) frisch holen — offline: Bundles-Asset.
            await AngeboteService.aktualisiere()
            // Session (Keychain via SDK) restaurieren, bevor das Gate fragt.
            await auth.restoreIfNeeded()
            if auth.isLoggedIn {
                // Pull beim App-Start (einloggte Konten).
                await SyncService.shared.pullAndMerge(context: context)
            } else if !guestChosen {
                showLoginGate = true
            }
            if !hasCompletedOnboarding {
                showOnboarding = true
            }
        }
        .onChange(of: auth.isLoggedIn) { loggedIn in
            if loggedIn {
                guestChosen = true
                showLoginGate = false
                // Pull direkt nach erfolgreichem Login.
                Task { await SyncService.shared.pullAndMerge(context: context) }
            }
        }
        .onChange(of: auth.mode) { mode in
            if case .guest = mode { showLoginGate = false }
        }
        .onChange(of: scenePhase) { phase in
            guard auth.isLoggedIn else { return }
            if phase == .background || phase == .inactive {
                Task { await SyncService.shared.pushAll(context: context, reason: "Hintergrund") }
            } else if phase == .active {
                Task { await SyncService.shared.pullAndMerge(context: context) }
            }
        }
        .task {
            // Save-Beobachter (debounced Push nach jeder lokalen Aenderung).
            SyncService.shared.startObservingChanges()
        }
        .fullScreenCover(isPresented: $showLoginGate, onDismiss: {
            if !hasCompletedOnboarding { showOnboarding = true }
        }) {
            LoginView {
                showLoginGate = false
            }
            .interactiveDismissDisabled()
        }
        .fullScreenCover(isPresented: $showOnboarding) {
            OnboardingWizardView(firstLaunch: true)
        }
    }
}
