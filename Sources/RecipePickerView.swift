import SwiftUI
import SwiftData

struct RecipePickerView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @EnvironmentObject private var auth: AuthService
    @Query(sort: \Recipe.name) private var recipes: [Recipe]

    @State private var search = ""

    @Query private var profiles: [HouseholdsProfile]

    let wochentag: Int
    let slot: Int

    private var profile: HouseholdsProfile? { profiles.first }

    private var filtered: [Recipe] {
        var base = recipes.filter { !$0.isTrashed }
        if let profile, !profile.gemieden.isEmpty {
            base = base.filter { recipe in
                AvoidRules.firstHit(categories: profile.gemieden, recipe: recipe) == nil
            }
        }
        guard !search.isEmpty else { return base }
        return base.filter { $0.name.localizedCaseInsensitiveContains(search) }
    }

    private var hiddenCount: Int {
        guard let profile, !profile.gemieden.isEmpty else { return 0 }
        return recipes.filter { recipe in
            AvoidRules.firstHit(categories: profile.gemieden, recipe: recipe) != nil
        }.count
    }

    var body: some View {
        NavigationStack {
            List {
                if hiddenCount > 0 {
                    Label {
                        Text("\(hiddenCount) Rezept(e) wegen \u{201e}Nie auf den Teller\u{201c} gefiltert.")
                    } icon: {
                        Text("\u{26a0}\u{fe0f}")
                    }
                    .font(.footnote)
                    .foregroundColor(.orange)
                }
                ForEach(filtered) { recipe in
                    Button {
                        assign(recipe)
                        dismiss()
                    } label: {
                        HStack {
                            Text(recipe.name)
                                .multilineTextAlignment(.leading)
                            Spacer()
                            ForEach(Array(RecipeBadges.badges(for: recipe, profile: profile).prefix(2).enumerated()),
                                    id: \.offset) { _, badge in
                                Text(badge.emoji)
                            }
                            Image(systemName: "plus.circle")
                                .foregroundStyle(.tint)
                        }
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
            if entry.isTrashed {
                // Zeile fuer denselben Slot wiederbelebt wird unten via
                // Neuanlage mit week_start — hier endgueltig raumraeumen.
                context.delete(entry)
            } else {
                TrashService.removePlanEntry(entry, context: context,
                                             loggedIn: auth.isLoggedIn)
            }
        }
        context.insert(PlanEntry(wochentag: wochentag, slot: slot, recipe: recipe))
        try? context.save()
    }
}
