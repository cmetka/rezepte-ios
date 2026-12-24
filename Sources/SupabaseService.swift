import Foundation
import Supabase

// MARK: - Konfiguration

/// Backend-Konstanten (Publishable Key ist oeffentlich einsetzbar,
/// Hardcoding hier ist gewollt — wie in `vorschlaege.regeln()` deterministisch).
enum SupabaseConfig {
    static let url = URL(string: "https://dljgplsxfdelxmtuhlpw.supabase.co")!
    static let publishableKey = "sb_publishable_JPZifD1N8yrakTAx5zq24Q_XE1b3GpC"
}

/// Zentraler Supabase-Client (Auth-Persistenz erfolgt im SDK via Keychain).
enum SupabaseService {
    static let client = SupabaseClient(
        supabaseURL: SupabaseConfig.url,
        supabaseKey: SupabaseConfig.publishableKey
    )
}

// MARK: - Wire-DTOs (snake_case wie im Postgres-Schema)

/// Eigene Wire-Struktur fuer Zutaten — identische Felder wie das lokale
/// `Ingredient` (SwiftData), damit jsonb <-> Modell 1:1 serialisieren.
struct IngredientWire: Codable, Equatable {
    let id: UUID
    let amount: String
    let unit: String
    let name: String

    init(from ingredient: Ingredient) {
        self.id = ingredient.id
        self.amount = ingredient.amount
        self.unit = ingredient.unit
        self.name = ingredient.name
    }

    var asIngredient: Ingredient {
        Ingredient(id: id, amount: amount, unit: unit, name: name)
    }
}

/// `profiles`-Zeile. Alle Remote-Felder optional gecodet, damit fehlende
/// Spalten/NULLs beim Pull nicht die Dekodierung sprengen.
struct ProfileRow: Codable {
    let id: UUID
    var email: String?
    var geraete: [String]?
    var ohne: [String]?
    var schwerpunkte: [String]?
    var ziel: String?
    var kcal_ziel: Int?
    var kcal_aktiv: Bool?
    var ernaehrung: String?
    var kochzeit: String?
    var budget: Double?
    var personen: Int?
    var kinder: Bool?
    var household_id: String?
    var updated_at: String?
}

/// `recipes`-Zeile (zutaten als jsonb-Array von `IngredientWire`).
struct RecipeRow: Codable {
    let id: UUID
    var user_id: UUID?
    var household_id: String?
    var name: String
    var kategorie: String?
    var dauer_min: Int?
    var kcal: Int?
    var portionen: Int?
    var schritte: String?
    var tipp: String?
    var tags: [String]?
    var zutaten: [IngredientWire]?
    var created_at: String?
    var updated_at: String?
    var deleted_at: String?
}

/// `plan_entries`-Zeile (Unique: user_id+week_start+wochentag+slot).
struct PlanEntryRow: Codable {
    var id: UUID?
    var user_id: UUID?
    var week_start: String?
    var wochentag: Int
    var slot: Int
    var recipe_id: UUID?
    var household_id: String?
    var updated_at: String?
    var deleted_at: String?
}

/// `price_overrides`-Zeile (Unique: user_id+zutat_key).
struct PriceOverrideRow: Codable {
    var id: UUID?
    var user_id: UUID?
    var zutat_key: String
    var preis: Double
    var updated_at: String?
    var deleted_at: String?
}

/// `price_catalog`-Zeile — global lesbar, wird von der App NUR gelesen
/// (Phase-Ausblick: Import via `CatalogImporter` spaeter triggern).
struct PriceCatalogRow: Codable {
    var zutat: String
    var markt: String?
    var artikel: String?
    var preis: Double
    var menge: Double?
    var einheit: String?
    var packung: String?
    var kategorie: String?
}

// MARK: - Zeit-/Mapping-Helfer

enum SyncClock {
    private static let utcFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.dateFormat = "yyyy-MM-dd'T'HH:mm:ss'Z'"
        return formatter
    }()

    /// ISO-8601-Stempel (Sekundenpraezision, UTC) fuer `updated_at`.
    static func isoNow() -> String {
        utcFormatter.string(from: Date())
    }

    /// ISO-Stempel fuer ein bestimmtes Datum (z. B. Soft-Delete-Zeitpunkt).
    static func isoNow(from date: Date) -> String {
        utcFormatter.string(from: date)
    }

    /// Tolerantes Parsen von Postgres-timestamptz-Strings.
    static func parseISO(_ raw: String?) -> Date? {
        guard let raw, !raw.isEmpty else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        for format in ["yyyy-MM-dd'T'HH:mm:ss.SSSXXXX",
                       "yyyy-MM-dd'T'HH:mm:ssXXXX",
                       "yyyy-MM-dd'T'HH:mm:ss.SSS",
                       "yyyy-MM-dd'T'HH:mm:ss",
                       "yyyy-MM-dd HH:mm:ss"] {
            formatter.dateFormat = format
            if let date = formatter.date(from: raw) { return date }
        }
        return nil
    }
}

// MARK: - Mapping lokales Modell <-> Wire

enum ProfileMapper {
    /// Wendet eine Remote-Zeile auf ein bestehendes lokales Profil an
    /// (updatedAt gewinnt — Aufrufer entscheidet via Zeitvergleich).
    static func apply(_ row: ProfileRow, to profile: HouseholdsProfile) {
        if let geraete = row.geraete { profile.geraete = Set(geraete) }
        if let ohne = row.ohne { profile.gemieden = Set(ohne) }
        if let schwerpunkte = row.schwerpunkte { profile.schwerpunkte = Set(schwerpunkte) }
        if let ziel = row.ziel { profile.ziel = ziel }
        profile.kcalAktiv = row.kcal_aktiv ?? profile.kcalAktiv
        if row.kcal_aktiv == true, let ziel = row.kcal_ziel {
            profile.kcalZiel = ziel
        }
        if let ernaehrung = row.ernaehrung, !ernaehrung.isEmpty {
            profile.ernaehrungsform = ernaehrung
        }
        if let kochzeit = row.kochzeit, !kochzeit.isEmpty {
            profile.kochzeiten = [kochzeit]
        }
        if let budget = row.budget {
            profile.wochenbudget = Int(min(250, max(10, budget.rounded())))
        }
        if let personen = row.personen {
            profile.personen = min(8, max(1, personen))
        }
        if let kinder = row.kinder { profile.kinder = kinder }
        if let hid = row.household_id { profile.householdID = hid }
        if let stamped = SyncClock.parseISO(row.updated_at) {
            profile.updatedAt = stamped
        }
    }
}

enum RecipeMapper {
    /// Wendet eine Remote-Zeile auf ein bestehendes lokales Rezept an
    /// (Last-Write: Felder ersetzen, Zutaten komplett).
    static func apply(_ row: RecipeRow, to recipe: Recipe) {
        recipe.name = row.name
        recipe.kategorie = row.kategorie
        recipe.dauerMin = row.dauer_min
        recipe.kcal = row.kcal
        if let portionen = row.portionen { recipe.portionen = portionen }
        if let schritte = row.schritte { recipe.steps = schritte }
        if let tipp = row.tipp, !tipp.isEmpty { recipe.notes = tipp }
        recipe.tags = row.tags ?? []
        if let zutaten = row.zutaten {
            recipe.ingredients = zutaten.map { $0.asIngredient }
        }
        recipe.cloudID = row.id
        recipe.householdID = row.household_id
        recipe.updatedAtISO = row.updated_at
    }

    static func makeLocal(_ row: RecipeRow) -> Recipe {
        let recipe = Recipe(
            name: row.name,
            ingredients: (row.zutaten ?? []).map { $0.asIngredient },
            steps: row.schritte ?? ""
        )
        recipe.dauerMin = row.dauer_min
        recipe.kcal = row.kcal
        recipe.tags = row.tags ?? []
        recipe.kategorie = row.kategorie
        if let portionen = row.portionen { recipe.portionen = portionen }
        if let tipp = row.tipp, !tipp.isEmpty { recipe.notes = tipp }
        recipe.cloudID = row.id
        recipe.householdID = row.household_id
        recipe.updatedAtISO = row.updated_at
        return recipe
    }
}
