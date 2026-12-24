import SwiftUI
import SwiftData

struct RecipesView: View {
    @Query(sort: \Recipe.name) private var recipes: [Recipe]

    @State private var search = ""
    @State private var showNew = false
    @State private var editing: Recipe?

    private var filtered: [Recipe] {
        guard !search.isEmpty else { return recipes }
        return recipes.filter {
            $0.name.localizedCaseInsensitiveContains(search)
                || $0.ingredients.contains { $0.name.localizedCaseInsensitiveContains(search) }
        }
    }

    var body: some View {
        NavigationStack {
            List {
                ForEach(filtered) { recipe in
                    NavigationLink {
                        RecipeDetailView(recipe: recipe)
                    } label: {
                        Text(recipe.name)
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
