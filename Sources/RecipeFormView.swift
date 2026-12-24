import SwiftUI
import SwiftData

struct RecipeFormView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context

    private let existing: Recipe?
    @State private var name: String
    @State private var ingredients: [Ingredient]
    @State private var steps: String

    init(existing: Recipe?) {
        self.existing = existing
        _name = State(initialValue: existing?.name ?? "")
        _ingredients = State(initialValue: existing?.ingredients ?? [Ingredient()])
        _steps = State(initialValue: existing?.steps ?? "")
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Titel") {
                    TextField("z. B. Spaghetti Carbonara", text: $name)
                }
                Section {
                    ForEach($ingredients) { $ingredient in
                        HStack {
                            TextField("Menge", text: $ingredient.amount)
                                .keyboardType(.numbersAndPunctuation)
                                .frame(maxWidth: 72)
                            TextField("Einheit", text: $ingredient.unit)
                                .frame(maxWidth: 56)
                            TextField("Zutat", text: $ingredient.name)
                        }
                    }
                    .onDelete { offsets in
                        ingredients.remove(atOffsets: offsets)
                    }
                    Button {
                        ingredients.append(Ingredient())
                    } label: {
                        Label("Zutat hinzuf\u{fc}gen", systemImage: "plus")
                    }
                } header: {
                    Text("Zutaten (Menge \u{b7} Einheit \u{b7} Name)")
                }
                Section("Zubereitungsschritte") {
                    TextEditor(text: $steps)
                        .frame(minHeight: 170)
                        .accessibilityLabel("Zubereitungsschritte")
                }
            }
            .navigationTitle(existing == nil ? "Neues Rezept" : "Rezept bearbeiten")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Speichern") { save() }
                        .disabled(trimmedName.isEmpty)
                }
            }
        }
    }

    private var trimmedName: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func save() {
        let cleaned = ingredients
            .map { ingredient in
                Ingredient(
                    amount: ingredient.amount.trimmingCharacters(in: .whitespaces),
                    unit: ingredient.unit.trimmingCharacters(in: .whitespaces),
                    name: ingredient.name.trimmingCharacters(in: .whitespacesAndNewlines)
                )
            }
            .filter { !$0.name.isEmpty }

        if let recipe = existing {
            recipe.name = trimmedName
            recipe.ingredients = cleaned
            recipe.steps = steps
        } else {
            context.insert(Recipe(name: trimmedName, ingredients: cleaned, steps: steps))
        }
        try? context.save()
        dismiss()
    }
}
