import SwiftUI
import SwiftData

/// Karte fuer die Haushaltsverwaltung innerhalb des Konto-&-Sync-Segments:
/// - Ohne Haushalt: Name-Eingabe + „Haushalt anlegen“ (nur INSERT in
///   `households`; der DB-Trigger macht den Creator zum Owner).
/// - Als Owner: E-Mail-Eingabe + „Mitglied hinzufuegen“ via RPC
///   `add_household_member` (das Konto muss bereits existieren).
/// - Nicht-Owner sehen die Karte rein informativ (MitgliedListe).
private struct HouseholdAdminCard: View {
    @Environment(\.modelContext) private var context
    @StateObject private var household = HouseholdService.shared
    @State private var newName = ""
    @State private var memberEmail = ""
    var body: some View {
        Card {
            HStack {
                Label(household.householdName.map { "Haushalt „\($0)“" } ?? "Haushalt",
                      systemImage: "house.fill")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                if household.busy { ProgressView() }
            }

            if let message = household.message {
                Text(message)
                    .font(.footnote)
                    .foregroundStyle(household.isError ? Color.red : Color.green)
            }

            if household.householdID == nil {
                Text("Lege einen gemeinsamen Haushalt an. Du wirst automatisch Owner (der Datenbank-Trigger richtet das ein — die App greift dort nicht selbst ein).")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                TextField("z. B. Familie Metka", text: $newName)
                    .textFieldStyle(.roundedBorder)
                Button {
                    Task {
                        await household.createHousehold(named: newName, context: context)
                        newName = ""
                    }
                } label: {
                    Text("Haushalt anlegen")
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                }
                .buttonStyle(OutlineButtonStyle())
                .disabled(household.busy || newName.trimmingCharacters(in: .whitespaces).isEmpty)
            } else {
                if household.members.isEmpty {
                    Text("Noch bist du allein in diesem Haushalt.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } else {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Mitglieder (\(household.members.count))")
                            .font(.footnote.weight(.semibold))
                        ForEach(household.members) { member in
                            HStack(spacing: 6) {
                                Image(systemName: "person.crop.circle")
                                    .foregroundStyle(.secondary)
                                Text(member.user_id.uuidString.prefix(8))
                                    .font(.caption.monospaced())
                                if member.user_id.uuidString.lowercased() ==
                                    household.ownerID?.uuidString.lowercased() {
                                    Text("Owner")
                                        .font(.caption2.weight(.bold))
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(Capsule().fill(Color.accentColor.opacity(0.15)))
                                }
                            }
                        }
                    }
                }

                if household.isOwner {
                    Divider()
                    Text("Neues Mitglied (Konto muss bereits existieren):")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    TextField("konto@example.de", text: $memberEmail)
                        .textFieldStyle(.roundedBorder)
                        .keyboardType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Button {
                        Task {
                            await household.addMember(withEmail: memberEmail)
                            memberEmail = ""
                            await household.reload(context: context)
                        }
                    } label: {
                        Text("Mitglied hinzufügen")
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                    }
                    .buttonStyle(OutlineButtonStyle())
                    .disabled(household.busy
                              || memberEmail.trimmingCharacters(in: .whitespaces).isEmpty)
                } else {
                    Text("Nur der Haushalts-Owner kann Mitglieder hinzufügen.")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .task {
            await household.reload(context: context)
        }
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
