import Foundation
import SwiftData

/// V1.3 Soft-Delete-Adapter: Alle UI-Loeschungen laufen ab jetzt darueber,
/// damit eingeloggte Konten ihre Loeschungen remote spiegeln koennen
/// (`deleted_at = now()` statt echtem `context.delete`).
///
/// - Geloeschte Rezepte: aus ui-Listen via `isTrashed` ausblendbar; Plan-
///   Referenzen werden mit entkoppelt (Eintraege ebenso soft-deleted).
/// - Wiederbelebung: beim Neu-Belegen eines Slots/Overrides setzt der
///   SyncService beim Upsert `deleted_at = null` mit in den Payload.
/// - Echter lokaler Rasen-Abtrag: `purgeTrashed` (nach Server-Bestaetigung
///   im Pull) entfernt die Zeilen endgueltig aus SwiftData.
@MainActor
enum TrashService {

    // MARK: - Plan

    /// Plan-Slot loesen: Entry soft-deleten (bei logged-in) oder hart loeschen (Gast).
    static func removePlanEntry(_ entry: PlanEntry, context: ModelContext, loggedIn: Bool) {
        if loggedIn, let cloudID = entry.cloudID {
            entry.deletedAt = Date()
            entry.recipe = nil
            _ = cloudID
        } else if loggedIn {
            // Ohne cloudID noch nie gesynced: gefahrlos hart loeschen.
            context.delete(entry)
        } else {
            context.delete(entry)
        }
        try? context.save()
    }

    /// Rezept entfernen: Rezept soft-deleten und alle abhaengigen Plan-Eintraege mit.
    static func removeRecipe(_ recipe: Recipe, context: ModelContext, loggedIn: Bool) {
        let affected = recipe.planEntries
        if loggedIn, recipe.cloudID != nil {
            recipe.deletedAt = Date()
            for entry in affected {
                entry.deletedAt = Date()
                entry.recipe = nil
            }
        } else {
            for entry in affected {
                context.delete(entry)
            }
            context.delete(recipe)
        }
        try? context.save()
    }

    /// Preis-Override entfernen ("Katalogwert wiederherstellen"): soft, damit
    /// beim Pull die Zeile mit `deleted_at != null` erkannt und Revive via
    /// Upsert (deleted_at: nil im Payload) moeglich bleibt.
    static func removeOverride(_ override: PriceOverride, context: ModelContext, loggedIn: Bool) {
        if loggedIn, override.cloudID != nil {
            override.deletedAt = Date()
        } else {
            context.delete(override)
        }
        try? context.save()
    }

    // MARK: - Housekeeping

    /// Entfernt weich geloeschte Zeilen endgueltig (nach Server-Bestaetigung).
    static func purgeTrashed(context: ModelContext) {
        for entity in [Recipe.self, PlanEntry.self, PriceOverride.self] {
            let descriptor = FetchDescriptor(entity)
            guard let rows = try? context.fetch(descriptor) else { continue }
            for row in rows {
                let trashed: Bool
                if let recipe = row as? Recipe { trashed = recipe.isTrashed }
                else if let entry = row as? PlanEntry { trashed = entry.isTrashed }
                else if let override = row as? PriceOverride { trashed = override.isTrashed }
                else { trashed = false }
                if trashed { context.delete(row) }
            }
        }
        try? context.save()
    }
}
