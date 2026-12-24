import SwiftUI
import SwiftData

struct RecipeDetailView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Bindable var recipe: Recipe

    @State private var editing = false

    var body: some View {
        List {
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
                    dismiss()
                    context.delete(recipe)
                    try? context.save()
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

    private func ingredientLine(_ ingredient: Ingredient) -> String {
        [ingredient.amount, ingredient.unit, ingredient.name]
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }
}
