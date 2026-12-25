import Foundation
import SwiftData

enum SeedData {
    static func seedIfNeeded(context: ModelContext) {
        let count = (try? context.fetchCount(FetchDescriptor<Recipe>())) ?? 0
        guard count == 0 else { return }
        for recipe in allRecipes() {
            context.insert(recipe)
        }
        try? context.save()
    }

    private static func recipe(_ name: String,
                               dauerMin: Int? = nil,
                               kcal: Int? = nil,
                               tags: [String] = [],
                               ingredients: [(String, String, String)],
                               steps: String) -> Recipe {
        Recipe(
            name: name,
            ingredients: ingredients.map { Ingredient(amount: $0.0, unit: $0.1, name: $0.2) },
            steps: steps,
            dauerMin: dauerMin,
            kcal: kcal,
            tags: tags
        )
    }

    static func allRecipes() -> [Recipe] {
        [
            recipe("Spaghetti Carbonara", dauerMin: 25, kcal: 720,
                   tags: ["viel_fleisch", "eiweissreich"], ingredients: [
                ("400", "g", "Spaghetti"),
                ("150", "g", "Speck (Guanciale oder Bauchspeck)"),
                ("4", "Stk", "Eigelb"),
                ("60", "g", "Pecorino Romano, frisch gerieben"),
                ("1", "Prise", "schwarzer Pfeffer")
            ], steps: """
Salzwasser aufsetzen und die Spaghetti al dente kochen, dabei eine Tasse Nudelwasser zur\u{fc}ckbehalten.
Inzwischen den Speck in einer gro\u{df}en Pfanne ohne zus\u{e4}tzliches Fett knusprig auslassen.
Eigelb mit Pecorino und reichlich schwarzem Pfeffer glatt r\u{fc}hren.
Spaghetti abgie\u{df}en, sofort mit dem Speck vermengen und von der Herdplatte nehmen.
Ei-K\u{e4}se-Mischung mit etwas Nudelwasser unters R\u{fc}hren geben, bis eine cremige Sauce entsteht. Nicht mehr aufkochen, sonst gerinnt das Ei.
"""),

            recipe("Kartoffelsuppe", dauerMin: 40, kcal: 380,
                   tags: ["ballaststoffreich", "leicht"], ingredients: [
                ("800", "g", "mehligkochende Kartoffeln"),
                ("2", "Stk", "Karotten"),
                ("1", "Stk", "Zwiebel"),
                ("1", "l", "Gem\u{fc}sebr\u{fc}he"),
                ("200", "ml", "Sahne"),
                ("2", "EL", "Butter"),
                ("1", "Bund", "Petersilie")
            ], steps: """
Kartoffeln sch\u{e4}len und w\u{fc}rfeln, Karotten in Scheiben schneiden, Zwiebel fein w\u{fc}rfeln.
Butter in einem gro\u{df}en Topf schmelzen, Zwiebel darin glasig d\u{fc}nsten.
Kartoffeln und Karotten zugeben, kurz mitd\u{fc}nsten und mit Br\u{fc}he abl\u{f6}schen.
Ca. 20 Minuten weich kochen, dann Sahne zugeben und alles glatt p\u{fc}rieren.
Mit Salz und Pfeffer abschmecken und mit gehackter Petersilie servieren.
"""),

            recipe("Ofengem\u{fc}se mit Paprika", dauerMin: 45, kcal: 350,
                   tags: ["ballaststoffreich", "leicht"], ingredients: [
                ("500", "g", "K\u{fc}rbis"),
                ("2", "Stk", "rote Paprika"),
                ("300", "g", "Zucchini"),
                ("1", "Stk", "rote Zwiebel"),
                ("4", "EL", "Oliven\u{f6}l"),
                ("2", "TL", "getrockneter Thymian"),
                ("1", "Prise", "Salz und Pfeffer")
            ], steps: """
Backofen auf 200\u{00b0}C Ober-/Unterhitze vorheizen und ein Backblech mit Backpapier belegen.
K\u{fc}rbis halbieren, Kerne entfernen; K\u{fc}rbis, Paprika, Zucchini und Zwiebel in mundgerechte St\u{fc}cke schneiden.
Gem\u{fc}se auf dem Blech verteilen, mit \u{d6}l betr\u{e4}ufeln und mit Thymian, Salz und Pfeffer w\u{fc}rzen.
Im Ofen ca. 30\u{2013}35 Minuten rosa gebraten und leicht karamellisiert garen.
Hei\u{df} servieren, dazu passt Baguette oder Joghurt-Dip.
"""),

            recipe("Bowl mit H\u{e4}hnchen", dauerMin: 30, kcal: 650,
                   tags: ["eiweissreich", "viel_fleisch"], ingredients: [
                ("300", "g", "Reis"),
                ("400", "g", "H\u{e4}hnchenbrustfilet"),
                ("1", "Stk", "Avocado"),
                ("100", "g", "Edamame"),
                ("1", "Stk", "Gurke"),
                ("2", "EL", "Sojasauce"),
                ("1", "Stk", "Limette")
            ], steps: """
Reis nach Packungsanleitung kochen und lauwarm abk\u{fc}hlen lassen.
H\u{e4}hnchen in Streifen schneiden und in einer Pfanne mit wenig \u{d6}l goldbraun braten, mit Sojasauce abl\u{f6}schen.
Gurke und Avocado in Scheiben bzw. W\u{fc}rfel schneiden, Edamame kurz blanchieren.
Alle Komponenten in Schalen anrichten und mit Limettensaft betr\u{e4}ufeln.
Nach Belieben mit Sesam und Chili-Flocken bestreuen.
"""),

            recipe("Pfannkuchen", dauerMin: 25, kcal: 480,
                   tags: ["kinder", "schnell"], ingredients: [
                ("250", "g", "Mehl"),
                ("300", "ml", "Milch"),
                ("3", "Stk", "Eier"),
                ("2", "EL", "Zucker"),
                ("1", "Prise", "Salz"),
                ("1", "EL", "Butter zum Ausbacken")
            ], steps: """
Mehl, Milch, Eier, Zucker und Salz zu einem glatten Teig verr\u{fc}hren, 10 Minuten quellen lassen.
Einen Schuss \u{d6}l oder Butter in einer beschichteten Pfanne erhitzen.
Eine Kelle Teig hineingeben und durch Schwenken gleichm\u{e4}\u{df}ig verteilen.
Von jeder Seite goldbraun backen und warm halten, bis der Teig aufgebraucht ist.
Mit Apfelmus, Marmelade oder Zimt-Zucker servieren.
"""),

            recipe("Chili sin Carne", dauerMin: 35, kcal: 560,
                   tags: ["ballaststoffreich", "vegan", "vorkochen"], ingredients: [
                ("240", "g", "Kidneybohnen (abgetropft)"),
                ("400", "g", "gehackte Tomaten aus der Dose"),
                ("150", "g", "Mais aus der Dose"),
                ("1", "Stk", "Zwiebel"),
                ("2", "Stk", "Knoblauchzehen"),
                ("1", "Stk", "rote Chilischote"),
                ("2", "TL", "Kreuzk\u{fc}mmel"),
                ("200", "g", "Reis")
            ], steps: """
Reis nach Packungsanleitung kochen.
Zwiebel, Knoblauch und Chili fein w\u{fc}rfeln und in \u{d6}l glasig d\u{fc}nsten.
Tomaten, Kidneybohnen und Mais zugeben und 15 Minuten k\u{f6}cheln lassen.
Mit Kreuzk\u{fc}mmel, Salz und Pfeffer w\u{fc}rzen; wer mag, erg\u{e4}nzt etwas Kakaopulver f\u{fc}r Tiefe.
Chili mit dem Reis anrichten und mit frischem Koriander garnieren.
""")
        ]
    }
}
