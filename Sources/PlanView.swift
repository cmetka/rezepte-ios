import SwiftUI
import SwiftData

struct PlanView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @EnvironmentObject private var auth: AuthService
    @Query private var entries: [PlanEntry]
    @Query private var profiles: [HouseholdsProfile]

    private var profile: HouseholdsProfile? { profiles.first }

    @State private var pick: SlotPick?
    @State private var suppressTap = false
    // V1.2.0: Generator-State
    @State private var generating = false
    @State private var hinweis: String?
    @State private var iteration: UInt64 = 0

    struct SlotPick: Identifiable {
        let wochentag: Int
        let slot: Int
        var id: String { "\(wochentag)-\(slot)" }
    }

    static let weekdays = ["Montag", "Dienstag", "Mittwoch", "Donnerstag", "Freitag", "Samstag", "Sonntag"]
    static let slotNames = ["Fr\u{fc}hst\u{fc}ck", "Mittag", "Abend"]

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                generateButton
                planList
            }
            .navigationTitle("Wochenplan")
            .onboardingGear()
            .sheet(item: $pick) { p in
                RecipePickerView(wochentag: p.wochentag, slot: p.slot)
            }
            .overlay {
                if generating {
                    FortuneDiveOverlay()
                        .transition(.opacity)
                }
            }
            .alert("Generator-Hinweis", isPresented: Binding(
                get: { hinweis != nil },
                set: { if !$0 { hinweis = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(hinweis ?? "")
            }
        }
    }

    // MARK: ✨ Woche generieren

    private var generateButton: some View {
        Button {
            generiereWoche()
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "sparkles")
                Text("Woche generieren")
                    .font(Theme.serif(17, weight: .semibold))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
            .background(RoundedRectangle(cornerRadius: 16).fill(Theme.accent))
            .foregroundColor(Theme.accentText)
        }
        .buttonStyle(.plain)
        .disabled(generating)
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 4)
        .accessibilityHint("Ersetzt den Wochenplan durch neu generierte Gerichte.")
    }

    private func generiereWoche() {
        guard !generating else { return }
        generating = true
        // Deterministische Engine (seeded via weekday + Profil-Hash);
        // "Neu generieren" iteriert seed++.
        iteration += 1
        let prof = profile
        let iter = iteration
        // Kurze Fortune-Dive-Animation (1 s), dann gefüllter Plan.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
            let problem = RecipeGeneratorService.wocheGenerieren(
                context: context, profile: prof, iteration: iter,
                loggedIn: auth.isLoggedIn)
            generating = false
            hinweis = problem
        }
    }

    private func alternativFuer(day: Int, slot: Int) {
        guard !generating else { return }
        generating = true
        iteration += 1
        let prof = profile
        let iter = iteration
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
            let problem = RecipeGeneratorService.slotErsetzen(
                tag: day, slot: slot, context: context, profile: prof, iteration: iter,
                loggedIn: auth.isLoggedIn)
            generating = false
            hinweis = problem
        }
    }

    // MARK: Planliste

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
        let entry = entries.first { $0.wochentag == day && $0.slot == slot && !$0.isTrashed }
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
                        TrashService.removePlanEntry(entry, context: context,
                                                     loggedIn: auth.isLoggedIn)
                    }
                }
                .contextMenu {
                    Button {
                        suppressTap = false
                        alternativFuer(day: day, slot: slot)
                    } label: {
                        Label("Alternative generieren", systemImage: "sparkles")
                    }
                    Button(role: .destructive) {
                        suppressTap = false
                        if let entry {
                            TrashService.removePlanEntry(entry, context: context,
                                                         loggedIn: auth.isLoggedIn)
                        }
                    } label: {
                        Label("Entfernen", systemImage: "trash")
                    }
                }
                .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                    Button(role: .destructive) {
                        if let entry {
                            TrashService.removePlanEntry(entry, context: context,
                                                         loggedIn: auth.isLoggedIn)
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

// MARK: Fortune-Dive-Overlay (V1.2.0)

/// Kleine 1-s-Animation waehrend des Generierens: ein funkelnder Kreis
/// taucht ins Plan-Raster ein.
struct FortuneDiveOverlay: View {
    @State private var versinken: CGFloat = -80
    @State private var drehen: Double = 0
    @State private var opacity: Double = 0.95

    var body: some View {
        ZStack {
            Color.black.opacity(0.25)
            VStack(spacing: 16) {
                Image(systemName: "sparkles")
                    .font(.system(size: 44))
                    .foregroundColor(Theme.heroText)
                    .rotationEffect(.degrees(drehen))
                Text("Fortune Dive \u{2026}")
                    .font(Theme.serifItalic(18, weight: .semibold))
                    .foregroundColor(Theme.heroText)
            }
            .padding(28)
            .background(RoundedRectangle(cornerRadius: 24).fill(Theme.heroBackground))
            .offset(y: versinken)
        }
        .ignoresSafeArea()
        .onAppear {
            withAnimation(.easeInOut(duration: 0.9)) {
                versinken = 0
                drehen = 360
            }
        }
        .allowsHitTesting(true)
    }
}
