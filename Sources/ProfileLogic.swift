import Foundation
import SwiftData

/// Optionen-Katalog + Logik des Haushaltsprofils (Onboarding V1.1).
struct Opt: Identifiable, Hashable {
    let id: String
    let emoji: String
    let titel: String
}

enum ProfileOptions {
    // Schritt 1: Maerkte
    static let maerkte: [Opt] = [
        Opt(id: "lidl", emoji: "\u{1f6d2}", titel: "Lidl"),
        Opt(id: "netto", emoji: "\u{1f6d2}", titel: "Netto"),
        Opt(id: "aldi_nord", emoji: "\u{1f6d2}", titel: "Aldi Nord"),
        Opt(id: "aldi_sued", emoji: "\u{1f6d2}", titel: "Aldi S\u{fc}d"),
        Opt(id: "rewe", emoji: "\u{1f6d2}", titel: "REWE"),
        Opt(id: "penny", emoji: "\u{1f6d2}", titel: "Penny"),
        Opt(id: "edeka", emoji: "\u{1f6d2}", titel: "Edeka"),
        Opt(id: "kaufland", emoji: "\u{1f6d2}", titel: "Kaufland")
    ]

    /// Profil-ID -> Anzeigename (fuer Angebots-Badges u. a.).
    static func marktTitel(_ id: String) -> String {
        maerkte.first { $0.id == id.lowercased() }?.titel
            ?? id.prefix(1).uppercased() + id.dropFirst()
    }

    // Schritt 3: Geraete
    static let geraete: [Opt] = [
        Opt(id: "herd", emoji: "\u{1f525}", titel: "Herd"),
        Opt(id: "backofen", emoji: "\u{2668}\u{fe0f}", titel: "Backofen"),
        Opt(id: "heissluftfritteuse", emoji: "\u{1f4a8}", titel: "Hei\u{df}luftfritteuse"),
        Opt(id: "mikrowelle", emoji: "\u{1f4e1}", titel: "Mikrowelle"),
        Opt(id: "kuechenmaschine", emoji: "\u{1f916}", titel: "K\u{fc}chenmaschine"),
        Opt(id: "schnellkochtopf", emoji: "\u{23f2}\u{fe0f}", titel: "Schnellkochtopf"),
        Opt(id: "grill", emoji: "\u{1f356}", titel: "Grill")
    ]

    // Schritt 4: Ziele
    static let ziele: [Opt] = [
        Opt(id: "egal", emoji: "\u{1f37d}\u{fe0f}", titel: "Egal"),
        Opt(id: "abnehmen", emoji: "\u{2696}\u{fe0f}", titel: "Abnehmen"),
        Opt(id: "muskeln", emoji: "\u{1f4aa}", titel: "Muskeln"),
        Opt(id: "halten", emoji: "\u{1f3af}", titel: "Halten")
    ]

    // Schritt 4: Ernaehrungsformen
    static let ernaehrungsformen: [Opt] = [
        Opt(id: "alles", emoji: "\u{1f37d}\u{fe0f}", titel: "Alles"),
        Opt(id: "flexitarisch", emoji: "\u{1f343}", titel: "Flexitarisch"),
        Opt(id: "pescetarisch", emoji: "\u{1f41f}", titel: "Pescetarisch"),
        Opt(id: "vegetarisch", emoji: "\u{1f957}", titel: "Vegetarisch"),
        Opt(id: "vegan", emoji: "\u{1f33f}", titel: "Vegan")
    ]

    // Schritt 4: Gemiedene Kategorien
    static let gemieden: [Opt] = [
        Opt(id: "fisch", emoji: "\u{1f41f}", titel: "Fisch"),
        Opt(id: "meeresfruechte", emoji: "\u{1f990}", titel: "Meeresfr\u{fc}chte"),
        Opt(id: "schwein", emoji: "\u{1f416}", titel: "Schwein"),
        Opt(id: "alkohol", emoji: "\u{1f377}", titel: "Alkohol"),
        Opt(id: "laktose", emoji: "\u{1f95b}", titel: "Laktose"),
        Opt(id: "gluten", emoji: "\u{1f33e}", titel: "Gluten"),
        Opt(id: "nuesse", emoji: "\u{1f95c}", titel: "N\u{fc}sse"),
        Opt(id: "ei", emoji: "\u{1f95a}", titel: "Ei")
    ]

    // Schritt 5: Schwerpunkte
    static let schwerpunkte: [Opt] = [
        Opt(id: "keto", emoji: "\u{1f951}", titel: "Keto"),
        Opt(id: "ballaststoffreich", emoji: "\u{1f33e}", titel: "Ballaststoffreich"),
        Opt(id: "eiweissreich", emoji: "\u{1f4aa}", titel: "Eiwei\u{df}reich"),
        Opt(id: "viel_fleisch", emoji: "\u{1f969}", titel: "Viel Fleisch"),
        Opt(id: "leicht", emoji: "\u{1fa74}", titel: "Leicht"),
        Opt(id: "schnell", emoji: "\u{26a1}", titel: "Schnell"),
        Opt(id: "kinder", emoji: "\u{1f9d2}", titel: "Kinder"),
        Opt(id: "vorkochen", emoji: "\u{1f4e6}", titel: "Vorkochen")
    ]

    // Schritt 5: Kochzeiten
    static let kochzeiten: [Opt] = [
        Opt(id: "bis15", emoji: "\u{23f1}\u{fe0f}", titel: "bis 15 Min"),
        Opt(id: "bis30", emoji: "\u{23f1}\u{fe0f}", titel: "bis 30 Min"),
        Opt(id: "bis45", emoji: "\u{23f1}\u{fe0f}", titel: "bis 45 Min"),
        Opt(id: "bis60", emoji: "\u{23f1}\u{fe0f}", titel: "bis 60 Min"),
        Opt(id: "mind60", emoji: "\u{23f1}\u{fe0f}", titel: "mind. 60 Min")
    ]
}

/// MussIch-Nicht-Mapping: Kategorie -> Zutaten-Stichwoerter (wortanfangs-
/// basiert, case-insensitive). Nur offline Heuristik gegen Seed-/Eigenrezepte.
enum AvoidRules {
    /// Stichwoerter je Kategorie-ID (kleingeschrieben).
    static let keywords: [String: [String]] = [
        "fisch": ["fisch", "lachs", "thunfisch", "thun", "forelle", "kabeljau", "dorsch", "hering"],
        "meeresfruechte": ["garnele", "garnelen", "shrimp", "krabbe", "krabben", "muschel", "muscheln",
                           "hummer", "scampi", "tintenfisch", "calamari", "auster"],
        "schwein": ["schwein", "speck", "guanciale", "pancetta", "kassler", "bauch", "salami",
                    "schinken", "wiener", "bratwurst", "gyros", "pull", "hackfleisch"],
        "alkohol": ["wein", "bier", "rum", "cognac", "likoer", "sherry", "champagner", "prosecco"],
        "laktose": ["milch", "sahne", "k\u{e4}se", "k\u{e4}se", "gouda", "parmesan", "pecorino", "mozzarella",
                    "feta", "butter", "joghurt", "quark", "schmand", "cr\u{e8}me"],
        "gluten": ["mehl", "spaghetti", "nudel", "nudeln", "pasta", "brot", "baguette", "br\u{f6}tchen",
                   "m\u{fc}sli", "kuchen", "pfannkuchen", "wraps", "bulgur", "couscous"],
        "nuesse": ["nuss", "n\u{fc}sse", "mandel", "mandeln", "erdnuss", "erdn\u{fc}sse", "cashew",
                   "walnuss", "haselnuss", "pistazie", "marzipan"],
        "ei": ["ei", "eier", "eigelb", "eiwei\u{df}", "omelett", "r\u{fc}hrei"]
    ]

    /// Prueft, ob eine Zutat die gemiedene Kategorie trifft.
    static func hits(category: String, zutatName: String) -> Bool {
        guard let keys = keywords[category] else { return false }
        let lowered = zutatName.lowercased()
        let words = lowered.split { $0.isWhitespace || $0.isPunctuation || $0.isSymbol }
            .map(String.init)
        for key in keys {
            // Wortanfangs-Matching (auch innerhalb von Zusammensetzungen),
            // damit "eigelb" fuer "ei" zaehlt, "Beilage" aber nicht.
            if words.contains(where: { $0.hasPrefix(key) }) { return true }
        }
        return false
    }

    /// Erste Kategorie, die von mindestens einer Zutat getroffen wird.
    static func firstHit(categories: Set<String>, recipe: Recipe) -> String? {
        for category in categories.sorted() {
            for zutat in recipe.ingredients {
                if hits(category: category, zutatName: zutat.name) {
                    return category
                }
            }
        }
        return nil
    }
}

/// Service rund um das einzelne HouseholdsProfile.
enum ProfileService {
    /// Laedt das (einzige) Profil oder nil, wenn der Assistent noch nie
    /// abgeschlossen wurde.
    static func load(context: ModelContext) -> HouseholdsProfile? {
        let descriptor = FetchDescriptor<HouseholdsProfile>()
        let all = (try? context.fetch(descriptor)) ?? []
        return all.first
    }

    /// Fuegt ein neues Profil ein und speichert.
    @discardableResult
    static func save(_ profile: HouseholdsProfile, context: ModelContext) {
        context.insert(profile)
        try? context.save()
    }
}

/// Badge-Ableitung: welche Rezeptmerkmale passen zum Profil?
enum RecipeBadges {
    /// Liefert (Emoji, Titel)-Paare fuer Rezept-Zeilen/-Detail.
    static func badges(for recipe: Recipe, profile: HouseholdsProfile?) -> [(emoji: String, titel: String)] {
        var result: [(emoji: String, titel: String)] = []

        if let dauer = recipe.dauerMin, dauer <= 30 {
            result.append((emoji: "\u{26a1}", titel: "\(dauer) Min"))
        }
        if let kcal = recipe.kcal, kcal <= 600 {
            result.append((emoji: "\u{1fa74}", titel: "\(kcal) kcal"))
        }

        let t = Set(recipe.tags)
        if t.contains("keto") { result.append((emoji: "\u{1f951}", titel: "Keto")) }
        if t.contains("ballaststoffreich") { result.append((emoji: "\u{1f33e}", titel: "Ballaststoffe")) }
        if t.contains("eiweissreich") || t.contains("viel_fleisch") { result.append((emoji: "\u{1f969}", titel: "Protein")) }
        if t.contains("leicht") { result.append((emoji: "\u{1fa74}", titel: "Leicht")) }
        let dauerIstLangsam = (recipe.dauerMin ?? 99) > 30
        if t.contains("schnell") && dauerIstLangsam { result.append((emoji: "\u{26a1}", titel: "Schnell")) }
        if t.contains("kinder") { result.append((emoji: "\u{1f9d2}", titel: "Kinder")) }
        if t.contains("vorkochen") { result.append((emoji: "\u{1f4e6}", titel: "Meal Prep")) }

        // Profil-Schwerpunkte verstaerken passende Badges (je Badge nur einmal).
        var seen = Set(result.map { $0.titel })
        if let profile {
            for focus in profile.schwerpunkte.sorted() {
                switch focus {
                case "keto":
                    if t.contains("keto") && !seen.contains("Keto") {
                        result.append((emoji: "\u{1f951}", titel: "Keto")); seen.insert("Keto")
                    }
                case "ballaststoffreich":
                    if t.contains("ballaststoffreich") && !seen.contains("Ballaststoffe") {
                        result.append((emoji: "\u{1f33e}", titel: "Ballaststoffe")); seen.insert("Ballaststoffe")
                    }
                case "eiweissreich":
                    if (t.contains("eiweissreich") || t.contains("viel_fleisch")) && !seen.contains("Protein") {
                        result.append((emoji: "\u{1f969}", titel: "Protein")); seen.insert("Protein")
                    }
                case "leicht":
                    if t.contains("leicht") && !seen.contains("Leicht") {
                        result.append((emoji: "\u{1fa74}", titel: "Leicht")); seen.insert("Leicht")
                    }
                case "schnell":
                    if t.contains("schnell") && !seen.contains("Schnell") {
                        result.append((emoji: "\u{26a1}", titel: "Schnell")); seen.insert("Schnell")
                    }
                case "kinder":
                    if t.contains("kinder") && !seen.contains("Kinder") {
                        result.append((emoji: "\u{1f9d2}", titel: "Kinder")); seen.insert("Kinder")
                    }
                case "vorkochen":
                    if t.contains("vorkochen") && !seen.contains("Meal Prep") {
                        result.append((emoji: "\u{1f4e6}", titel: "Meal Prep")); seen.insert("Meal Prep")
                    }
                default:
                    break
                }
            }
        }

        // Dedupliziere identische (Emoji,Titel)-Paare.
        var out: [(emoji: String, titel: String)] = []
        var pairs = Set<String>()
        for pair in result where !pairs.contains(pair.emoji + "\u{1f}" + pair.titel) {
            pairs.insert(pair.emoji + "\u{1f}" + pair.titel)
            out.append(pair)
        }
        return out
    }
}
