import Foundation
import Supabase
import SwiftUI

/// Verwaltet den Auth-Lebenszyklus (Registrieren/Anmelden/Abmelden/
/// Passwort-Reset) gegen Supabase. Die Session-Persistenz uebernimmt das
/// SDK (Keychain, asymmetric tokens) — der Restore passiert beim App-Start
/// in `restoreIfNeeded()` und haengt die loggedIn-Flags publishend um.
@MainActor
final class AuthService: ObservableObject {
    /// Etwas solider: State-Enum fuer alle UI-Zustaende.
    enum Mode: Equatable {
        case loggedOut
        case awaitingEmailConfirmation(email: String)
        case loggedIn
        case guest
    }

    @Published private(set) var mode: Mode = .loggedOut
    @Published var isLoading = false
    @Published var statusMessage: String?
    @Published var isError = false
    @Published private(set) var currentEmail: String?

    private let client: SupabaseClient
    private var restored = false

    /// UserDefaults-Schluessel: Gast-Wahl wurde einmal bestaetigt.
    static let guestChoiceKey = "hasChosenGuestMode"

    init(client: SupabaseClient = SupabaseService.client) {
        self.client = client
    }

    var isLoggedIn: Bool { mode == .loggedIn }
    var isGuest: Bool { mode == .guest }
    var email: String? {
        if case .awaitingEmailConfirmation(let mail) = mode { return mail }
        return currentEmail
    }

    // MARK: - Restore

    /// Liest die persistierte Session (Keychain via SDK) — idempotent.
    func restoreIfNeeded() async {
        guard !restored else { return }
        restored = true
        do {
            let session = try await client.auth.session
            mode = .loggedIn
            currentEmail = session.user.email
            statusMessage = "Angemeldet als \(session.user.email ?? "Unbekannt")"
            isError = false
        } catch {
            // Keine (mehr gueltige) Session: Offline-Start als Gast/Anonym,
            // Bewertung erst nach Interaktion in der UI.
            mode = .loggedOut
        }
    }

    // MARK: - Register

    /// Legt den Account an. Antwortet ohne Session -> Mailbestaetigung
    /// erwartet (Hinweis in der UI, `-registro-verlinkt`-Modal im Login).
    func register(email: String, password: String) async {
        guard Self.isValid(email: email) else {
            statusMessage = "Bitte eine gueltige E-Mail-Adresse eingeben."
            isError = true
            return
        }
        guard password.count >= 6 else {
            statusMessage = "Passwort: mindestens 6 Zeichen."
            isError = true
            return
        }
        isLoading = true
        defer { isLoading = false }
        do {
            let response = try await client.auth.signUp(email: email, password: password)
            if response.session != nil {
                // Auto-Bestaetigung aktiv: direkt angemeldet.
                mode = .loggedIn
                currentEmail = email
                statusMessage = "Konto erstellt — willkommen!"
                isError = false
            } else {
                mode = .awaitingEmailConfirmation(email: email)
                statusMessage = "Bitte bestaetige die E-Mail (\(email))."
                isError = false
            }
        } catch let error as AuthError {
            statusMessage = Self.friendly(error)
            isError = true
        } catch {
            statusMessage = "Registrierung fehlgeschlagen: \(error.localizedDescription)"
            isError = true
        }
    }

    // MARK: - Login / Logout

    func login(email: String, password: String) async {
        guard Self.isValid(email: email) else {
            statusMessage = "Bitte eine gueltige E-Mail-Adresse eingeben."
            isError = true
            return
        }
        isLoading = true
        defer { isLoading = false }
        do {
            _ = try await client.auth.signIn(email: email, password: password)
            mode = .loggedIn
            currentEmail = email
            statusMessage = "Angemeldet."
            isError = false
        } catch let error as AuthError {
            statusMessage = Self.friendly(error)
            isError = true
        } catch {
            statusMessage = "Anmeldung fehlgeschlagen: \(error.localizedDescription)"
            isError = true
        }
    }

    func logout() async {
        isLoading = true
        defer { isLoading = false }
        try? await client.auth.signOut()
        mode = .loggedOut
        currentEmail = nil
        UserDefaults.standard.removeObject(forKey: Self.guestChoiceKey)
        statusMessage = "Abgemeldet. Deine Daten bleiben lokal erhalten."
        isError = false
    }

    // MARK: - Password Reset

    func sendPasswordReset(to email: String) async {
        guard Self.isValid(email: email) else {
            statusMessage = "Bitte eine gueltige E-Mail-Adresse eingeben."
            isError = true
            return
        }
        isLoading = true
        defer { isLoading = false }
        do {
            try await client.auth.resetPasswordForEmail(email)
            statusMessage = "Reset-Link gesendet an \(email)."
            isError = false
        } catch let error as AuthError {
            statusMessage = Self.friendly(error)
            isError = true
        } catch {
            statusMessage = "Senden fehlgeschlagen: \(error.localizedDescription)"
            isError = true
        }
    }

    // MARK: - Gast

    /// "Ohne Konto": rein lokal, KEIN Supabase-Aufruf — exakt das alte
    /// Offline-Verhalten (Sync-Service tut nichts ohne Session).
    func continueAsGuest() {
        mode = .guest
        UserDefaults.standard.set(true, forKey: Self.guestChoiceKey)
        statusMessage = "Gastmodus: alles bleibt lokal auf diesem Geraet."
        isError = false
    }

    // MARK: - Helpers

    static func isValid(email: String) -> Bool {
        let trimmed = email.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.contains("@"), trimmed.contains("."),
              !trimmed.hasPrefix("@"), !trimmed.hasSuffix("@") else { return false }
        return trimmed.range(of: #"^[^@\s]+@[^@\s]+\.[^@\s]+$"#, options: .regularExpression) != nil
    }

    /// Straffe deutsche Fehlermeldungen ohne Stacktrace-Noise.
    nonisolated static func friendly(_ error: AuthError) -> String {
        let message = error.localizedDescription
        let lowered = message.lowercased()
        if lowered.contains("invalid login") || lowered.contains("invalid credentials") {
            return "E-Mail oder Passwort falsch."
        }
        if lowered.contains("already registered") || lowered.contains("already exists") {
            return "Dieses Konto existiert bereits — bitte anmelden."
        }
        if lowered.contains("not confirmed") {
            return "Bitte zuerst die E-Mail bestaetigen."
        }
        if lowered.contains("rate limit") {
            return "Zu viele Versuche — kurz warten und erneut probieren."
        }
        return message
    }
}
