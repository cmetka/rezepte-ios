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
                    // Angebots-Champion-Hinweis (Tag "angebot:<markt>:<artikel>:<cent>").
                    if let angebotText = Self.angebotHinweis(tags: recipe.tags) {
                        Label(angebotText, systemImage: "tag.fill")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(Color.accentColor)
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

    /// Parst den Champion-Tag "angebot:<markt>:<artikel>:<cent>" zu einem
    /// lesbaren Hinweis; nil, wenn keiner gesetzt ist oder 0 Cent.
    static func angebotHinweis(tags: [String]) -> String? {
        guard let tag = tags.first(where: { $0.hasPrefix("angebot:") }) else { return nil }
        let rest = tag.dropFirst("angebot:".count)
        let teile = rest.split(separator: ":", maxSplits: 2, omittingEmptySubsequences: false)
        guard teile.count >= 3, let cent = Int(teile[2]), cent > 0 else { return nil }
        let markt = ProfileOptions.marktTitel(String(teile[0]))
        let artikel = String(teile[1])
        let euro = String(format: "%.2f", Double(cent) / 100.0)
            .replacingOccurrences(of: ".", with: ",")
        let name = artikel.isEmpty ? "Zutat" : artikel
        return "Angebot \(markt): \(name) — spart \(euro) €"
    }

    private func ingredientLine(_ ingredient: Ingredient) -> String {
        [ingredient.amount, ingredient.unit, ingredient.name]
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }
}
