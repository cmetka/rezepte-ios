import SwiftUI
import SwiftData

struct RecipePickerView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Query(sort: \Recipe.name) private var recipes: [Recipe]

    @State private var search = ""

    let wochentag: Int
    let slot: Int

    private var filtered: [Recipe] {
        guard !search.isEmpty else { return recipes }
        return recipes.filter { $0.name.localizedCaseInsensitiveContains(search) }
    }

    var body: some View {
        NavigationStack {
            List(filtered) { recipe in
                Button {
                    assign(recipe)
                    dismiss()
                } label: {
                    HStack {
                        Text(recipe.name)
                            .multilineTextAlignment(.leading)
                        Spacer()
                        Image(systemName: "plus.circle")
                            .foregroundStyle(.tint)
                    }
                }
            }
            .overlay {
                if filtered.isEmpty {
                    ContentUnavailableView.search(text: search)
                }
            }
            .searchable(text: $search, prompt: "Rezept suchen")
            .navigationTitle("Rezept w\u{e4}hlen")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Schlie\u{df}en") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func assign(_ recipe: Recipe) {
        let descriptor = FetchDescriptor<PlanEntry>(
            predicate: #Predicate { $0.wochentag == wochentag && $0.slot == slot }
        )
        let existing = (try? context.fetch(descriptor)) ?? []
        for entry in existing {
            context.delete(entry)
        }
        context.insert(PlanEntry(wochentag: wochentag, slot: slot, recipe: recipe))
        try? context.save()
    }
}
