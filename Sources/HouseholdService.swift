import Foundation
import SwiftData
import Supabase

/// Haushalts-Verwaltung (KORREKTUR-Semantik):
/// - Anlegen: NUR INSERT in `households`. Der DB-Trigger macht den
///   Ersteller automatisch zum Owner in `household_members` — die App
///   schreibt dort KEINEN eigenen Insert (serverseitig gesperrt).
/// - Mitglied hinzufuegen (nur Owner, UI nur fuer Owner): RPC-Aufruf
///   `add_household_member(hid, member_email)` — das Konto muss bereits
///   existieren; sonst kommt "user not found" o.ae. zurueck und wird
///   freundlich gemeldet.
@MainActor
final class HouseholdService: ObservableObject {
    static let shared = HouseholdService()

    @Published var busy = false
    @Published var message: String?
    @Published var isError = false
    @Published private(set) var householdID: String?
    @Published private(set) var householdName: String?
    @Published private(set) var members: [HouseholdMemberRow] = []
    @Published private(set) var isOwner = false
    /// UserID des Owners (fuer die Liste im UI).
    @Published private(set) var ownerID: UUID?

    private let client = SupabaseService.client

    // MARK: Membership laden

    /// Laedt Mitgliedschaft+Haushalt frisch (Pull/SettingsSheet-Aufbau).
    func reload(context: ModelContext) async {
        guard let session = try? await client.auth.session else {
            reset()
            return
        }
        let uid = session.user.id
        busy = true
        defer { busy = false }
        do {
            let memberships: [HouseholdMemberRow] = try await client.database
                .from("household_members")
                .select()
                .eq("user_id", value: uid.uuidString)
                .execute()
                .value
            guard let membership = memberships.first,
                  let hid = membership.household_id else {
                reset()
                // Profil mit vorhandener householdID verdrahten, falls dort
                // etwas haengt, aber Membership fehlt -> nichts tun.
                return
            }
            householdID = hid
            let households: [HouseholdRow] = try await client.database
                .from("households")
                .select()
                .eq("id", value: hid)
                .execute()
                .value
            householdName = households.first?.name
            isOwner = households.first?.created_by == uid
            ownerID = households.first?.created_by
            let memberRows: [HouseholdMemberUserIDRow] = try await client.database
                .from("household_members")
                .select("user_id")
                .eq("household_id", value: hid)
                .execute()
                .value
            members = memberRows.map { HouseholdMemberRow(
                household_id: hid, user_id: $0.user_id, rolle: nil) }
            // Profil mit der zurueckgelieferten household_id aktualisieren.
            syncProfileHousehold(hid, context: context)
            message = nil
        } catch {
            reset()
            message = "Haushalt konnte nicht geladen werden: \(Self.friendly(error))"
            isError = true
        }
    }

    private func syncProfileHousehold(_ hid: String, context: ModelContext) {
        let descriptor = FetchDescriptor<HouseholdsProfile>()
        guard let profile = (try? context.fetch(descriptor))?.first else { return }
        if profile.householdID != hid {
            profile.householdID = hid
            try? context.save()
        }
    }

    private func reset() {
        householdID = nil
        householdName = nil
        isOwner = false
        ownerID = nil
        members = []
    }

    // MARK: Haushalt anlegen

    /// Legt den Haushalt an. Der Creator wird per DB-Trigger Owner in
    /// household_members — deshalb hier bewusst KEIN Member-Insert.
    func createHousehold(named name: String, context: ModelContext) async {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            showError("Bitte einen Namen für den Haushalt angeben.")
            return
        }
        busy = true
        defer { busy = false }
        do {
            let inserted: [HouseholdRow] = try await client.database
                .from("households")
                .insert(HouseholdInsertPayload(name: trimmed))
                .select()
                .execute()
                .value
            guard let created = inserted.first, let hid = created.id?.uuidString else {
                showError("Der Haushalt wurde angelegt, aber ohne ID zurückgegeben.")
                return
            }
            householdID = hid
            householdName = created.name
            isOwner = true
            ownerID = created.created_by
            members = []
            message = "Haushalt „\(created.name)“ angelegt."
            isError = false
            syncProfileHousehold(hid, context: context)
            // Profil mit neuer household_id nachziehen (stiller Push).
            await SyncService.shared.pushProfileAfterOnboarding(context: context)
        } catch {
            showError("Haushalt konnte nicht angelegt werden: \(Self.friendly(error))")
        }
    }

    // MARK: Mitglied hinzufuegen (RPC, nur Owner-UI sichtbar)

    func addMember(withEmail emailRaw: String) async {
        guard isOwner else {
            showError("Nur Haushalts-Owner können Mitglieder hinzufügen.")
            return
        }
        guard let hid = householdID else {
            showError("Erst einen Haushalt anlegen.")
            return
        }
        let email = emailRaw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard email.contains("@"), email.contains(".") else {
            showError("Bitte eine gültige E-Mail-Adresse eingeben.")
            return
        }
        busy = true
        defer { busy = false }
        do {
            // Konto muss bereits existieren; sonst meldet die DB
            // 'user not found' — die geben wir 1:1 freundlich weiter.
            _ = try await client.database
                .rpc("add_household_member",
                     params: AddHouseholdMemberParams(hid: hid, member_email: email))
                .execute()
            message = "„\(email)“ wurde zum Haushalt hinzugefügt."
            isError = false
        } catch {
            showError("Mitglied konnte nicht hinzugefügt werden: \(Self.friendly(error))")
        }
    }

    private func showError(_ text: String) {
        message = text
        isError = true
    }

    /// Verbraucherfreundlich formulierte Fehlermeldungen statt Rohcodes.
    nonisolated static func friendly(_ error: Error) -> String {
        if let postgrestError = error as? PostgrestError {
            let raw = postgrestError.message.lowercased()
            if raw.contains("user not found") || raw.contains("no rows") {
                return "Für diese E-Mail existiert noch kein Konto. Bitte erst registrieren."
            }
            if raw.contains("permission") || raw.contains("policy") {
                return "Das war nicht erlaubt — nur der Haushalts-Owner kann das."
            }
            return postgrestError.message
        }
        return error.localizedDescription
    }
}

// MARK: - Zeilen/Payloads

struct HouseholdRow: Codable {
    let id: UUID?
    var name: String?
    var created_by: UUID?
    var created_at: String?
}

struct HouseholdInsertPayload: Encodable {
    var name: String
}

struct HouseholdMemberRow: Codable, Identifiable {
    var household_id: String?
    var user_id: UUID
    var rolle: String?
    var id: UUID { user_id }
}

struct HouseholdMemberUserIDRow: Codable {
    var user_id: UUID
}

/// Exakte Parameter-Namensgebung fuer RPC add_household_member.
struct AddHouseholdMemberParams: Encodable {
    var hid: String
    var member_email: String
}
