import SwiftUI
import Supabase

/// Login-Screen: erscheint vor/beim ersten Start (per fullScreenCover) und
/// laesst sich spaeter jederzeit im Zahnrad (eingebettet) erreichen.
/// Modus: Anmelden | Registrieren | Ohne Konto (Gast — kein Supabase-Call).
struct LoginView: View {
    /// true = als Karte im Einstellungs-Sheet; false = Fullscreen-Gate.
    var embedded: Bool = false
    /// Nach erfolgreichem Login/Gast-Wahl informieren (Gate schliessen).
    var onFinished: (() -> Void)?

    @EnvironmentObject private var auth: AuthService

    @State private var email = ""
    @State private var password = ""
    @State private var showEmailConfirmationHint = false
    @FocusState private var fieldFocused: Bool

    private var isRegisterIntent: Bool {
        if case .awaitingEmailConfirmation = auth.mode { return true }
        return false
    }

    var body: some View {
        Group {
            if embedded {
                inner
            } else {
                NavigationStack {
                    inner
                }
            }
        }
        .background(Theme.surface.ignoresSafeArea())
    }

    private var inner: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                hero
                fields
                actions
                statusArea
            }
            .padding(20)
        }
        .scrollDismissesKeyboard(.immediately)
    }

    private var hero: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Willkommen zurück")
                .font(Theme.serif(28))
                .foregroundColor(Theme.heroText)
            Text("Melde dich an, um Profil, Rezepte, Plan und Preise auf allen Geräten zu behalten.")
                .font(.footnote)
                .foregroundColor(Theme.heroText.opacity(0.75))
            Theme.signature
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(24)
        .background(RoundedRectangle(cornerRadius: 24).fill(Theme.heroBackground))
    }

    private var fields: some View {
        VStack(spacing: 12) {
            TextField("E-Mail", text: $email)
                .keyboardType(.emailAddress)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .textContentType(.emailAddress)
                .focused($fieldFocused)
                .padding(14)
                .background(RoundedRectangle(cornerRadius: 12).fill(.white))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.hairline))

            SecureField("Passwort", text: $password)
                .textContentType(isRegisterIntent ? .newPassword : .password)
                .focused($fieldFocused)
                .padding(14)
                .background(RoundedRectangle(cornerRadius: 12).fill(.white))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.hairline))
        }
    }

    private var actions: some View {
        VStack(spacing: 10) {
            // Anmelden
            Button {
                fieldFocused = false
                Task {
                    await auth.login(email: email, password: password)
                    if auth.isLoggedIn { onFinished?() }
                }
            } label: {
                Text(auth.isLoading ? "Bitte warten …" : "Anmelden")
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
            }
            .buttonStyle(AccentButtonStyle())
            .disabled(auth.isLoading || email.isEmpty || password.isEmpty)

            // Registrieren
            Button {
                fieldFocused = false
                Task {
                    await auth.register(email: email, password: password)
                    showEmailConfirmationHint = isAwaitingConfirmation
                    if auth.isLoggedIn { onFinished?() }
                }
            } label: {
                Text("Registrieren")
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
            }
            .buttonStyle(OutlineButtonStyle())
            .disabled(auth.isLoading || email.isEmpty || password.isEmpty)

            // Ohne Konto (Gast) — nur am Fullscreen-Gate, kein Supabase-Aufruf.
            if !embedded {
                Button {
                    auth.continueAsGuest()
                    onFinished?()
                } label: {
                    Text("Ohne Konto fortfahren (Gast)")
                        .font(.subheadline.weight(.medium))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                }
                .foregroundColor(.secondary)
            }

            // Passwort vergessen
            Button {
                Task { await auth.sendPasswordReset(to: email) }
            } label: {
                Text("Passwort vergessen?")
                    .font(.footnote)
            }
            .foregroundColor(Theme.accent)
            .disabled(email.isEmpty || auth.isLoading)
        }
    }

    private var isAwaitingConfirmation: Bool {
        if case .awaitingEmailConfirmation = auth.mode { return true }
        return false
    }

    @ViewBuilder
    private var statusArea: some View {
        // Email-Bestaetigung-Hinweis (Registro verlinkt).
        if showEmailConfirmationHint || isAwaitingConfirmation {
            HStack(alignment: .top, spacing: 8) {
                Text("📧")
                VStack(alignment: .leading, spacing: 4) {
                    Text("E-Mail-Bestätigung prüfen")
                        .font(.subheadline.weight(.semibold))
                    Text("Wir haben einen Bestätigungslink an \(auth.email ?? email) geschickt. Nach dem Bestätigen kannst du dich hier anmelden.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 12).fill(Theme.accent.opacity(0.12)))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.accent.opacity(0.35)))
        }
        if let message = auth.statusMessage {
            Text(message)
                .font(.footnote)
                .foregroundColor(auth.isError ? .red : .secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

// MARK: - Buttons

/// Orangefarbener Primärknopf (wie Hero-CTA).
struct AccentButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .foregroundColor(Theme.accentText)
            .background(Capsule().fill(Theme.accent.opacity(configuration.isPressed ? 0.75 : 1)))
            .contentShape(Rectangle())
    }
}

/// Umriss-Variante.
struct OutlineButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .foregroundColor(Theme.accentText)
            .background(Capsule().fill(Theme.accent.opacity(0.10)))
            .overlay(Capsule().strokeBorder(Theme.accent.opacity(0.5), lineWidth: 1))
            .contentShape(Rectangle())
    }
}
