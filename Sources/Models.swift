import Foundation
import SwiftData

/// Eine Zutat mit freiem Mengenfeld (als Text), Einheit und Namen.
struct Ingredient: Codable, Hashable, Identifiable {
    var id = UUID()
    var amount: String
    var unit: String
    var name: String

    init(id: UUID = UUID(), amount: String = "", unit: String = "", name: String = "") {
        self.id = id
        self.amount = amount
        self.unit = unit
        self.name = name
    }
}

@Model
final class Recipe {
    var name: String
    /// Zutatenliste als eingebettetes, kodierbares Array.
    var ingredients: [Ingredient]
    /// Mehrzeiliger Zubereitungstext.
    var steps: String

    // V1.1: Profil-relevante Merkmale (optional, fuer Badges/Filters).
    /// Gesamtdauer in Minuten (optional).
    var dauerMin: Int?
    /// Kalorien pro Portion (optional).
    var kcal: Int?
    /// Freie Schlagworte, z. B. "viel_fleisch", "schnell", "leicht".
    var tags: [String]

    // V1.3 (Cloud-Sync): Felder passend zur Supabase-Tabelle `recipes`.
    /// Kategorie/Schlagwort-Ueberschrift (Generator-Archetyp oder leer).
    var kategorie: String?
    /// Portionenzahl des Rezepts (optional).
    var portionen: Int?
    /// Zubereitungstipp (entspricht `tipp` remote).
    var notes: String?
    /// Stabile Wolken-ID fuer Supabase-Sync (uuid-Spalte `recipes.id`).
    var cloudID: UUID?
    /// V1.3 Schema-Upgrade: Familien-Sharing (Spalte `household_id`,
    /// Nullable — Sharing-UI kommt spaeter; Feld nur fuer Paritaet).
    var householdID: String?
    /// V1.3: serverseitig gepflegtes `updated_at` (Trigger) — hier nur
    /// Spiegel des letzten bekannten Stands fuer Konflikt-Vergleiche.
    var updatedAt: Date?
    /// V1.3: Soft-Delete (`deleted_at`); echter loakal-Loeschpfad: nach
    /// Server-Bestaetigung im Pull (`purgeAcknowledged`).
    var deletedAt: Date?

    /// Rezept ist weich geloescht (wartet auf Sync-Spiegelung).
    var isTrashed: Bool { deletedAt != nil }

    @Relationship(deleteRule: .cascade, inverse: \PlanEntry.recipe)
    var planEntries: [PlanEntry]

    init(name: String,
         ingredients: [Ingredient],
         steps: String,
         dauerMin: Int? = nil,
         kcal: Int? = nil,
         tags: [String] = [],
         kategorie: String? = nil,
         portionen: Int? = nil,
         notes: String? = nil) {
        self.name = name
        self.ingredients = ingredients
        self.steps = steps
        self.dauerMin = dauerMin
        self.kcal = kcal
        self.tags = tags
        self.kategorie = kategorie
        self.portionen = portionen
        self.notes = notes
        self.cloudID = nil
        self.householdID = nil
        self.updatedAt = nil
        self.deletedAt = nil
        self.planEntries = []
    }
}

@Model
final class PlanEntry {
    /// Wochentag 0 = Montag ... 6 = Sonntag
    var wochentag: Int
    /// Mahlzeit 0 = Fr\u{fc}hst\u{fc}ck, 1 = Mittag, 2 = Abend
    var slot: Int

    var recipe: Recipe?

    // V1.3 (Cloud-Sync, Schema-Upgrade):
    /// ISO-Montagsdatum "yyyy-MM-dd" der KW dieses Eintrags (Pflichtfeld
    /// `week_start`, Unique: user_id+week_start+wochentag+slot).
    var weekStart: String?
    /// Stable Wolken-ID der Zeile `plan_entries.id`.
    var cloudID: UUID?
    /// Haushaltszuordnung (Nullable, Paritaet zur Tabelle).
    var householdID: String?
    /// Letzter bekannter Server-Stempel (Trigger `updated_at`).
    var updatedAt: Date?
    /// Soft-Delete-Marker (`deleted_at`); Revive via Upsert mit null.
    var deletedAt: Date?

    /// Zeile ist weich geloescht.
    var isTrashed: Bool { deletedAt != nil }

    init(wochentag: Int, slot: Int, recipe: Recipe?,
         weekStart: String? = nil) {
        self.wochentag = wochentag
        self.slot = slot
        self.recipe = recipe
        self.weekStart = weekStart ?? WeekClock.currentMondayISO()
        self.cloudID = nil
        self.householdID = nil
        self.updatedAt = nil
        self.deletedAt = nil
    }
}

/// Ein Preiskatalog-Eintrag aus `Prices/catalog.csv` (bereits reduziert auf den
/// guenstigsten Grundpreis pro Zutat; siehe `CatalogImporter`).
@Model
final class CatalogPrice {
    /// Original-Schreibweise der Zutat aus dem Katalog.
    var zutat: String
    /// Kleingeschrieben, getrimmt; Schluessel fuer Case-insensitive Suche.
    var zutatKey: String
    /// Markt (z.B. "Lidl", "Netto") oder leer.
    var markt: String
    var artikel: String
    /// Preis in EUR fuer die angegebene `menge`.
    var preis: Double
    /// Packungsinhalt, bezogen auf `basisEinheit`.
    var menge: Double
    /// Basiseinheit: "g", "ml" oder "stk".
    var basisEinheit: String

    /// Grundpreis je Basiseinheit in EUR.
    var preisProBasis: Double {
        menge > 0 ? preis / menge : 0
    }

    init(zutat: String, markt: String, artikel: String, preis: Double,
         menge: Double, basisEinheit: String) {
        self.zutat = zutat
        self.zutatKey = zutat.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        self.markt = markt
        self.artikel = artikel
        self.preis = preis
        self.menge = menge
        self.basisEinheit = basisEinheit
    }
}

/// Manuell vom Nutzer uebersteuerter Preis fuer eine aggregierte
/// Einkaufslisten-Zeile. Schluessel ist der Zutatenname (case-insensitive),
/// `preis` ist der Gesamtpreis der Zeile in EUR.
@Model
final class PriceOverride {
    var zutatKey: String
    var preis: Double

    // V1.3 (Cloud-Sync, Schema-Upgrade):
    var cloudID: UUID?
    /// Letzter bekannter Server-Stempel (Trigger `updated_at`).
    var updatedAt: Date?
    /// Soft-Delete-Marker (`deleted_at`); Revive via Upsert mit null.
    var deletedAt: Date?

    /// Zeile ist weich geloescht.
    var isTrashed: Bool { deletedAt != nil }

    init(zutatKey: String, preis: Double) {
        self.zutatKey = zutatKey
        self.preis = preis
        self.cloudID = nil
        self.updatedAt = nil
        self.deletedAt = nil
    }
}

/// Haushaltsprofil des Onboarding-Assistenten (V1.1) — genau eine Zeile.
/// Alle Auswahl-IDs sind stabile Kleinschreibungs-Schluessel.
@Model
final class HouseholdsProfile {
    var id: UUID

    /// Schritt 1: Maerkte ("lidl", "netto") — derzeit nur Markierung im Warenkorb.
    var maerkte: Set<String>
    /// Schritt 2: Wochenbudget in EUR (10...250).
    var wochenbudget: Int
    /// Schritt 2: Personenzahl (1...8).
    var personen: Int
    /// Schritt 2: Haushalt mit Kindern?
    var kinder: Bool
    /// Schritt 3: Geraete ("herd", "backofen", "heissluftfritteuse", "mikrowelle",
    /// "kuechenmaschine", "schnellkochtopf", "grill").
    var geraete: Set<String>
    /// Schritt 4: Ziel ("egal", "abnehmen", "muskeln", "halten").
    var ziel: String?
    /// Schritt 4: Kalorienzielpflege aktiv?
    var kcalAktiv: Bool
    /// Schritt 4: Kalorienziel (1200...4200, Schrittweite 100).
    var kcalZiel: Int?
    /// Schritt 4: Ernaehrungsform ("alles", "flexitarisch", "pescetarisch",
    /// "vegetarisch", "vegan").
    var ernaehrungsform: String
    /// Schritt 4: "Nie auf den Teller" ("fisch", "meeresfruechte", "schwein",
    /// "alkohol", "laktose", "gluten", "nuesse", "ei").
    var gemieden: Set<String>
    /// Schritt 5: Schwerpunkte ("keto", "ballaststoffreich", "eiweissreich",
    /// "viel_fleisch", "leicht", "schnell", "kinder", "vorkochen").
    var schwerpunkte: Set<String>
    /// Schritt 5: Kochzeiten ("bis15", "bis30", "bis45", "bis60", "mind60").
    var kochzeiten: Set<String>
    /// V1.3 (Cloud-Sync): letzter bekannter `updated_at`-Stempel (Server).
    var updatedAt: Date?
    /// V1.3 (Schema-Upgrade): Haushalt des Profils (nullable bis families-Sharing).
    var householdID: String?

    init(maerkte: Set<String> = [],
         wochenbudget: Int = 50,
         personen: Int = 2,
         kinder: Bool = false,
         geraete: Set<String> = [],
         ziel: String? = nil,
         kcalAktiv: Bool = false,
         kcalZiel: Int? = nil,
         ernaehrungsform: String = "alles",
         gemieden: Set<String> = [],
         schwerpunkte: Set<String> = [],
         kochzeiten: Set<String> = []) {
        self.id = UUID()
        self.maerkte = maerkte
        self.wochenbudget = wochenbudget
        self.personen = personen
        self.kinder = kinder
        self.geraete = geraete
        self.ziel = ziel
        self.kcalAktiv = kcalAktiv
        self.kcalZiel = kcalZiel
        self.ernaehrungsform = ernaehrungsform
        self.gemieden = gemieden
        self.schwerpunkte = schwerpunkte
        self.kochzeiten = kochzeiten
        self.updatedAt = nil
        self.householdID = nil
    }
}

// MARK: - ISO-Stempel-Bridges (Konflikt-Ordnung ueber Strings)

extension HouseholdsProfile {
    /// Serverstempel als ISO-String (Sync-Baseline/Vergleich).
    var updatedAtISO: String? {
        get { updatedAt.map { SyncClock.isoNow(from: $0) } }
        set { updatedAt = newValue.flatMap { SyncClock.parseISO($0) } }
    }
}

extension Recipe {
    var updatedAtISO: String? {
        get { updatedAt.map { SyncClock.isoNow(from: $0) } }
        set { updatedAt = newValue.flatMap { SyncClock.parseISO($0) } }
    }
}

extension PlanEntry {
    var updatedAtISO: String? {
        get { updatedAt.map { SyncClock.isoNow(from: $0) } }
        set { updatedAt = newValue.flatMap { SyncClock.parseISO($0) } }
    }
}

extension PriceOverride {
    var updatedAtISO: String? {
        get { updatedAt.map { SyncClock.isoNow(from: $0) } }
        set { updatedAt = newValue.flatMap { SyncClock.parseISO($0) } }
    }
}
