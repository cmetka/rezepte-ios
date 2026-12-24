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
