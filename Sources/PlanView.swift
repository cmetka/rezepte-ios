import SwiftUI
import SwiftData

struct PlanView: View {
    @Environment(\.modelContext) private var context
    @Query private var entries: [PlanEntry]
    @Query private var profiles: [HouseholdsProfile]

    private var profile: HouseholdsProfile? { profiles.first }

    @State private var pick: SlotPick?
    @State private var suppressTap = false

    struct SlotPick: Identifiable {
        let wochentag: Int
        let slot: Int
        var id: String { "\(wochentag)-\(slot)" }
    }

    static let weekdays = ["Montag", "Dienstag", "Mittwoch", "Donnerstag", "Freitag", "Samstag", "Sonntag"]
    static let slotNames = ["Fr\u{fc}hst\u{fc}ck", "Mittag", "Abend"]

    var body: some View {
        NavigationStack {
            planList
                .navigationTitle("Wochenplan")
                .onboardingGear()
                .sheet(item: $pick) { p in
                    RecipePickerView(wochentag: p.wochentag, slot: p.slot)
                }
        }
    }

    private var planList: some View {
        List {
            ForEach(0..<7, id: \.self) { day in
                Section(header: Text(Self.weekdays[day])) {
                    ForEach(0..<3, id: \.self) { slot in
                        slotRow(day: day, slot: slot)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func slotRow(day: Int, slot: Int) -> some View {
        let entry = entries.first { $0.wochentag == day && $0.slot == slot }
        Group {
            if let recipe = entry?.recipe {
                HStack {
                    Text(Self.slotNames[slot])
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .frame(width: 84, alignment: .leading)
                    Text(recipe.name)
                        .multilineTextAlignment(.leading)
                    // Warnmarker, wenn das Rezept eine gemiedene Kategorie trifft.
                    if let profile,
                       !profile.gemieden.isEmpty,
                       AvoidRules.firstHit(categories: profile.gemieden, recipe: recipe) != nil {
                        Text("\u{26a0}\u{fe0f}").font(.footnote)
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.footnote)
                        .foregroundStyle(.tertiary)
                }
                .contentShape(Rectangle())
                .onTapGesture {
                    if suppressTap {
                        suppressTap = false
                        return
                    }
                    pick = SlotPick(wochentag: day, slot: slot)
                }
                .onLongPressGesture(minimumDuration: 0.45) {
                    suppressTap = true
                    if let entry {
                        context.delete(entry)
                        try? context.save()
                    }
                }
                .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                    Button(role: .destructive) {
                        if let entry {
                            context.delete(entry)
                            try? context.save()
                        }
                    } label: {
                        Label("Entfernen", systemImage: "trash")
                    }
                }
            } else {
                Button {
                    pick = SlotPick(wochentag: day, slot: slot)
                } label: {
                    HStack {
                        Text(Self.slotNames[slot])
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .frame(width: 84, alignment: .leading)
                        Spacer()
                        Text("+ Rezept hinzuf\u{fc}gen")
                            .font(.subheadline)
                        Image(systemName: "plus.circle")
                            .font(.subheadline)
                    }
                }
                .buttonStyle(.plain)
            }
        }
    }
}
