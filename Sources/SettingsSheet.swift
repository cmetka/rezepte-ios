import SwiftUI
import SwiftData

/// Einstellungs-Sheet hinter dem Zahnrad: zwei Segmente —
/// „Assistent“ (der Onboarding-Wizard) und „Konto & Sync“
/// (Login/Logout, Sync-Status, Handstoss).
struct SettingsSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @EnvironmentObject private var auth: AuthService
    @EnvironmentObject private var sync: SyncService

    enum Segment: String, CaseIterable, Identifiable {
        case assistant = "Assistent"
        case account = "Konto & Sync"
        var id: String { rawValue }
    }

    @State private var segment: Segment = .assistant
    @State private var showLoginCard = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("", selection: $segment.animation(.default)) {
                    ForEach(Segment.allCases) { seg in
                        Text(seg.rawValue).tag(seg)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 20)
                .padding(.top, 12)

                ScrollView {
                    if segment == .account {
                        accountSection
                    }
                }
                .scrollBounceBehavior(.basedOnSize)

                if segment == .assistant {
                    // Der Wizard bringt sein eigenes ScrollView/Layout mit.
                    OnboardingWizardView(firstLaunch: false)
                }
            }
            .background(Theme.surface.ignoresSafeArea())
            .navigationTitle("Einstellungen")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Fertig") { dismiss() }
                }
            }
        }
    }

    // MARK: - Konto & Sync

    private var accountSection: some View {
        VStack(alignment: .leading, spacing: 18) {
            heroMini

            // --- Konto ---
            if auth.isLoggedIn {
                Card {
                    Label(auth.email ?? "Angemeldet", systemImage: "person.crop.circle.fill")
                        .font(.subheadline.weight(.semibold))
                    Text("Profil, Rezepte, Plan und Preis-Overrides werden mit deinem Supabase-Konto synchronisiert.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Button {
                        Task { await auth.logout() }
                    } label: {
                        Text(auth.isLoading ? "Bitte warten …" : "Abmelden")
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                    }
                    .buttonStyle(OutlineButtonStyle())
                    .disabled(auth.isLoading)
                }
            } else {
                Card {
                    Label("Kein Konto verbunden", systemImage: "person.crop.circle.badge.questionmark")
                        .font(.subheadline.weight(.semibold))
                    Text(auth.isGuest
                         ? "Gastmodus: Alle Daten bleiben ausschließlich lokal."
                         : "Melde dich an, um deine Daten geräteübergreifend zu sichern.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)

                    if showLoginCard {
                        LoginView(embedded: true)
                    } else {
                        Button {
                            showLoginCard = true
                        } label: {
                            Text("Anmelden / Registrieren")
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                        }
                        .buttonStyle(AccentButtonStyle())
                    }
                }
            }

            // --- Sync ---
            Card {
                HStack {
                    Label("Cloud-Sync", systemImage: "arrow.triangle.2.circlepath.icloud")
                        .font(.subheadline.weight(.semibold))
                    Spacer()
                    if sync.isBusy {
                        ProgressView()
                    }
                }
                if let last = sync.lastSuccess {
                    Text("Letzter Sync: \(last.formatted(date: .abbreviated, time: .shortened))"
                         + (sync.lastActivitySummary.isEmpty ? "" : " · \(sync.lastActivitySummary)"))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } else {
                    Text("Noch kein Sync in dieser Sitzung.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                // Offline/Error: further local work + strategy-hint badge.
                if sync.conflictCount > 0 {
                    HStack(alignment: .top, spacing: 8) {
                        Text("⚠️")
                        VStack(alignment: .leading, spacing: 2) {
                            BadgePill(emoji: "🔄", title: "Sync-Konflikt")
                            Text("\(sync.conflictCount) Zeile(n) wurden auf dem Server inzwischen von einem anderen Gerät geändert. Deine Version bleibt lokal erhalten; ein erneuter „Jetzt synchronisieren“ holt den fremden Stand und gleicht ab.")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10)
                    .background(RoundedRectangle(cornerRadius: 10).fill(Color.yellow.opacity(0.14)))
                }
                if let error = sync.lastError {
                    HStack(alignment: .top, spacing: 8) {
                        Text("🛠")
                        VStack(alignment: .leading, spacing: 2) {
                            BadgePill(emoji: "☁️", title: "-sync-strategie-hinweis")
                            Text(error)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            Text("Die App arbeitet lokal weiter und versucht beim nächsten Speichern erneut.")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10)
                    .background(RoundedRectangle(cornerRadius: 10).fill(Color.orange.opacity(0.12)))
                }

                Button {
                    Task {
                        await SyncService.shared.pullAndMerge(context: context)
                        await SyncService.shared.pushAll(context: context, reason: "Handstoss")
                    }
                } label: {
                    Text("Jetzt synchronisieren")
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                }
                .buttonStyle(AccentButtonStyle())
                .disabled(!auth.isLoggedIn || sync.isBusy)

                if !auth.isLoggedIn {
                    Text("Ohne Anmeldung läuft alles offline — es werden keine Netzwerkzugriffe gestartet.")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }

            // --- Haushalt ---
            if auth.isLoggedIn {
                HouseholdAdminCard()
            }

            // --- Ausblick: Preiskatalog (global lesbar) ---
            Card {
                Label("Preiskatalog (Ausblick)", systemImage: "basket")
                    .font(.subheadline.weight(.semibold))
                Text("Der globale `price_catalog` wird künftig beim Start gelesen und in den lokalen Katalogimporter eingespeist — schreiben kann die App ihn bewusst nicht. Dieser Lesepfad ist vorbereitet; der Trigger folgt in einer späteren Phase.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(20)
    }

    private var heroMini: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Dein Zuhause, deine Rezepte")
                .font(Theme.serif(20))
                .foregroundColor(Theme.heroText)
            Theme.signature
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .background(RoundedRectangle(cornerRadius: 18).fill(Theme.heroBackground))
    }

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
}
