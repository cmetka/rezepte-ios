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

    @Relationship(deleteRule: .cascade, inverse: \PlanEntry.recipe)
    var planEntries: [PlanEntry]

    init(name: String, ingredients: [Ingredient], steps: String) {
        self.name = name
        self.ingredients = ingredients
        self.steps = steps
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

    init(wochentag: Int, slot: Int, recipe: Recipe?) {
        self.wochentag = wochentag
        self.slot = slot
        self.recipe = recipe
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

    init(zutatKey: String, preis: Double) {
        self.zutatKey = zutatKey
        self.preis = preis
    }
}
