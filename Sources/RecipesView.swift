import SwiftUI
import SwiftData

struct RecipesView: View {
    @Query(sort: \Recipe.name) private var recipes: [Recipe]
    @Query private var profiles: [HouseholdsProfile]

    @State private var search = ""
    @State private var showNew = false
    @State private var editing: Recipe?

    private var profile: HouseholdsProfile? { profiles.first }

    /// Rezepte, die eine gemiedene Kategorie treffen (durch den Filter versteckt).
    private var filteredOutByAvoid: [Recipe] {
        guard let profile, !profile.gemieden.isEmpty else { return [] }
        return recipes.filter { recipe in
            AvoidRules.firstHit(categories: profile.gemieden, recipe: recipe) != nil
        }
    }

    private var filtered: [Recipe] {
        var base = recipes.filter { recipe in
            !filteredOutByAvoid.contains(where: { $0.persistentModelID == recipe.persistentModelID })
        }
        guard !search.isEmpty else { return base }
        base = base.filter {
            $0.name.localizedCaseInsensitiveContains(search)
                || $0.ingredients.contains { $0.name.localizedCaseInsensitiveContains(search) }
        }
        return base
    }

    var body: some View {
        NavigationStack {
            List {
                if !filteredOutByAvoid.isEmpty {
                    Section {
                        Label {
                            Text("\(filteredOutByAvoid.count) Rezept(e) wegen \u{201e}Nie auf den Teller\u{201c} ausgeblendet.")
                        } icon: {
                            Text("\u{26a0}\u{fe0f}")
                        }
                        .font(.footnote)
                        .foregroundColor(.orange)
                    }
                }
                ForEach(filtered) { recipe in
                    NavigationLink {
                        RecipeDetailView(recipe: recipe)
                    } label: {
                        HStack {
                            Text(recipe.name)
                            Spacer()
                            ForEach(Array(RecipeBadges.badges(for: recipe, profile: profile).prefix(2).enumerated()),
                                    id: \.offset) { _, badge in
                                Text(badge.emoji)
                            }
                        }
                    }
                }
            }
            .overlay {
                if recipes.isEmpty {
                    ContentUnavailableView(
                        "Keine Rezepte",
                        systemImage: "book.closed",
                        description: Text("Lege mit \u{201e}Neues Rezept\u{201c} dein erstes Rezept an.")
                    )
                }
            }
            .searchable(text: $search, prompt: "Rezepte durchsuchen")
            .navigationTitle("Rezepte")
            .onboardingGear()
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        showNew = true
                    } label: {
                        Label("Neues Rezept", systemImage: "plus")
                    }
                }
            }
            .sheet(isPresented: $showNew) {
                RecipeFormView(existing: nil)
            }
            .sheet(item: $editing) { recipe in
                RecipeFormView(existing: recipe)
            }
        }
    }
}
