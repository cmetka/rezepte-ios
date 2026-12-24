import SwiftUI
import SwiftData

/// Onboarding-Assistent (V1.1): 5 Schritte mit Segmentleiste (x/5) und
/// Signatur wie das Dashboard. Beim allerersten Start full-screen, danach
/// jederzeit ueber das Zahnrad.
struct OnboardingWizardView: View {
    /// true = erster Start (Assistent speichert das Profil zwingend beim Abschluss);
    /// false = sp\u{e4}ter aufgerufen (Profil wird aktualisiert statt neu angelegt).
    let firstLaunch: Bool

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @EnvironmentObject private var auth: AuthService

    @State private var step = 0

    // Schritt 1: Markt
    @State private var maerkte: Set<String> = []
    // Schritt 2: Budget
    @State private var budget: Double = 50
    @State private var personen = 2
    @State private var kinder = false
    // Schritt 3: Kueche
    @State private var geraete: Set<String> = []
    // Schritt 4: Wie du isst
    @State private var ziel: String? = nil
    @State private var kcalAktiv = false
    @State private var kcalZiel: Double = 2000
    @State private var ernaehrungsform = "alles"
    @State private var gemieden: Set<String> = []
    // Schritt 5: Vorlieben
    @State private var schwerpunkte: Set<String> = []
    @State private var kochzeiten: Set<String> = []

    var body: some View {
        VStack(spacing: 0) {
            // Segmentleiste oben (x/5)
            segmentBar

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    // Dunkle Hero-Kachel mit Serif-Headline + Signatur
                    heroCard

                    switch step {
                    case 0: marktStep
                    case 1: budgetStep
                    case 2: kuecheStep
                    case 3: essenStep
                    default: vorliebenStep
                    }

                    actionRow
                }
                .padding(20)
            }
        }
        .background(Theme.surface.ignoresSafeArea())
        .onAppear(perform: hydrateFromExistingProfile)
    }

    // MARK: - Kopf

    private var segmentBar: some View {
        VStack(spacing: 10) {
            HStack(spacing: 6) {
                ForEach(0..<5, id: \.self) { i in
                    Capsule()
                        .fill(i <= step ? Theme.accent : Theme.hairline)
                        .frame(height: 5)
                }
            }
            HStack {
                Text("Schritt \(step + 1)/5")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                if firstLaunch {
                    Button("Sp\u{e4}ter") {
                        UserDefaults.standard.set(true, forKey: "hasCompletedOnboarding")
                        dismiss()
                    }
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 12)
        .animation(.easeInOut(duration: 0.2), value: step)
    }

    private var heroCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(headline)
                .font(Theme.serif(26))
                .foregroundColor(Theme.heroText)
            Text(subline)
                .font(.subheadline)
                .foregroundColor(Theme.heroText.opacity(0.8))
            Theme.signature
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .background(RoundedRectangle(cornerRadius: 24).fill(Theme.heroBackground))
    }

    private var headline: String {
        ["Dein Markt", "Dein Budget", "Deine K\u{fc}che", "Wie du isst", "Deine Vorlieben"][step]
    }

    private var subline: String {
        [
            "Wo kaufst du dein Wochenessen ein?",
            "Was darf die Woche kosten \u{2013} f\u{fc}r wie viele Personen?",
            "Welche Ger\u{e4}te stehen dir zur Verf\u{fc}gung?",
            "Ziel, Kalorien und was nie auf den Teller kommt.",
            "Worauf hast du besonders Lust?"
        ][step]
    }

    private var actionRow: some View {
        HStack(spacing: 12) {
            if step > 0 {
                Button {
                    withAnimation { step -= 1 }
                } label: {
                    Text("Zur\u{fc}ck")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
            }

            Button {
                advance()
            } label: {
                Text(step == 4 ? "Los geht's" : "Weiter")
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .tint(Theme.accent)
        }
        .padding(.top, 6)
    }

    // MARK: - Schritt 1: Dein Markt

    private var marktStep: some View {
        Card {
            Text("W\u{e4}hle deine M\u{e4}rkte (Mehrfachauswahl m\u{f6}glich). Sie erscheinen zun\u{e4}chst als Markierung im Warenkorb.")
                .font(.footnote)
                .foregroundStyle(.secondary)
            FlowLayout(spacing: 8) {
                ForEach(ProfileOptions.maerkte, id: \.id) { m in
                    pill(m.emoji, m.titel, id: m.id, selection: $maerkte)
                }
            }
        }
    }

    // MARK: - Schritt 2: Dein Budget

    private var budgetStep: some View {
        Card {
            Label {
                Text("Wochenbudget (\(Int(budget)) \u{20ac})")
            } icon: {
                Text("\u{1f525}")
            }
            .font(Theme.serif(17))
            Slider(value: $budget, in: 10...250, step: 1)
                .tint(Theme.accent)

            Stepper(value: $personen, in: 1...8) {
                Label {
                    Text("Personen: \(personen)")
                } icon: {
                    Text("\u{1f46b}")
                }
            }
            Toggle(isOn: $kinder) {
                Label {
                    Text(kinder ? "Haushalt mit Kindern" : "Ohne Kinder")
                } icon: {
                    Text("\u{1f476}")
                }
            }
            .tint(Theme.accent)
        }
    }

    // MARK: - Schritt 3: Deine Kueche

    private var kuecheStep: some View {
        Card {
            Text("Tippe alles an, was du besitzt \u{2013} Rezeptvorschl\u{e4}ge beachten es sp\u{e4}ter.")
                .font(.footnote)
                .foregroundStyle(.secondary)
            FlowLayout(spacing: 8) {
                ForEach(ProfileOptions.geraete, id: \.id) { g in
                    togglePill(g.emoji, g.titel, id: g.id, selection: $geraete)
                }
            }
        }
    }

    // MARK: - Schritt 4: Wie du isst

    private var essenStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            Card {
                Text("Ziel")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.secondary)
                FlowLayout(spacing: 8) {
                    ForEach(ProfileOptions.ziele, id: \.id) { z in
                        singlePill(z.emoji, z.titel, id: z.id, selection: $ziel)
                    }
                }

                Toggle(isOn: $kcalAktiv) {
                    Label {
                        Text("Kalorienziel beachten")
                    } icon: {
                        Text("\u{1f522}")
                    }
                }
                .tint(Theme.accent)

                if kcalAktiv {
                    Stepper(value: $kcalZiel, in: 1200...4200, step: 100) {
                        Text("kcal pro Tag: \(Int(kcalZiel))")
                    }
                }
            }

            Card {
                Text("Ern\u{e4}hrungsform")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.secondary)
                FlowLayout(spacing: 8) {
                    ForEach(ProfileOptions.ernaehrungsformen, id: \.id) { f in
                        PillButton(emoji: f.id == "alles" ? "\u{1f37d}\u{fe0f}" : "\u{1f343}",
                                   title: f.titel,
                                   isActive: ernaehrungsform == f.id)
                        {
                            ernaehrungsform = f.id
                        }
                    }
                }
            }

            Card {
                Text("Was soll nie auf den Teller?")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.secondary)
                FlowLayout(spacing: 8) {
                    ForEach(ProfileOptions.gemieden, id: \.id) { g in
                        togglePill(g.emoji, g.titel, id: g.id, selection: $gemieden)
                    }
                }
            }
        }
    }

    // MARK: - Schritt 5: Deine Vorlieben

    private var vorliebenStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            Card {
                Text("Schwerpunkte")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.secondary)
                FlowLayout(spacing: 8) {
                    ForEach(ProfileOptions.schwerpunkte, id: \.id) { s in
                        togglePill(s.emoji, s.titel, id: s.id, selection: $schwerpunkte)
                    }
                }
            }
            Card {
                Text("Kochzeit")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.secondary)
                FlowLayout(spacing: 8) {
                    ForEach(ProfileOptions.kochzeiten, id: \.id) { k in
                        PillButton(emoji: "\u{23f1}\u{fe0f}",
                                   title: k.titel,
                                   isActive: kochzeiten.contains(k.id))
                        {
                            toggle(&kochzeiten, k.id)
                        }
                    }
                }
            }
        }
    }

    // MARK: - Bausteine

    private struct Card<Content: View>: View {
        @ViewBuilder let content: () -> Content
        var body: some View {
            VStack(alignment: .leading, spacing: 12) {
                content()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .background(RoundedRectangle(cornerRadius: 16).fill(.white))
            .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Theme.hairline, lineWidth: 1))
        }
    }

    private func pill(_ emoji: String, _ titel: String, id: String,
                      selection: Binding<Set<String>>) -> some View {
        PillButton(emoji: emoji, title: titel, isActive: selection.wrappedValue.contains(id)) {
            toggle(&selection.wrappedValue, id)
        }
    }

    private func togglePill(_ emoji: String, _ titel: String, id: String,
                            selection: Binding<Set<String>>) -> some View {
        PillButton(emoji: emoji, title: titel, isActive: selection.wrappedValue.contains(id)) {
            toggle(&selection.wrappedValue, id)
        }
    }

    private func singlePill(_ emoji: String, _ titel: String, id: String?,
                            selection: Binding<String?>) -> some View {
        PillButton(emoji: emoji, title: titel, isActive: selection.wrappedValue == id) {
            if id == nil { return }
            if selection.wrappedValue == id {
                selection.wrappedValue = nil
            } else {
                selection.wrappedValue = id
            }
        }
    }

    private func toggle(_ set: inout Set<String>, _ value: String) {
        if set.contains(value) {
            set.remove(value)
        } else {
            set.insert(value)
        }
    }

    // MARK: - Persistenz

    private func hydrateFromExistingProfile() {
        guard let profile = ProfileService.load(context: context) else { return }
        maerkte = profile.maerkte
        budget = Double(profile.wochenbudget)
        personen = profile.personen
        kinder = profile.kinder
        geraete = profile.geraete
        ziel = profile.ziel
        kcalAktiv = profile.kcalAktiv
        if let k = profile.kcalZiel { kcalZiel = Double(k) }
        ernaehrungsform = profile.ernaehrungsform
        gemieden = profile.gemieden
        schwerpunkte = profile.schwerpunkte
        kochzeiten = profile.kochzeiten
    }

    private func advance() {
        if step < 4 {
            withAnimation { step += 1 }
            return
        }
        finish()
    }

    private func finish() {
        if firstLaunch {
            context.insert(HouseholdsProfile(
                maerkte: maerkte,
                wochenbudget: Int(budget),
                personen: personen,
                kinder: kinder,
                geraete: geraete,
                ziel: ziel,
                kcalAktiv: kcalAktiv,
                kcalZiel: kcalAktiv ? Int(kcalZiel) : nil,
                ernaehrungsform: ernaehrungsform,
                gemieden: gemieden,
                schwerpunkte: schwerpunkte,
                kochzeiten: kochzeiten
            ))
        } else if let profile = ProfileService.load(context: context) {
            profile.maerkte = maerkte
            profile.wochenbudget = Int(budget)
            profile.personen = personen
            profile.kinder = kinder
            profile.geraete = geraete
            profile.ziel = ziel
            profile.kcalAktiv = kcalAktiv
            profile.kcalZiel = kcalAktiv ? Int(kcalZiel) : nil
            profile.ernaehrungsform = ernaehrungsform
            profile.gemieden = gemieden
            profile.schwerpunkte = schwerpunkte
            profile.kochzeiten = kochzeiten
        } else {
            context.insert(HouseholdsProfile(
                maerkte: maerkte,
                wochenbudget: Int(budget),
                personen: personen,
                kinder: kinder,
                geraete: geraete,
                ziel: ziel,
                kcalAktiv: kcalAktiv,
                kcalZiel: kcalAktiv ? Int(kcalZiel) : nil,
                ernaehrungsform: ernaehrungsform,
                gemieden: gemieden,
                schwerpunkte: schwerpunkte,
                kochzeiten: kochzeiten
            ))
        }
        try? context.save()
        UserDefaults.standard.set(true, forKey: "hasCompletedOnboarding")
        if auth.isLoggedIn {
            // Nur eingeloggte Konten: Profil sofort rausschieben.
            Task { await SyncService.shared.pushProfileAfterOnboarding(context: context) }
        }
        dismiss()
    }
}
