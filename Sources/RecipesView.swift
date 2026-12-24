import SwiftUI
import SwiftData

struct RecipesView: View {
    @Query(sort: \Recipe.name) private var recipes: [Recipe]
    @Query private var profiles: [HouseholdsProfile]

    @State private var search = ""
    @State private var showNew = false
    @State private var editing: Recipe?
    // V1.2.0: Sicht "Nur generierte Rezepte" umschalten.
    @State private var nurGenerierte = false

    private var profile: HouseholdsProfile? { profiles.first }

    /// Rezepte, die eine gemiedene Kategorie treffen (durch den Filter versteckt).
    private var filteredOutByAvoid: [Recipe] {
        guard let profile, !profile.gemieden.isEmpty else { return [] }
        return recipes.filter { recipe in
            !recipe.isTrashed
                && AvoidRules.firstHit(categories: profile.gemieden, recipe: recipe) != nil
        }
    }

    private var filtered: [Recipe] {
        var base = recipes.filter { !$0.isTrashed }
        base = base.filter { recipe in
            (!nurGenerierte || recipe.tags.contains("generiert"))
                && !filteredOutByAvoid.contains(where: { $0.persistentModelID == recipe.persistentModelID })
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
                Section {
                    Toggle(isOn: $nurGenerierte.animation(.default)) {
                        Label("Nur generierte", systemImage: "sparkles")
                            .font(.subheadline.weight(.medium))
                            .foregroundColor(Theme.accentText)
                    }
                    .toggleStyle(SwitchToggleStyle(tint: Theme.accent))
                    .listRowBackground(Theme.accent.opacity(0.10))
                }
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
                } else if nurGenerierte && filtered.isEmpty {
                    ContentUnavailableView(
                        "Noch keine generierten Rezepte",
                        systemImage: "sparkles",
                        description: Text("Tippe im Plan auf \u{201e}\u{2728} Woche generieren\u{201c}, um Gerichte zu erzeugen.")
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
