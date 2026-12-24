import SwiftUI
import SwiftData

struct RecipeDetailView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @EnvironmentObject private var auth: AuthService
    @Query private var profiles: [HouseholdsProfile]
    @Bindable var recipe: Recipe

    @State private var editing = false

    private var profile: HouseholdsProfile? { profiles.first }

    var body: some View {
        List {
            // Badges: Merkmale, die zum Profil bzw. Rezept passen.
            if !badgePills.isEmpty || recipe.dauerMin != nil || recipe.kcal != nil {
                Section("Merkmale") {
                    FlowLayout(spacing: 6) {
                        if let dauer = recipe.dauerMin {
                            BadgePill(emoji: "\u{23f1}\u{fe0f}", title: "\(dauer) Min")
                        }
                        if let kcal = recipe.kcal {
                            BadgePill(emoji: "\u{1f522}", title: "\(kcal) kcal")
                        }
                        ForEach(Array(badgePills.enumerated()), id: \.offset) { badge in
                            BadgePill(emoji: badge.element.emoji, title: badge.element.titel)
                        }
                    }
                }
            }
            Section("Zutaten") {
                ForEach(Array(recipe.ingredients.enumerated()), id: \.element.id) { _, ingredient in
                    Text(ingredientLine(ingredient))
                }
                if recipe.ingredients.isEmpty {
                    Text("Keine Zutaten hinterlegt")
                        .foregroundStyle(.secondary)
                }
            }
            Section("Zubereitung") {
                Text(recipe.steps.isEmpty ? "Keine Schritte hinterlegt" : recipe.steps)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .navigationTitle(recipe.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button {
                    editing = true
                } label: {
                    Image(systemName: "pencil")
                }
                .accessibilityLabel("Bearbeiten")

                Button(role: .destructive) {
                    TrashService.removeRecipe(recipe, context: context,
                                              loggedIn: auth.isLoggedIn)
                    dismiss()
                } label: {
                    Image(systemName: "trash")
                }
                .accessibilityLabel("L\u{f6}schen")
            }
        }
        .sheet(isPresented: $editing) {
            RecipeFormView(existing: recipe)
        }
    }

    private var badgePills: [(emoji: String, titel: String)] {
        RecipeBadges.badges(for: recipe, profile: profile)
    }

    private func ingredientLine(_ ingredient: Ingredient) -> String {
        [ingredient.amount, ingredient.unit, ingredient.name]
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }
}
