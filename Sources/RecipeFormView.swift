import SwiftUI
import SwiftData

struct RecipeFormView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context

    private let existing: Recipe?
    @State private var name: String
    @State private var ingredients: [Ingredient]
    @State private var steps: String
    @State private var dauerText: String
    @State private var kcalText: String
    @State private var tagsText: String

    init(existing: Recipe?) {
        self.existing = existing
        _name = State(initialValue: existing?.name ?? "")
        _ingredients = State(initialValue: existing?.ingredients ?? [Ingredient()])
        _steps = State(initialValue: existing?.steps ?? "")
        _dauerText = State(initialValue: existing?.dauerMin.map(String.init) ?? "")
        _kcalText = State(initialValue: existing?.kcal.map(String.init) ?? "")
        _tagsText = State(initialValue: existing?.tags.joined(separator: ", ") ?? "")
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
                Section("Merkmale (optional)") {
                    HStack {
                        Text("\u{23f1}\u{fe0f}")
                        TextField("Dauer (Min)", text: $dauerText)
                            .keyboardType(.numberPad)
                        Text("\u{1f522}")
                        TextField("kcal/Portion", text: $kcalText)
                            .keyboardType(.numberPad)
                    }
                    HStack {
                        Text("\u{1f3f7}\u{fe0f}")
                        TextField("Tags (Komma-getrennt)", text: $tagsText)
                    }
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

    private var parsedDauer: Int? {
        let t = dauerText.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty, let v = Int(t), v > 0, v <= 1000 else { return nil }
        return v
    }

    private var parsedKcal: Int? {
        let t = kcalText.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty, let v = Int(t), v > 0, v <= 9000 else { return nil }
        return v
    }

    private var parsedTags: [String] {
        tagsText
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .map { $0.lowercased() }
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
            recipe.dauerMin = parsedDauer
            recipe.kcal = parsedKcal
            recipe.tags = parsedTags
        } else {
            context.insert(Recipe(name: trimmedName, ingredients: cleaned, steps: steps,
                                  dauerMin: parsedDauer, kcal: parsedKcal, tags: parsedTags))
        }
        try? context.save()
        dismiss()
    }
}
