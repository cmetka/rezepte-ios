import Foundation
import SwiftData

// MARK: - Rezeptgenerator (V1.2.0)
//
// Vollstaendig offlineer, deterministischer Generator: komponiert komplette
// Gerichte (Name, Zutaten mit Mengen, Schritte, Dauer, kcal, Kostenschaetzung)
// aus Archetypen- und Slot-Bausteinen. Grundlage sind ausschliesslich die
// eingelesenen `CatalogPrice`-Bestaende (Preiskatalog). Die Hausstands-Regeln
// (Geraete-Superset, Ernaehrungsform, "Nie auf den Teller", Kochzeit, kcal-
// Ziel, Budget, Abwechslung) folgen dem Vorbild `vorschlaege.regeln()` aus
// dem Home-Assistant-Adventspaket (ha-rezepte/custom_components/rezepte).

// MARK: Deterministischer Zufall (SplitMix64)

/// Kleiner, schneller, deterministischer Zufallszahlengenerator.
struct SeededRandom {
    private var state: UInt64

    init(seed: UInt64) {
        state = seed
    }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    /// Gleichverteilter Index in 0 ..< upper (immer >= 0).
    mutating func below(_ upper: Int) -> Int {
        guard upper > 1 else { return 0 }
        return Int(next() % UInt64(upper))
    }

    mutating func element<T>(_ arr: [T]) -> T? {
        guard !arr.isEmpty else { return nil }
        return arr[below(arr.count)]
    }

    /// Index proportional zu positiven Gewichten.
    mutating func weighted(_ weights: [Int]) -> Int {
        let total = weights.reduce(0, +)
        guard total > 0 else { return 0 }
        var roll = Int(next() % UInt64(total))
        for (idx, w) in weights.enumerated() {
            roll -= w
            if roll < 0 { return idx }
        }
        return weights.count - 1
    }

    mutating func shuffled<T>(_ arr: [T]) -> [T] {
        var copy = arr
        guard copy.count > 1 else { return copy }
        for i in stride(from: copy.count - 1, through: 1, by: -1) {
            let j = below(i + 1)
            copy.swapAt(i, j)
        }
        return copy
    }
}

/// Stabiler FNV-1a-Hash (Hasher.seed ist pro Prozess zufaellig, daher eigener Hash).
enum StableHash {
    static func fnv1a(_ s: String) -> UInt64 {
        var h: UInt64 = 0xCBF2_9CE4_8422_2325
        for byte in s.utf8 {
            h ^= UInt64(byte)
            h = h &* 0x100_0000_01B3
        }
        return h
    }
}

// MARK: - Lebensmittelpool

/// Rollen der Katalog-Artikel in der Komposition.
enum ItemClass: String, CaseIterable, Hashable {
    case fleisch
    case fisch
    case pflanzProtein
    case ei
    case kaeseMilch
    case gemuese
    case obst
    case satt
    case wuerzung
    case fett
    case suess
    case sonst
}

/// Ein Katalog-Artikel mit abgeleiteter Rolle (klassifiziert aus der
/// Katalog-Kategorie + Stichwort-Heuristik).
final class PantryItem {
    let key: String           // zutatKey
    let name: String          // bereinigt, ohne "(TK)"-Suffix
    let klasse: ItemClass
    let basis: String         // "g" | "ml" | "stk"
    let preisProBasis: Double
    let kategorie: String

    init(cp: CatalogPrice) {
        let roh = cp.zutat.trimmingCharacters(in: .whitespacesAndNewlines)
        if let range = roh.range(of: " (") {
            name = String(roh[..<range.lowerBound])
        } else {
            name = roh
        }
        key = cp.zutatKey
        // CSV hat keine Kategorie-Spalte; Klassifikation laeuft rein ueber
        // die Stichwort-Heuristik in classify().
        kategorie = ""
        basis = cp.basisEinheit
        preisProBasis = cp.preisProBasis
        klasse = RecipeGenerator.classify(zutatKey: cp.zutatKey, kategorie: kategorie)
    }
}

// MARK: - Plantypen

/// Berechnete Zutatenzeile: Mengen gelten pro Erwachsenen-Portion.
struct PlannedIngredient {
    var itemKey: String
    var name: String
    var mengePP: Double
    var basis: String
    var klasse: ItemClass
    var preisProBasis: Double
    var kcalJeBasis: Double

    /// Skaliert der kcal-Regler diese Zutat mit? (Fett/Gewuerz/Suesses fix.)
    var skaliertMitKcal: Bool {
        klasse != .wuerzung && klasse != .fett && klasse != .suess && klasse != .sonst
    }

    var kcalPP: Double {
        mengePP * kcalJeBasis
    }

    func mengeGesamt(esser: Double) -> Double {
        mengePP * max(1, esser)
    }

    func kosten(esser: Double) -> Double {
        mengeGesamt(esser: esser) * preisProBasis
    }

    /// Anzeige ("300", "g").
    func angezeigteMenge(esser: Double) -> (menge: String, einheit: String) {
        let roh = mengeGesamt(esser: esser)
        var gerundet: Double
        if roh >= 50 {
            gerundet = (roh / 5).rounded() * 5
        } else {
            gerundet = roh.rounded()
        }
        if gerundet < 1 { gerundet = 1 }
        let text = gerundet.truncatingRemainder(dividingBy: 1) == 0
            ? String(Int(gerundet))
            : String(format: "%.1f", gerundet)
        let einheit: String
        switch basis {
        case "stk": einheit = "Stk."
        case "ml": einheit = "ml"
        default: einheit = "g"
        }
        return (text, einheit)
    }
}

/// Fertig komponiertes Gericht (noch kein SwiftData-Modell).
struct PlannedDish {
    var tag: Int
    var slot: Int
    var archetyp: String
    var name: String
    var zutaten: [PlannedIngredient]
    var schritte: [String]
    var dauerMin: Int
    var geraete: [String]
    var merkmale: [String]
    var esser: Double

    // Angebots-Champion (v1.4.0): die teuerste Zutat lief im Angebot
    // eines gewaehlten Markts — Ersparnis ist bereits eingerechnet.
    var angebotZutat: String?
    var angebotMarkt: String?
    var angebotArtikel: String?
    var angebotErsparnis: Double = 0

    var kcalPP: Double {
        zutaten.reduce(0) { $0 + $1.kcalPP }
    }

    var kosten: Double {
        zutaten.reduce(0) { $0 + $1.kosten(esser: esser) }
    }

    var proteinKeys: [String] {
        zutaten.filter { [.fleisch, .fisch, .pflanzProtein, .ei].contains($0.klasse) }
            .map { $0.itemKey }
    }
}

// MARK: - Archetypen

struct Archetype {
    let id: String
    let geraete: Set<String>
    let dauer: ClosedRange<Int>
    let frueh: Int
    let mittag: Int
    let abend: Int

    init(_ id: String, geraete: Set<String>, _ dauer: ClosedRange<Int>,
         frueh: Int = 0, mittag: Int = 0, abend: Int = 0) {
        self.id = id
        self.geraete = geraete
        self.dauer = dauer
        self.frueh = frueh
        self.mittag = mittag
        self.abend = abend
    }

    func gewicht(slot: Int) -> Int {
        switch slot {
        case 0: return frueh
        case 1: return mittag
        default: return abend
        }
    }
}

// MARK: - Regeln

/// Aus dem HouseholdsProfile abgeleitete Regeln (analog `regeln()` in
/// ha-rezepte/vorschlaege.py).
struct Rules {
    var ernaehrung: String = "alles"
    var gemieden: Set<String> = []
    var kcalZielPP: Double?              // kcalTag * 0.35
    var maxMinuten: Int?                 // Kochzeit-Cap
    var esser: Double = 2                // Erwachsenen-Aequivalente (Kinder kleiner)
    var kinder: Bool = false
    var budget: Double?                  // Wochenbudget EUR
    var keto: Bool = false
    var vielFleisch: Bool = false
    var schnell: Bool = false
    var vorkochen: Bool = false

    static func aus(profile: HouseholdsProfile?) -> Rules {
        var r = Rules()
        guard let p = profile else { return r }
        r.ernaehrung = p.ernaehrungsform
        r.gemieden = p.gemieden
        r.kinder = p.kinder
        if p.kcalAktiv, let kcalTag = p.kcalZiel, kcalTag > 0 {
            r.kcalZielPP = Double(kcalTag) * 0.35
        }
        // Kinderportionen sind kleiner: Aufwaermen ueber Aequivalente.
        r.esser = p.kinder ? Double(max(1, p.personen)) - 0.4 : Double(max(1, p.personen))
        if p.wochenbudget > 0 { r.budget = Double(p.wochenbudget) }
        r.keto = p.schwerpunkte.contains("keto")
        r.vielFleisch = p.schwerpunkte.contains("viel_fleisch")
        r.schnell = p.schwerpunkte.contains("schnell")
        r.vorkochen = p.schwerpunkte.contains("vorkochen")
        if !p.kochzeiten.isEmpty {
            var cap = Int.max
            for k in p.kochzeiten {
                switch k {
                case "bis15": cap = min(cap, 15)
                case "bis30": cap = min(cap, 30)
                case "bis45": cap = min(cap, 45)
                case "bis60": cap = min(cap, 60)
                default: break // "mind60" setzt keine Obergrenze
                }
            }
            if cap != Int.max { r.maxMinuten = cap }
        }
        return r
    }
}

// MARK: - Generator

enum RecipeGenerator {

    // MARK: Klassifikation

    private static let fleischWords = [
        "h\u{e4}hnchen", "huhn", "pute", "puten", "gefl\u{fc}gel", "rinder", "schweine",
        "hackfleisch", "braten", "kotelett", "schnitzel", "steak", "gulasch", "wurst",
        "speck", "bacon", "spareribs", "suppenfleisch", "leber", "frikadelle", "wiener",
        "kasseler", "fleisch", "mortadella", "salami", "schinken", "gyros", "mettwurst"
    ]
    private static let fischWords = [
        "fisch", "lachs", "forelle", "kabeljau", "seelachs", "thunfisch", "garnelen",
        "garnele", "hering", "sardinen", "matjes", "pangasius", "scampi", "krabbe"
    ]
    private static let pflanzProteinWords = [
        "kichererbsen", "kidneybohnen", "linse", "linsen", "tofu", "erbse", "bohne"
    ]
    private static let eierExact = ["ei", "eier", "eigelb", "eiwei\u{df}", "r\u{fc}hrei", "spiegelei", "omelett"]
    private static let kaeseWords = [
        "k\u{e4}se", "frischk\u{e4}se", "gouda", "feta", "emmentaler", "edamer", "mozzarella",
        "parmesan", "brie", "camembert", "ricotta", "halloumi", "mascarpone", "schmelzk\u{e4}se",
        "raclettek\u{e4}se", "butterk\u{e4}se", "pecorino"
    ]
    private static let milchWords = ["joghurt", "quark", "milch", "sahne", "schmand", "kefir", "pudding", "milchreis", "kondensmilch"]
    private static let fettWords = ["\u{f6}l", "margarine", "mayonnaise", "schmalz", "butterschmalz"]
    private static let suessWords = ["zucker", "schokolade", "konfit\u{fc}re", "honig", "marmelade", "nougat", "nugat"]
    private static let drySattWords = ["nudel", "spaghetti", "penne", "fusilli", "bandnudeln", "makkaroni", "mie-", "reis",
                                       "grie\u{df}", "polenta", "mehl", "haferflocken", "m\u{fc}sli", "bulgur", "couscous",
                                       "quinoa", "tortellini", "lasagne"]
    private static let festSattWords = ["kartoffel", "gnocchi", "kn\u{f6}del", "p\u{fc}ree", "r\u{f6}sti", "pommes",
                                        "krokette", "wedge", "klo\u{df}", "hefeklo\u{df}"]
    private static let brotWords = ["brot", "baguette", "br\u{f6}tchen", "toast", "wrap", "fladen"]
    private static let obstWords = ["apfel", "banane", "beeren", "zitron", "limette", "ananas", "pfirsich", "birne",
                                    "orange", "mandarine", "weinbeere", "traube", "erdbeere", "himbeere", "blaubeere",
                                    "heimbeere", "kiwi", "mango", "melone", "zwetschge", "pflaume", "kirsche"]
    private static let tkSnackWords = ["pommes", "wedges", "kroketten", "r\u{f6}sti", "nugget", "pizza"]

    /// Klassifiziert einen Katalog-Artikel in seine Kompositionsrolle.
    static func classify(zutatKey: String, kategorie: String) -> ItemClass {
        let z = zutatKey

        func contains(_ words: [String]) -> Bool {
            words.contains { z.contains($0) }
        }

        func wordsStarting(exact prefixes: [String]) -> Bool {
            let parts = z.split { $0 == " " || $0 == "-" || $0 == "," }
            return parts.contains { w in prefixes.contains(String(w)) }
        }

        // Fisch zuerst (liegt teils in der Fleisch-Kategorie, z. B. "Fischst\u{e4}bchen").
        if contains(fischWords) { return .fisch }
        if contains(pflanzProteinWords) { return .pflanzProtein }
        if contains(fleischWords) { return .fleisch }

        // Milchprodukte zuerst per Kategorie (auch f\u{fc}r Butter/Margarine: Fett).
        if kategorie.contains("milch") || kategorie.contains("k\u{e4}se") {
            if contains(fettWords) { return .fett }
            if z == "eis" { return .suess }
            return .kaeseMilch
        }
        if wordsStarting(exact: eierExact) { return .ei }
        if contains(kaeseWords) || contains(milchWords) { return .kaeseMilch }
        if contains(fettWords) { return .fett }
        if contains(suessWords) { return .suess }

        if kategorie.contains("gew\u{fc}rz") || kategorie.contains("so\u{df}") || kategorie.contains("sosse") {
            return .wuerzung
        }
        if contains(drySattWords) { return .satt }
        if kategorie.contains("nudeln") || kategorie.contains("getreide") ||
            kategorie.contains("backen") || kategorie.contains("brot") { return .satt }
        if contains(festSattWords) || contains(brotWords) { return .satt }
        if kategorie.contains("fr\u{fc}hst\u{fc}ck") { return .satt }

        if kategorie.contains("gem\u{fc}se") || kategorie.contains("obst") {
            return contains(obstWords) ? .obst : .gemuese
        }
        if kategorie.contains("tiefk\u{fc}hl") || kategorie.contains("tiefkuehl") {
            if contains(tkSnackWords) { return .satt }
            if contains(fischWords) { return .fisch }
            if contains(drySattWords) || contains(festSattWords) { return .satt }
            return .gemuese
        }
        if kategorie.contains("vorrat") || kategorie.contains("konserven") {
            if contains(drySattWords) || contains(festSattWords) { return .satt }
            if contains(obstWords) { return .obst }
            return .wuerzung
        }
        if kategorie.contains("s\u{fc}\u{df}es") || kategorie.contains("knabber") { return .suess }
        if contains(obstWords) { return .obst }
        return .sonst
    }

    /// Geschätzte kcal je Basiseinheit (g/ml) bzw. je Stück.
    static func kcalJeBasis(fuer item: PantryItem) -> Double {
        let z = item.key
        switch item.klasse {
        case .fleisch:
            if z.contains("hackfleisch") { return 2.6 }
            if z.contains("wurst") || z.contains("speck") || z.contains("bacon") || z.contains("salami") { return 3.2 }
            if z.contains("h\u{e4}hnchen") || z.contains("pute") || z.contains("gefl\u{fc}gel") { return 1.7 }
            if z.contains("schnitzel") { return 2.4 }
            return 2.1
        case .fisch:
            return (z.contains("st\u{e4}bchen") || z.contains("panier") || z.contains("frikadelle")) ? 2.2 : 1.3
        case .pflanzProtein:
            return z.contains("tofu") ? 1.5 : 1.2
        case .ei:
            return 75 // je Stück
        case .kaeseMilch:
            if containsAny(z, kaeseWords) { return 3.5 }
            if z.contains("sahne") { return 3.0 }
            if z.contains("joghurt") { return 0.8 }
            if z.contains("quark") { return 1.0 }
            if z.contains("drink") { return 0.5 }
            if z.contains("milch") { return 0.65 }
            if z.contains("milchreis") || z.contains("pudding") { return 1.3 }
            return 1.2
        case .gemuese:
            return 0.35
        case .obst:
            return 0.6
        case .satt:
            if containsAny(z, drySattWords) {
                if z.contains("haferflocken") || z.contains("m\u{fc}sli") { return 3.7 }
                return 3.6
            }
            if z.contains("brot") || z.contains("baguette") || z.contains("br\u{f6}tchen") || z.contains("toast") { return 2.6 }
            if containsAny(z, festSattWords) { return z.contains("pommes") ? 3.1 : 1.1 }
            return 2.0
        case .fett:
            return z.contains("\u{f6}l") ? 9.0 : 7.5
        case .wuerzung:
            return 1.5
        case .suess:
            return 4.0
        case .sonst:
            return 1.0
        }
    }

    private static func containsAny(_ text: String, _ words: [String]) -> Bool {
        words.contains { text.contains($0) }
    }

    // MARK: Archetypenkatalog (13 Stück)

    static let archetypen: [Archetype] = [
        Archetype("pasta", geraete: ["herd"], 25...40, mittag: 3, abend: 3),
        Archetype("auflauf", geraete: ["herd", "backofen"], 40...60, mittag: 2, abend: 2),
        Archetype("bowl", geraete: [], 15...30, frueh: 2, mittag: 3, abend: 3),
        Archetype("suppe", geraete: ["herd"], 25...50, mittag: 3, abend: 2),
        Archetype("pfanne", geraete: ["herd"], 15...35, frueh: 3, mittag: 3, abend: 3),
        Archetype("ofen", geraete: ["backofen"], 35...55, mittag: 2, abend: 2),
        Archetype("curry", geraete: ["herd"], 25...45, mittag: 2, abend: 2),
        Archetype("salatwarm", geraete: ["herd"], 20...35, mittag: 2, abend: 2),
        Archetype("fritteuse", geraete: ["heissluftfritteuse"], 20...40, mittag: 2, abend: 2),
        Archetype("schnellkochtopf", geraete: ["schnellkochtopf"], 25...45, mittag: 2, abend: 2),
        Archetype("grill", geraete: ["grill"], 25...50, mittag: 2, abend: 3),
        Archetype("mikrowelle", geraete: ["mikrowelle"], 10...25, frueh: 1, mittag: 2, abend: 1),
        Archetype("teig", geraete: ["herd", "kuechenmaschine"], 20...40, frueh: 4)
    ]

    // MARK: Angebots-Champion (v1.4.0)

    /// Passt bei jedem Gericht die teuerste Zutat auf das beste Angebot aus
    /// den gewaehlten Maerkten an (Preis senken, Info merken). Nur wenn die
    /// Einheit zur Zutatenbasis passt und wirklich gespart wird.
    static func angeboteAnwenden(dishes: inout [PlannedDish], maerkte: Set<String>) {
        guard !maerkte.isEmpty else { return }
        for di in dishes.indices {
            guard var champ = dishes[di].zutaten.max(by: {
                $0.kosten(esser: dishes[di].esser) < $1.kosten(esser: dishes[di].esser)
            }) else { continue }
            let zeile = AngeboteService.besteZeile(key: champ.itemKey, maerkte: maerkte)
            guard let zeile else { continue }
            // Einheiten-Paarung: stk <-> st, sonst g/ml Deckung.
            let basisAngebot = champ.basis == "stk" ? "st" : champ.basis
            guard zeile.basisEinheit == basisAngebot, zeile.menge > 0,
                  zeile.preisCent > 0 else { continue }
            let angebotsPreisProBasis = Double(zeile.preisCent) / 100.0 / zeile.menge
            let alteKosten = champ.kosten(esser: dishes[di].esser)
            let neueKosten = champ.mengeGesamt(esser: dishes[di].esser)
                * angebotsPreisProBasis
            let ersparnis = alteKosten - neueKosten
            guard ersparnis > 0.01 else { continue }
            champ.preisProBasis = angebotsPreisProBasis
            if let zi = dishes[di].zutaten.firstIndex(where: { $0.itemKey == champ.itemKey }) {
                dishes[di].zutaten[zi] = champ
            }
            dishes[di].angebotZutat = champ.name
            dishes[di].angebotMarkt = zeile.markt
            dishes[di].angebotArtikel = zeile.artikel.isEmpty ? champ.name : zeile.artikel
            dishes[di].angebotErsparnis = (ersparnis * 100).rounded() / 100
        }
    }

    /// Einzelslot-Variante von `angeboteAnwenden`.
    static func angebotAnwenden(dish: inout PlannedDish, maerkte: Set<String>) {
        var eine = [dish]
        angeboteAnwenden(dishes: &eine, maerkte: maerkte)
        dish = eine[0]
    }

    // MARK: Pantry

    struct Pantry {
        var items: [PantryItem] = []

        func klasse(_ c: ItemClass) -> [PantryItem] {
            items.filter { $0.klasse == c }
        }

        func finde(_ match: (PantryItem) -> Bool) -> PantryItem? {
            items.first(where: match)
        }
    }

    /// Baut den Pool aus dem eingelesenen Katalog (duplikatfrei je Zutat+Basis,
    /// kleinster Grundpreis gewinnt).
    static func ladePantry(context: ModelContext) -> Pantry {
        var beste: [String: PantryItem] = [:]
        if let all = try? context.fetch(FetchDescriptor<CatalogPrice>()) {
            for cp in all {
                let item = PantryItem(cp: cp)
                guard item.klasse != .sonst, !item.name.isEmpty else { continue }
                let schluessel = item.key + "\u{31}" + item.basis
                if let vorhanden = beste[schluessel] {
                    if item.preisProBasis < vorhanden.preisProBasis {
                        beste[schluessel] = item
                    }
                } else {
                    beste[schluessel] = item
                }
            }
        }
        var pool = Pantry(items: Array(beste.values))
        pool.items.sort { $0.key < $1.key }
        return pool
    }

    // MARK: Zulassung (Ernährung + "Nie auf den Teller", auch versteckt)

    static func erlaubt(_ item: PantryItem, regeln: Rules) -> Bool {
        switch item.klasse {
        case .fleisch:
            if !(regeln.ernaehrung == "alles" || regeln.ernaehrung == "flexitarisch") { return false }
        case .fisch:
            if !(regeln.ernaehrung == "alles" || regeln.ernaehrung == "flexitarisch" ||
                regeln.ernaehrung == "pescetarisch") { return false }
        case .ei, .kaeseMilch:
            // Pflanzliche Drinks (Hafer-/Mandeldrink) sind auch vegan ok.
            let pflanzlichDrink = item.klasse == .kaeseMilch && item.key.contains("drink")
            if regeln.ernaehrung == "vegan" && !pflanzlichDrink { return false }
        default:
            break
        }
        for kategorie in regeln.gemieden {
            if AvoidRules.hits(category: kategorie, zutatName: item.name) { return false }
        }
        return true
    }

    // MARK: Mengenplan

    /// Vorgesehene Menge pro Erwachsenen-Portion (nil = nicht einplanen).
    static func mengePP(fuer item: PantryItem, archetyp: String, slot: Int, regeln: Rules) -> Double? {
        if regeln.keto && item.klasse == .satt { return nil }
        switch item.klasse {
        case .fleisch:
            return regeln.keto ? 260 : 130
        case .fisch:
            return regeln.keto ? 260 : 130
        case .pflanzProtein:
            return regeln.keto ? 240 : 120
        case .ei:
            return slot == 0 ? 3 : 2
        case .kaeseMilch:
            let z = item.key
            if z.contains("joghurt") || z.contains("drink") { return 250 }
            if z.contains("quark") { return 150 }
            return slot == 0 ? 120 : 60
        case .satt:
            let z = item.key
            if z.contains("haferflocken") || z.contains("m\u{fc}sli") { return 55 }
            if z.contains("brot") || z.contains("baguette") || z.contains("br\u{f6}tchen") ||
                z.contains("toast") || z.contains("wrap") { return 80 }
            if containsAny(z, festSattWords) { return 260 }
            return 90
        case .gemuese:
            return 140
        case .obst:
            return slot == 0 ? 120 : 80
        case .fett:
            switch archetyp {
            case "ofen", "auflauf": return 8
            case "fritteuse": return 6
            case "mikrowelle": return 4
            case "bowl": return 15
            case "grill": return 10
            default: return 12
            }
        case .wuerzung:
            return 5
        case .suess:
            return 10
        case .sonst:
            return nil
        }
    }

    // MARK: Generator-Sitzung

    struct Generator {
        var pantry: Pantry
        var regeln: Rules
        var rng: SeededRandom
        var usedKeys: Set<String>
        var kombis: Set<String>
        var existingNames: Set<String>
        var hints: [String]

        init(pantry: Pantry, regeln: Rules, seed: UInt64, existingNames: Set<String>) {
            self.pantry = pantry
            self.regeln = regeln
            self.rng = SeededRandom(seed: seed)
            self.usedKeys = []
            self.kombis = []
            self.existingNames = existingNames
            self.hints = []
        }

        private var effektiveGeraete: Set<String> {
            // "Herd" wird implizit vorausgesetzt, damit ein leeres Profil nicht
            // komplett gesperrt ist; Sondergeraete brauchen echte Freigabe.
            ["herd"]
        }

        private mutating func archetypFuer(slot: Int) -> Archetype? {
            var kandidaten: [Archetype] = []
            var gewichte: [Int] = []
            for a in RecipeGenerator.archetypen {
                let geraeteFuerArchetyp = a.geraete.subtracting(effektiveGeraete)
                if !geraeteFuerArchetyp.isEmpty { continue } // Geraete-Superset erzwingen
                if slot == 0 && a.geraete.contains("grill") { continue }
                let w = a.gewicht(slot: slot)
                if w <= 0 { continue }
                if let cap = regeln.maxMinuten, a.dauer.lowerBound > cap { continue }
                kandidaten.append(a)
                gewichte.append(w)
            }
            guard !kandidaten.isEmpty else { return nil }
            return kandidaten[rng.weighted(gewichte)]
        }

        private mutating func billigDurchworfeln(_ pool: [PantryItem]) -> PantryItem? {
            guard !pool.isEmpty else { return nil }
            let sortiert = pool.sorted { $0.preisProBasis < $1.preisProBasis }
            let fenster = max(1, Int(Double(sortiert.count) * 0.6))
            return sortiert[min(fenster - 1, rng.below(min(fenster, sortiert.count)))]
        }

        private func poolFuer(_ klasse: ItemClass, belegt: Set<String>, entspannt: Bool) -> [PantryItem] {
            var pool = pantry.items.filter {
                $0.klasse == klasse && RecipeGenerator.erlaubt($0, regeln: regeln) && !belegt.contains($0.key)
            }
            if pool.isEmpty, entspannt {
                pool = pantry.items.filter {
                    $0.klasse == klasse && RecipeGenerator.erlaubt($0, regeln: regeln)
                }
            }
            return pool
        }

        private mutating func waehle(_ klasse: ItemClass, belegt: Set<String>, entspannt: Bool) -> PantryItem? {
            billigDurchworfeln(poolFuer(klasse, belegt: belegt, entspannt: entspannt))
        }

        private mutating func proteinWaehlen(slot: Int, belegt: Set<String>, entspannt: Bool) -> PantryItem? {
            var praef: [ItemClass]
            if slot == 0 {
                praef = [.ei, .kaeseMilch, .pflanzProtein]
            } else {
                switch regeln.ernaehrung {
                case "vegan":
                    praef = [.pflanzProtein]
                case "vegetarisch":
                    praef = [.pflanzProtein, .kaeseMilch, .ei]
                case "pescetarisch":
                    praef = [.fisch, .pflanzProtein, .kaeseMilch, .ei]
                default:
                    praef = regeln.vielFleisch
                        ? [.fleisch, .fleisch, .fisch, .pflanzProtein]
                        : [.fleisch, .pflanzProtein, .fleisch, .fisch]
                }
            }
            praef = rng.shuffled(praef)
            for k in praef {
                if let item = waehle(k, belegt: belegt, entspannt: entspannt) {
                    return item
                }
            }
            return nil
        }

        private mutating func sattWaehlen(archetyp: String, belegt: Set<String>, entspannt: Bool) -> PantryItem? {
            var pool = poolFuer(.satt, belegt: belegt, entspannt: entspannt)
            if archetyp == "pasta" {
                let nudeln = pool.filter { containsAny($0.key, ["nudel", "spaghetti", "penne", "fusilli", "makkaroni", "tortellini", "lasagne"]) }
                if !nudeln.isEmpty { pool = nudeln }
            }
            if archetyp == "fritteuse" || archetyp == "mikrowelle" {
                let tk = pool.filter { containsAny($0.key, ["pommes", "wedges", "kroketten", "r\u{f6}sti"]) }
                if !tk.isEmpty { pool = tk }
            }
            return billigDurchworfeln(pool)
        }

        private func zeile(fuer item: PantryItem, archetyp: String, slot: Int) -> PlannedIngredient? {
            guard let menge = RecipeGenerator.mengePP(fuer: item, archetyp: archetyp, slot: slot, regeln: regeln),
                  menge > 0 else { return nil }
            return PlannedIngredient(
                itemKey: item.key,
                name: item.name,
                mengePP: menge,
                basis: item.basis,
                klasse: item.klasse,
                preisProBasis: item.preisProBasis,
                kcalJeBasis: RecipeGenerator.kcalJeBasis(fuer: item)
            )
        }

        // MARK: Komposition (herzhafte Mahlzeiten)

        private mutating func komponiereHerzhaft(arch: Archetype, tag: Int, slot: Int, entspannt: Bool) -> PlannedDish? {
            guard let prot = proteinWaehlen(slot: slot, belegt: [], entspannt: entspannt) else { return nil }
            var belegt: Set<String> = [prot.key]
            guard let veg1 = waehle(.gemuese, belegt: belegt, entspannt: entspannt) else { return nil }
            belegt.insert(veg1.key)
            guard let veg2 = waehle(.gemuese, belegt: belegt, entspannt: entspannt) else { return nil }
            belegt.insert(veg2.key)
            var satt: PantryItem?
            if !regeln.keto {
                satt = sattWaehlen(archetyp: arch.id, belegt: belegt, entspannt: entspannt)
                if let s = satt { belegt.insert(s.key) }
            }
            let kombiKey = prot.key + "|" + (satt?.key ?? "-")
            if !entspannt && kombis.contains(kombiKey) { return nil }

            var rows: [PlannedIngredient] = []
            func fuegeHinzu(_ item: PantryItem) {
                guard !rows.contains(where: { $0.itemKey == item.key }) else { return }
                if let r = zeile(fuer: item, archetyp: arch.id, slot: slot) {
                    rows.append(r)
                }
            }
            fuegeHinzu(prot)
            fuegeHinzu(veg1)
            fuegeHinzu(veg2)
            if let s = satt { fuegeHinzu(s) }

            // Oil + Basics + zufaellige Wuerzung (falls vorhanden)
            if let oe = pantry.finde({ $0.klasse == .fett && $0.key.contains("\u{f6}l") }), RecipeGenerator.erlaubt(oe, regeln: regeln) {
                fuegeHinzu(oe)
            }
            if let w = waehle(.wuerzung, belegt: belegt, entspannt: true) {
                fuegeHinzu(w)
            }
            if let salz = pantry.finde({ $0.key.hasPrefix("salz") }), !rows.contains(where: { $0.itemKey == salz.key }) {
                fuegeHinzu(salz)
            }
            if let pfeffer = pantry.finde({ $0.key.hasPrefix("pfeffer") }), !rows.contains(where: { $0.itemKey == pfeffer.key }) {
                fuegeHinzu(pfeffer)
            }
            // Kaesekrone fuer Auflauf/Ofen (wenn erlaubt)
            if arch.id == "auflauf" || arch.id == "ofen" {
                if regeln.ernaehrung != "vegan",
                   let kaese = waehle(.kaeseMilch, belegt: belegt, entspannt: entspannt) {
                    fuegeHinzu(kaese)
                }
            }
            guard rows.count >= 3 else { return nil }

            let dauer = dauerFuer(arch: arch)
            let name = nameFuerHerzhaft(arch: arch, prot: prot, veg1: veg1, veg2: veg2)
            let schritte = schritteFuerHerzhaft(arch: arch, prot: prot, veg1: veg1, veg2: veg2, satt: satt, rows: rows)
            guard !name.isEmpty, !schritte.isEmpty else { return nil }

            return PlannedDish(
                tag: tag, slot: slot, archetyp: arch.id, name: name,
                zutaten: rows, schritte: schritte, dauerMin: dauer,
                geraete: Array(arch.geraete), merkmale: [], esser: regeln.esser
            )
        }

        private mutating func dauerFuer(arch: Archetype) -> Int {
            var obe = arch.dauer.upperBound
            var unt = arch.dauer.lowerBound
            if let cap = regeln.maxMinuten {
                obe = min(obe, cap)
                unt = min(unt, obe)
            }
            if regeln.schnell { unt = min(unt, max(10, obe - 5)) }
            if obe <= unt { return unt }
            return unt + rng.below(obe - unt + 1)
        }

        // MARK: Früstücks-Varianten

        private mutating func komponiereFruehstueck(arch: Archetype, tag: Int, entspannt: Bool) -> PlannedDish? {
            switch arch.id {
            case "bowl":
                return komponiereJoghurtBowl(tag: tag, entspannt: entspannt)
            case "teig":
                return komponierePfannkuchen(tag: tag, entspannt: entspannt)
            default:
                return komponiereRuehrei(arch: arch, tag: tag, entspannt: entspannt)
            }
        }

        private func nameFuerFruehstueck(_ art: String, zusatz: String?) -> String {
            switch art {
            case "bowl":
                return zusatz.map { "Joghurt-Bowl mit \($0)" } ?? "Fruchtige Fr\u{fc}hst\u{fc}cks-Bowl"
            case "teig":
                return zusatz.map { "Pfannkuchen mit \($0)" } ?? "Goldbraune Pfannkuchen"
            default:
                return zusatz.map { "R\u{fc}hrei mit \($0)" } ?? "Frisches R\u{fc}hrei"
            }
        }

        private mutating func komponiereJoghurtBowl(tag: Int, entspannt: Bool) -> PlannedDish? {
            var belegt: Set<String> = []
            var base: PantryItem?
            if regeln.ernaehrung == "vegan" {
                base = pantry.finde { $0.klasse == .kaeseMilch && $0.key.contains("drink") }
            }
            if base == nil {
                base = pantry.finde { $0.klasse == .kaeseMilch && ($0.key.contains("joghurt") || $0.key.contains("quark")) }
            }
            guard let basisItem = base ?? waehle(.kaeseMilch, belegt: belegt, entspannt: entspannt) else { return nil }
            belegt.insert(basisItem.key)
            let flocken = waehle(.satt, belegt: belegt, entspannt: entspannt)
            if let f = flocken { belegt.insert(f.key) }
            guard let obst1 = waehle(.obst, belegt: belegt, entspannt: entspannt) else { return nil }
            belegt.insert(obst1.key)
            let obst2 = waehle(.obst, belegt: belegt, entspannt: entspannt)
            if let o2 = obst2 { belegt.insert(o2.key) }
            let suess = waehle(.suess, belegt: belegt, entspannt: true)

            var rows: [PlannedIngredient] = []
            func fuegeHinzu(_ item: PantryItem) {
                guard !rows.contains(where: { $0.itemKey == item.key }) else { return }
                if let r = zeile(fuer: item, archetyp: "bowl", slot: 0) { rows.append(r) }
            }
            fuegeHinzu(basisItem)
            if let f = flocken { fuegeHinzu(f) }
            fuegeHinzu(obst1)
            if let o2 = obst2 { fuegeHinzu(o2) }
            if let s = suess { fuegeHinzu(s) }
            guard rows.count >= 2 else { return nil }

            let name = nameFuerFruehstueck("bowl", zusatz: obst1.name)
            var schritte: [String] = []
            if let f = flocken, let fz = rows.first(where: { $0.itemKey == f.key }) {
                let (menge, _) = fz.angezeigteMenge(esser: regeln.esser)
                schritte.append("\(fz.name) (\(menge) \(einheitText(fz.basis))) in eine Schüssel geben.")
            }
            if let bz = rows.first(where: { $0.itemKey == basisItem.key }) {
                let (menge, _) = bz.angezeigteMenge(esser: regeln.esser)
                schritte.append("\(bz.name) (\(menge) \(einheitText(bz.basis))) darüber verteilen.")
            }
            schritte.append("Obst waschen, klein schneiden und auf der Bowl anrichten.")
            if let s = suess, let sz = rows.first(where: { $0.itemKey == s.key }) {
                let (menge, _) = sz.angezeigteMenge(esser: regeln.esser)
                schritte.append("Mit \(sz.name) (\(menge) \(einheitText(sz.basis))) süßen und sofort genießen.")
            } else {
                schritte.append("Nach Geschmack würzen und sofort genießen.")
            }
            return PlannedDish(tag: tag, slot: 0, archetyp: "bowl", name: name,
                               zutaten: rows, schritte: schritte, dauerMin: 10,
                               geraete: [], merkmale: ["schnell"], esser: regeln.esser)
        }

        private mutating func komponierePfannkuchen(tag: Int, entspannt: Bool) -> PlannedDish? {
            if regeln.ernaehrung == "vegan" { return nil } // Teigvarianten brauchen Ei
            guard let ei = waehle(.ei, belegt: [], entspannt: entspannt) else { return nil }
            var belegt: Set<String> = [ei.key]
            var mehlPool = poolFuer(.satt, belegt: belegt, entspannt: entspannt).filter { containsAny($0.key, ["mehl", "haferflocken", "m\u{fc}sli"]) }
            if mehlPool.isEmpty { mehlPool = poolFuer(.satt, belegt: belegt, entspannt: entspannt) }
            guard let mehl = billigDurchworfeln(mehlPool) else { return nil }
            belegt.insert(mehl.key)
            let milchAlt = poolFuer(.kaeseMilch, belegt: belegt, entspannt: entspannt).first
            let obst = waehle(.obst, belegt: belegt, entspannt: true)
            let suess = waehle(.suess, belegt: belegt, entspannt: true)

            var rows: [PlannedIngredient] = []
            func fuegeHinzu(_ item: PantryItem) {
                guard !rows.contains(where: { $0.itemKey == item.key }) else { return }
                if let r = zeile(fuer: item, archetyp: "teig", slot: 0) { rows.append(r) }
            }
            fuegeHinzu(mehl)
            fuegeHinzu(ei)
            if let m = milchAlt { fuegeHinzu(m) }
            if let o = obst { fuegeHinzu(o) }
            if let s = suess { fuegeHinzu(s) }
            if let oe = pantry.finde({ $0.klasse == .fett && $0.key.contains("\u{f6}l") }) {
                fuegeHinzu(oe)
            }
            guard rows.count >= 2 else { return nil }

            let name = nameFuerFruehstueck("teig", zusatz: obst?.name)
            var schritte: [String] = []
            if let mz = rows.first(where: { $0.itemKey == mehl.key }),
               let ez = rows.first(where: { $0.itemKey == ei.key }) {
                let (m, mU) = mz.angezeigteMenge(esser: regeln.esser)
                let (e, eU) = ez.angezeigteMenge(esser: regeln.esser)
                var satz = "\(mz.name) (\(m) \(mU)) mit \(ez.name) (\(e) \(eU))"
                if let m2 = milchAlt, let mz2 = rows.first(where: { $0.itemKey == m2.key }) {
                    let (m2Menge, m2U) = mz2.angezeigteMenge(esser: regeln.esser)
                    satz += " und \(mz2.name) (\(m2Menge) \(m2U))"
                }
                schritte.append(satz + " glatt rühren.")
            } else {
                return nil
            }
            schritte.append("Teig 5 Minuten quellen lassen.")
            if let oe = pantry.finde({ $0.klasse == .fett && $0.key.contains("\u{f6}l") }) {
                schritte.append("Pfanne mit wenig Öl ausstreichen und goldbraune Pfannkuchen beidseitig backen.")
            } else {
                schritte.append("Pfannkuchen in der beschichteten Pfanne beidseitig goldbraun backen.")
            }
            if let o = obst {
                schritte.append("Obst waschen, klein schneiden und zu den Pfannkuchen servieren.")
            }
            if let s = suess {
                schritte.append("Mit \(s.name) nach Geschmack servisieren.")
            }
            return PlannedDish(tag: tag, slot: 0, archetyp: "teig", name: name,
                               zutaten: rows, schritte: schritte, dauerMin: 25,
                               geraete: ["herd", "kuechenmaschine"], merkmale: [], esser: regeln.esser)
        }

        private mutating func komponiereRuehrei(arch: Archetype, tag: Int, entspannt: Bool) -> PlannedDish? {
            if regeln.ernaehrung == "vegan" { return nil }
            guard let ei = waehle(.ei, belegt: [], entspannt: entspannt) else { return nil }
            var belegt: Set<String> = [ei.key]
            let brotPool = poolFuer(.satt, belegt: belegt, entspannt: entspannt).filter { containsAny($0.key, brotWords) }
            let brot = billigDurchworfeln(brotPool)
            if let b = brot { belegt.insert(b.key) }
            var rows: [PlannedIngredient] = []
            func fuegeHinzu(_ item: PantryItem) {
                guard !rows.contains(where: { $0.itemKey == item.key }) else { return }
                if let r = zeile(fuer: item, archetyp: arch.id, slot: 0) { rows.append(r) }
            }
            fuegeHinzu(ei)
            if let b = brot { fuegeHinzu(b) }
            if let butter = pantry.finde({ $0.klasse == .fett && ($0.key.contains("butter") || $0.key.contains("margarine")) }),
               RecipeGenerator.erlaubt(butter, regeln: regeln) {
                fuegeHinzu(butter)
            }
            guard rows.count >= 2 else { return nil }

            let name = nameFuerFruehstueck("pfanne", zusatz: brot?.name)
            var schritte: [String] = []
            if let ez = rows.first(where: { $0.itemKey == ei.key }) {
                let (e, eU) = ez.angezeigteMenge(esser: regeln.esser)
                schritte.append("\(ez.name) (\(e) \(eU)) verquirlen und mit Salz und Pfeffer würzen.")
            }
            schritte.append("In der Pfanne bei mittlerer Hitze stocken lassen und dabei rührig bleiben.")
            if let bz = brot.flatMap({ b in rows.first(where: { $0.itemKey == b.key }) }) {
                let (m, u) = bz.angezeigteMenge(esser: regeln.esser)
                schritte.append("\(bz.name) (\(m) \(u)) dazu servieren.")
            }
            return PlannedDish(tag: tag, slot: 0, archetyp: "pfanne", name: name,
                               zutaten: rows, schritte: schritte, dauerMin: 15,
                               geraete: ["herd"], merkmale: ["schnell"], esser: regeln.esser)
        }

        // MARK: Namen & Schritte (herzhafte Gerichte)

        private func nameFuerHerzhaft(arch: Archetype, prot: PantryItem, veg1: PantryItem, veg2: PantryItem) -> String {
            switch arch.id {
            case "pasta":
                return "Pasta mit \(prot.name) und \(veg1.name)"
            case "auflauf":
                return "\(prot.name)-Auflauf mit \(veg1.name)"
            case "bowl":
                return "\(prot.name)-Bowl mit \(veg1.name) und \(veg2.name)"
            case "suppe":
                return "Kräftigere Topf mit \(prot.name) und \(veg1.name)"
                    .replacingOccurrences(of: "Kräftigere", with: "Kräftiger")
            case "pfanne":
                return "Pfanne: \(prot.name) mit \(veg1.name) und \(veg2.name)"
            case "ofen":
                return "Ofen-\(prot.name) mit \(veg1.name)"
            case "curry":
                return "\(veg1.name)-Curry mit \(prot.name)"
            case "salatwarm":
                return "Warmer \(veg1.name)-Teller mit \(prot.name)"
            case "fritteuse":
                return "Knuspriges \(prot.name) aus der Hei\u{df}luftfritteuse"
            case "schnellkochtopf":
                return "\(prot.name) aus dem Schnellkochtopf mit \(veg1.name)"
            case "grill":
                return "Gegrilltes \(prot.name) mit \(veg1.name)"
            case "mikrowelle":
                return "\(prot.name) aus der Mikrowelle mit \(veg1.name)"
            default:
                return "\(prot.name) mit \(veg1.name)"
            }
        }

        private func zeilenText(_ r: PlannedIngredient, esser: Double) -> String {
            let (m, u) = r.angezeigteMenge(esser: esser)
            return "\(r.name) (\(m) \(u))"
        }

        private func schritteFuerHerzhaft(arch: Archetype, prot: PantryItem, veg1: PantryItem,
                                          veg2: PantryItem, satt: PantryItem?,
                                          rows: [PlannedIngredient]) -> [String] {
            func z(_ item: PantryItem) -> String? {
                rows.first(where: { $0.itemKey == item.key }).map { zeilenText($0, esser: regeln.esser) }
            }
            func basis(_ item: PantryItem?) -> String? {
                item.flatMap { z($0) }
            }
            let protTxt = z(prot) ?? prot.name
            let veg1Txt = z(veg1) ?? veg1.name
            let veg2Txt = z(veg2) ?? veg2.name
            let sattTxt = basis(satt)
            var schritte: [String] = []

            switch arch.id {
            case "pasta":
                if let s = sattTxt { schritte.append("\(s) in reichlich Salzwasser al dente kochen.") }
                schritte.append("\(protTxt) in hei\u{df}er Pfanne scharf anbraten.")
                schritte.append("\(veg1Txt) und \(veg2Txt) zugeben und 5–8 Minuten mitbraten.")
                if let s = sattTxt { schritte.append("Nudeln abgie\u{df}en, unter das Pfannengut heben.") }
                schritte.append("Mit Salz, Pfeffer und den zugesetzten Gewürzen abschmecken und servieren.")
            case "auflauf":
                if let s = sattTxt { schritte.append("\(s) nach Packungsanleitung vorkochen und in eine gefettete Form geben.") }
                schritte.append("\(protTxt) würzen und auf dem Boden verteilen.")
                schritte.append("\(veg1Txt) und \(veg2Txt) kleinschneiden und darüber streuen.")
                schritte.append("Im vorgeheizten Backofen bei 200 \u{b0}C überbacken, bis die Oberseite goldbraun ist.")
                schritte.append("Kurz ruhen lassen und direkt aus der Form servieren.")
            case "bowl":
                if let s = sattTxt { schritte.append("\(s) nach Packung kochen und abkühlen lassen — sie bilden die Basis.") }
                schritte.append("\(protTxt) mit den Gewürzen marinieren bzw. garen und auf die Bowl geben.")
                schritte.append("\(veg1Txt) und \(veg2Txt) waschen, schneiden und daneben anrichten.")
                schritte.append("Mit Öl, Salz und Pfeffer sowie einer Extra-Prise der Gewürze abschmecken.")
            case "suppe":
                schritte.append("\(veg1Txt) und \(veg2Txt) waschen, putzen und würfeln.")
                schritte.append("Zwiebelwürfel in Öl glasig dünsten, dann das Gemüse kurz mitrösten.")
                schritte.append("\(protTxt) zugeben, mit Wasser ablöschen und 25–35 Minuten sanft köcheln.")
                if let s = sattTxt { schritte.append("\(s) in der letzten Zeit mitgaren lassen.") }
                schritte.append("Mit Salz, Pfeffer und Gewürzen abschmecken und hei\u{df} servieren.")
            case "pfanne":
                schritte.append("\(protTxt) in der Pfanne rundum anbraten und würzen.")
                schritte.append("\(veg1Txt) und \(veg2Txt) zugeben, bissfest garen lassen.")
                if let s = sattTxt { schritte.append("\(s) separat garen und dazuservieren.") }
                schritte.append("Alles auf Tellern anrichten und sofort genie\u{df}en.")
            case "ofen":
                schritte.append("Backofen auf 200 \u{b0}C Vorheizen (Ober-/Unterhitze).")
                schritte.append("\(protTxt) würzen und in eine ofenfeste Form legen.")
                schritte.append("\(veg1Txt) und \(veg2Txt) grob schneiden, mit Öl vermengen und dazulegen.")
                if let s = sattTxt { schritte.append("\(s) gleich mit in die Form geben.") }
                schritte.append("30–45 Minuten garen, bis alles schön Farbe genommen hat.")
            case "curry":
                schritte.append("\(veg1Txt) und \(veg2Txt) waschen und mundgerecht schneiden.")
                schritte.append("Gewürze im Öl kurz aufschütten, dann \(protTxt) rundum anbraten.")
                schritte.append("Mit Wasser ablöschen und zugedeckt 20–30 Minuten sanft simmern.")
                if let s = sattTxt { schritte.append("\(s) separat nach Packung kochen.") }
                schritte.append("Curry abschmecken und mit der Beilage servieren.")
            case "salatwarm":
                schritte.append("\(protTxt) würzen und in der Pfanne kross braten.")
                schritte.append("\(veg1Txt) und \(veg2Txt) kurz mitbraten, dass sie warm aber knackig bleiben.")
                if let s = sattTxt { schritte.append("\(s) darauf verteilen.") }
                schritte.append("Mit Öl, Salz und Pfeffer sowie den Gewürzen abschmecken und lauwarm servieren.")
            case "fritteuse":
                schritte.append("\(protTxt) würzen und in den Korb der Hei\u{df}luftfritteuse geben.")
                schritte.append("Bei 180–200 \u{b0}C rund 20 Minuten knusprig garen, zwischendurch wenden.")
                if let s = sattTxt { schritte.append("\(s) mit in die Fritteuse bzw. dazu backen.") }
                schritte.append("\(veg1Txt) waschen und als frische Beilage dazuservieren.")
                schritte.append("Hei\u{df} servieren.")
            case "schnellkochtopf":
                schritte.append("Topf vorheizen, \(protTxt) darin anrösten.")
                schritte.append("\(veg1Txt) und \(veg2Txt) zugeben und kurz mitdünsten.")
                if let s = sattTxt { schritte.append("\(s) mit Wasser zugeben.") } else { schritte.append("Mit Wasser aufgie\u{df}en.") }
                schritte.append("Unter Druck 15–20 Minuten garen, Druck natürlich entweichen lassen.")
                schritte.append("Abschmecken und warm servieren.")
            case "grill":
                schritte.append("Grill auf mittlere Hitze bringen, Rost ölen.")
                schritte.append("\(protTxt) würzen und rundum grillen.")
                schritte.append("\(veg1Txt) und \(veg2Txt) in Alufolie bzw. auf dem Rost mitgrillen.")
                if let s = sattTxt { schritte.append("\(s) dazuservieren bzw. auf dem Grill erwärmen.") }
                schritte.append("Vom Grill nehmen, kurz ruhen lassen und servieren.")
            case "mikrowelle":
                schritte.append("\(protTxt) würzen und in ein mikrowellenfestes Gefäß geben.")
                schritte.append("\(veg1Txt) und \(veg2Txt) klein schneiden und zugeben.")
                if let s = sattTxt { schritte.append("\(s) zufügen, sonst etwas Wasser angießen.") }
                schritte.append("Abgedeckt bei 600–800 Watt rund 10–15 Minuten garen, einmal umrühren.")
                schritte.append("Abschmecken und direkt aus dem Gefäß servieren.")
            default:
                schritte.append("\(protTxt) garen, \(veg1Txt) und \(veg2Txt) zugeben und gemeinsam fertig kochen.")
                if let s = sattTxt { schritte.append("\(s) dazu servieren.") }
                schritte.append("Abschmecken und servieren.")
            }
            return schritte
        }

        private func einheitText(_ basis: String) -> String {
            switch basis {
            case "stk": return "Stk."
            case "ml": return "ml"
            default: return "g"
            }
        }

        // MARK: kcal-Feinjustierung

        mutating func stimmKcal(dish: inout PlannedDish) {
            guard let ziel = regeln.kcalZielPP, ziel > 0 else { return }
            let toleranz = ziel * 0.1
            for _ in 0..<4 {
                let ist = dish.kcalPP
                if abs(ist - ziel) <= toleranz { break }
                if ist <= 0 { break }
                var ratio = ziel / ist
                ratio = min(1.8, max(0.5, ratio))
                for i in dish.zutaten.indices where dish.zutaten[i].skaliertMitKcal {
                    var neu = dish.zutaten[i].mengePP * ratio
                    if dish.zutaten[i].klasse == .ei {
                        neu = min(max(neu, 0.5), 5)
                    } else if dish.zutaten[i].klasse == .satt {
                        neu = min(max(neu, 40), 450)
                    } else {
                        neu = min(max(neu, 50), 380)
                    }
                    dish.zutaten[i].mengePP = neu
                }
            }
        }

        // MARK: Woche / Slot

        mutating func generiereSlot(tag: Int, slot: Int, entspannt: Bool) -> PlannedDish? {
            if slot == 0 {
                let fruehArchen = rng.shuffled(RecipeGenerator.archetypen.filter { $0.frueh > 0 })
                for arch in fruehArchen {
                    if let cap = regeln.maxMinuten, arch.dauer.lowerBound > cap { continue }
                    if let dish = komponiereFruehstueck(arch: arch, tag: tag, entspannt: entspannt) {
                        return dish
                    }
                }
                return nil
            }
            guard let arch = archetypFuer(slot: slot) else { return nil }
            return komponiereHerzhaft(arch: arch, tag: tag, slot: slot, entspannt: entspannt)
        }

        mutating func generiereWoche() -> [PlannedDish] {
            var dishes: [PlannedDish] = []
            for tag in 0..<7 {
                // Pro Tag nur EIN warmes Gericht (Mittag oder Abend, per Seed entschieden);
                // der andere Warm-Slot bleibt bewusst leer.
                let warmerSlot = 1 + Int(rng.next() % 2)
                for slot in [0, warmerSlot] {
                    var fertig: PlannedDish?
                    var entspannt = false
                    for versuch in 0..<16 {
                        if versuch == 8 { entspannt = true }
                        if let d = generiereSlot(tag: tag, slot: slot, entspannt: entspannt) {
                            if !entspannt && existingNames.contains(d.name) { continue }
                            fertig = d
                            break
                        }
                    }
                    if var dish = fertig {
                        stimmKcal(dish: &dish)
                        registriere(dish: dish)
                        dishes.append(dish)
                    } else {
                        hints.append("\(PlanSlots.tagNaeme(tag)), \(PlanSlots.slotNaeme(slot)): nichts Passendes gefunden.")
                    }
                }
            }
            optimiereBudget(dishes: &dishes)
            return dishes
        }

        mutating func generiereErsatz(tag: Int, slot: Int) -> PlannedDish? {
            var fertig: PlannedDish?
            var entspannt = false
            for versuch in 0..<16 {
                if versuch == 8 { entspannt = true }
                if let d = generiereSlot(tag: tag, slot: slot, entspannt: entspannt) {
                    if !entspannt && existingNames.contains(d.name) { continue }
                    fertig = d
                    break
                }
            }
            guard var dish = fertig else {
                hints.append("Für diesen Slot ließ sich keine Alternative finden.")
                return nil
            }
            stimmKcal(dish: &dish)
            return dish
        }

        mutating func registriere(dish: PlannedDish) {
            existingNames.insert(dish.name)
            for z in dish.zutaten where [.fleisch, .fisch, .pflanzProtein, .ei, .satt].contains(z.klasse) {
                usedKeys.insert(z.itemKey)
            }
            let protKey = dish.zutaten.first(where: { [.fleisch, .fisch, .pflanzProtein, .ei].contains($0.klasse) })?.itemKey ?? "-"
            let sattKey = dish.zutaten.first(where: { $0.klasse == .satt })?.itemKey ?? "-"
            kombis.insert(protKey + "|" + sattKey)
        }

        // MARK: Budget-Optimierung ("Masse" statt Verzicht)

        mutating func optimiereBudget(dishes: inout [PlannedDish]) {
            guard let budget = regeln.budget, budget > 0 else { return }
            var runde = 0
            while dishes.reduce(0, { $0 + $1.kosten }) > budget && runde < 14 {
                runde += 1
                // Gericht mit teuerstem tier-1-Proteinzeile suchen
                var besterIdx: Int?
                var besterKosten: Double = 0
                var besteZeile: Int?
                for (di, var d) in dishes.enumerated() {
                    for (zi, zRow) in d.zutaten.enumerated() where zRow.klasse == .fleisch || zRow.klasse == .fisch {
                        let kosten = zRow.kosten(esser: d.esser)
                        if kosten > besterKosten {
                            besterKosten = kosten
                            besterIdx = di
                            besteZeile = zi
                        }
                    }
                }
                guard let di = besterIdx, let zi = besteZeile else { break }
                let alt = dishes[di].zutaten[zi]
                // Billigste zulässige Alternative gleicher Klasse, sonst pflanzlich.
                var pool = pantry.items.filter {
                    $0.klasse == alt.klasse && $0.key != alt.itemKey &&
                    RecipeGenerator.erlaubt($0, regeln: regeln)
                }
                if pool.isEmpty {
                    pool = pantry.items.filter {
                        $0.klasse == .pflanzProtein && $0.key != alt.itemKey &&
                        RecipeGenerator.erlaubt($0, regeln: regeln)
                    }
                }
                if let ersatz = billigDurchworfeln(pool) {
                    dishes[di].zutaten[zi].itemKey = ersatz.key
                    dishes[di].zutaten[zi].name = ersatz.name
                    dishes[di].zutaten[zi].preisProBasis = ersatz.preisProBasis
                    dishes[di].zutaten[zi].kcalJeBasis = kcalJeBasis(fuer: ersatz)
                    // Neue Kombination registrieren, damit die Abwechslung erhalten bleibt.
                    let alterName = dishes[di].name
                    if let pRange = alterName.range(of: alt.name) {
                        let neuerName = alterName.replacingCharacters(in: pRange, with: ersatz.name)
                        dishes[di].name = neuerName
                    }
                    stimmKcal(dish: &dishes[di])
                    _ = usedKeys.remove(alt.itemKey)
                    usedKeys.insert(ersatz.key)
                } else {
                    // Massnahme 2: Protein etwas senken, Sättigungsbeilage erhöhen.
                    for i in dishes[di].zutaten.indices {
                        let k = dishes[di].zutaten[i].klasse
                        if k == .fleisch || k == .fisch || k == .pflanzProtein || k == .ei {
                            dishes[di].zutaten[i].mengePP = max(60, dishes[di].zutaten[i].mengePP * 0.85)
                        }
                        if k == .satt {
                            dishes[di].zutaten[i].mengePP = min(450, dishes[di].zutaten[i].mengePP * 1.2)
                        }
                    }
                }
            }
            let summe = dishes.reduce(0, { $0 + $1.kosten })
            if summe > budget {
                hints.append(String(format: "Budget: %.2f \u{20ac} \u{fc}ber dem Wochenbudget \u{2014} im Katalog ließ sich kein günstigerer Mix finden.", summe - budget))
            }
        }
    }

    /// Kleiner Slot-Helper für Hinweistexte.
    enum PlanSlots {
        static let tage = ["Montag", "Dienstag", "Mittwoch", "Donnerstag", "Freitag", "Samstag", "Sonntag"]
        static let slots = ["Frügstück", "Mittag", "Abend"]

        static func tagNaeme(_ i: Int) -> String {
            tage[max(0, min(6, i))]
        }

        static func slotNaeme(_ i: Int) -> String {
            slots[max(0, min(2, i))]
        }
    }
}

// MARK: - Persistenter Dienst (SwiftData)

enum RecipeGeneratorService {

    /// Erzeugt ein ganzes Woche-Spektrum und ersetzt den aktuellen Plan.
    @MainActor
    @discardableResult
    static func wocheGenerieren(context: ModelContext, profile: HouseholdsProfile?,
                                iteration: UInt64, loggedIn: Bool = false) -> String? {
        let pantry = RecipeGenerator.ladePantry(context: context)
        guard !pantry.items.isEmpty else {
            return "Kein Preiskatalog vorhanden \u{2014} der Generator braucht Artikel aus dem Katalog."
        }
        let regeln = Rules.aus(profile: profile)
        let bestehende = ((try? context.fetch(FetchDescriptor<PlanEntry>())) ?? [])
            .filter { !$0.isTrashed }
        var namen: Set<String> = []
        for e in bestehende {
            if let r = e.recipe { namen.insert(r.name) }
        }
        var seed = basisSeed(profile: profile)
        seed = seed &+ iteration &* 0x9E37_79B9_7F4A_7C15
        var generator = RecipeGenerator.Generator(pantry: pantry, regeln: regeln,
                                                  seed: seed, existingNames: namen)
        var dishes = generator.generiereWoche()
        // Angebots-Champion: teuerste Zutat aufs Angebot der gewaehlten Maerkte.
        RecipeGenerator.angeboteAnwenden(dishes: &dishes, maerkte: profile?.maerkte ?? [])

        // Alten Plan leeren (Rezepte bleiben in der Bibliothek) — eingeloggte
        // Konten via Soft-Delete, damit der Sync die Loeschung spiegelt.
        for e in bestehende {
            TrashService.removePlanEntry(e, context: context, loggedIn: loggedIn)
        }
        schreibe(dishes: dishes, context: context)

        let hinweise = generator.hints
        if hinweise.isEmpty { return nil }
        return hinweise.joined(separator: " ")
    }

    /// Ersetzt genau einen Slot durch eine frisch generierte Alternative.
    @MainActor
    @discardableResult
    static func slotErsetzen(tag: Int, slot: Int, context: ModelContext,
                             profile: HouseholdsProfile?, iteration: UInt64,
                             loggedIn: Bool = false) -> String? {
        let pantry = RecipeGenerator.ladePantry(context: context)
        guard !pantry.items.isEmpty else {
            return "Kein Preiskatalog vorhanden — der Generator braucht Artikel aus dem Katalog."
        }
        let regeln = Rules.aus(profile: profile)
        let bestehende = ((try? context.fetch(FetchDescriptor<PlanEntry>())) ?? [])
            .filter { !$0.isTrashed }
        var namen: Set<String> = []
        var belegtKeys: Set<String> = []
        for e in bestehende {
            guard let r = e.recipe else { continue }
            if e.wochentag == tag && e.slot == slot { continue }
            namen.insert(r.name)
            for z in r.ingredients {
                belegtKeys.insert(z.name.lowercased())
            }
        }
        var seed = basisSeed(profile: profile)
        seed = seed &+ UInt64(tag * 10 + slot + 1) &+ iteration &* 0x9E37_79B9_7F4A_7C15
        var generator = RecipeGenerator.Generator(pantry: pantry, regeln: regeln,
                                                  seed: seed, existingNames: namen)
        // Wochenvorschau: schon geplante Hauptzutaten für die Abwechslung meiden.
        generator.usedKeys = belegtKeys
        guard let dish = generator.generiereErsatz(tag: tag, slot: slot) else {
            return generator.hints.first
        }
        // Angebots-Champion auch bei Alternativen.
        var dishNeu = dish
        RecipeGenerator.angebotAnwenden(dish: &dishNeu, maerkte: profile?.maerkte ?? [])
        // Alten Eintrag entfernen, neuen schreiben (soft, wenn synchronisiert).
        if let alt = bestehende.first(where: { $0.wochentag == tag && $0.slot == slot && !$0.isTrashed }) {
            TrashService.removePlanEntry(alt, context: context, loggedIn: loggedIn)
        }
        schreibe(dishes: [dishNeu], context: context)
        return generator.hints.first
    }

    private static func schreibe(dishes: [PlannedDish], context: ModelContext) {
        for d in dishes {
            let zutaten = d.zutaten.map { z in
                let (menge, einheit) = z.angezeigteMenge(esser: d.esser)
                return Ingredient(amount: menge, unit: einheit, name: z.name)
            }
            var tags = ["generiert", d.archetyp]
            tags.append(contentsOf: d.merkmale)
            if d.dauerMin <= 30 { tags.append("schnell") }
            // Angebots-Champion als Tag transportieren (Anzeige im Detail).
            if d.angebotErsparnis > 0, let markt = d.angebotMarkt {
                let artikel = d.angebotArtikel ?? ""
                tags.append("angebot:\(markt):\(artikel):\(Int((d.angebotErsparnis * 100).rounded()))")
            }
            let rezept = Recipe(
                name: d.name,
                ingredients: zutaten,
                steps: d.schritte.joined(separator: "\n\n"),
                dauerMin: d.dauerMin,
                kcal: d.kcalPP > 0 ? Int(d.kcalPP.rounded()) : nil,
                tags: tags,
                kategorie: d.archetyp,
                portionen: Int(d.esser)
            )
            context.insert(rezept)
            let entry = PlanEntry(wochentag: d.tag, slot: d.slot, recipe: rezept)
            context.insert(entry)
        }
        try? context.save()
    }

    /// Seed = stabiler Profil-Fingerprint + aktueller Wochentag + Iteration.
    private static func basisSeed(profile: HouseholdsProfile?) -> UInt64 {
        var teile: [String] = []
        if let p = profile {
            teile = [
                p.ernaehrungsform,
                p.geraete.sorted().joined(separator: ","),
                p.gemieden.sorted().joined(separator: ","),
                p.schwerpunkte.sorted().joined(separator: ","),
                p.kochzeiten.sorted().joined(separator: ","),
                String(p.kcalAktiv ? (p.kcalZiel ?? 0) : 0),
                String(p.wochenbudget),
                String(p.personen),
                p.kinder ? "kinder" : "",
                p.ziel ?? ""
            ]
        }
        let fingerprint = teile.joined(separator: "|")
        let wochentag = Calendar.current.component(.weekday, from: Date())
        return StableHash.fnv1a(fingerprint) &+ UInt64(truncatingIfNeeded: UInt32(wochentag))
    }
}
