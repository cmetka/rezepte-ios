import Foundation

// MARK: - Upsert-Payloads (encoden den SERVERSEITIG verwalteten Rest explizit)

/// Gemeinsame Regel aller Payloads:
/// - `updated_at` wird NIE geschickt (Postgres-Trigger setzt die Serverzeit).
/// - `deleted_at` wird EXPIZIT als JSON-null encodiert, wenn die Zeile lebt —
///   nur so hebelt der Upsert auf dem Unique-Index einen frueheren
///   Soft-Delete zuverlaessig wieder auf (Revive).
enum SyncPayloadJSON {
    static func set<K: CodingKey>(_ value: String?, forKey key: K, in container: inout KeyedEncodingContainer<K>) throws {
        if let value {
            try container.encode(value, forKey: key)
        } else {
            try container.encodeNil(forKey: key)
        }
    }
}

// MARK: profiles

/// Upsert auf `profiles` (PK id = Auth-UID). Alle Onboarding-Felder;
/// `email` dient nur der Anzeige-Spiegelung.
struct ProfileUpsertPayload: Encodable {
    enum CodingKeys: String, CodingKey {
        case id, email, geraete, ohne, schwerpunkte, ziel
        case kcal_ziel, kcal_aktiv, ernaehrung, kochzeit
        case budget, personen, kinder
    }

    let id: UUID
    let email: String?
    let geraete: [String]
    let ohne: [String]
    let schwerpunkte: [String]
    let ziel: String?
    let kcal_ziel: Int?
    let kcal_aktiv: Bool
    let ernaehrung: String
    let kochzeit: String
    let budget: Double
    let personen: Int
    let kinder: Bool

    init(from profile: HouseholdsProfile, id authUID: UUID, email: String?) {
        self.id = authUID
        self.email = email
        self.geraete = profile.geraete.sorted()
        self.ohne = profile.gemieden.sorted()
        self.schwerpunkte = profile.schwerpunkte.sorted()
        self.ziel = profile.ziel
        self.kcal_ziel = profile.kcalAktiv ? profile.kcalZiel : nil
        self.kcal_aktiv = profile.kcalAktiv
        self.ernaehrung = profile.ernaehrungsform
        self.kochzeit = profile.kochzeiten.sorted().first ?? ""
        self.budget = Double(profile.wochenbudget)
        self.personen = profile.personen
        self.kinder = profile.kinder
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try SyncPayloadJSON.set(email, forKey: .email, in: &c)
        try c.encode(geraete, forKey: .geraete)
        try c.encode(ohne, forKey: .ohne)
        try c.encode(schwerpunkte, forKey: .schwerpunkte)
        try SyncPayloadJSON.set(ziel, forKey: .ziel, in: &c)
        try SyncPayloadJSON.set(kcal_ziel, forKey: .kcal_ziel, in: &c)
        try c.encode(kcal_aktiv, forKey: .kcal_aktiv)
        try c.encode(ernaehrung, forKey: .ernaehrung)
        try c.encode(kochzeit, forKey: .kochzeit)
        try c.encode(budget, forKey: .budget)
        try c.encode(personen, forKey: .personen)
        try c.encode(kinder, forKey: .kinder)
    }
}

// MARK: recipes

/// Upsert auf `recipes` (PK id = cloudID, user_id = Auth-UID);
/// `zutaten` als jsonb-Array mit der lokalen `Ingredient`-Struktur.
struct RecipeUpsertPayload: Encodable {
    enum CodingKeys: String, CodingKey {
        case id, user_id, name, kategorie, dauer_min, kcal, portionen
        case schritte, tipp, tags, zutaten, deleted_at
    }

    let id: UUID
    let user_id: UUID
    let name: String
    let kategorie: String?
    let dauer_min: Int?
    let kcal: Int?
    let portionen: Int?
    let schritte: String
    let tipp: String?
    let tags: [String]
    let zutaten: [IngredientWire]
    let deleted_at: String?

    init(from recipe: Recipe, userID: UUID) {
        self.id = recipe.cloudID ?? UUID()
        self.user_id = userID
        self.name = recipe.name
        self.kategorie = recipe.kategorie
        self.dauer_min = recipe.dauerMin
        self.kcal = recipe.kcal
        self.portionen = recipe.portionen
        self.schritte = recipe.steps
        self.tipp = recipe.notes
        self.tags = recipe.tags.sorted()
        self.zutaten = recipe.ingredients.map { IngredientWire(from: $0) }
        self.deleted_at = recipe.deletedAt.map { SyncClock.isoNow(from: $0) }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(user_id, forKey: .user_id)
        try c.encode(name, forKey: .name)
        try SyncPayloadJSON.set(kategorie, forKey: .kategorie, in: &c)
        try SyncPayloadJSON.set(dauer_min, forKey: .dauer_min, in: &c)
        try SyncPayloadJSON.set(kcal, forKey: .kcal, in: &c)
        try SyncPayloadJSON.set(portionen, forKey: .portionen, in: &c)
        try c.encode(schritte, forKey: .schritte)
        try SyncPayloadJSON.set(tipp, forKey: .tipp, in: &c)
        try c.encode(tags, forKey: .tags)
        try c.encode(zutaten, forKey: .zutaten)
        try SyncPayloadJSON.set(deleted_at, forKey: .deleted_at, in: &c)
    }
}

// MARK: plan_entries

/// Upsert auf `plan_entries` (Unique: user_id+week_start+wochentag+slot).
/// Live-Variante schreibt `deleted_at = null` (Revive), Soft-Delete-Variante
/// spiegelt den geloeschten Stand in die Monatgswoche des Eintrags.
struct PlanEntryUpsertPayload: Encodable {
    enum CodingKeys: String, CodingKey {
        case id, user_id, week_start, wochentag, slot, recipe_id
        case household_id, deleted_at
    }

    let id: UUID?
    let user_id: UUID
    let week_start: String
    let wochentag: Int
    let slot: Int
    let recipe_id: UUID?
    let household_id: String?
    let deleted_at: String?

    /// Lebender Eintrag (Revive: deleted_at explizit null).
    init(from entry: PlanEntry, userID: UUID, weekStart: String, recipeID: UUID) {
        self.id = entry.cloudID
        self.user_id = userID
        self.week_start = weekStart
        self.wochentag = entry.wochentag
        self.slot = entry.slot
        self.recipe_id = recipeID
        self.household_id = entry.householdID
        self.deleted_at = nil
    }

    /// Weich geloeschter Eintrag (Spiegelung von `deleted_at`).
    init(softDeleted entry: PlanEntry, userID: UUID, weekStart: String) {
        self.id = entry.cloudID
        self.user_id = userID
        self.week_start = weekStart
        self.wochentag = entry.wochentag
        self.slot = entry.slot
        self.recipe_id = entry.recipe?.cloudID
        self.household_id = entry.householdID
        self.deleted_at = entry.deletedAt.map { SyncClock.isoNow(from: $0) }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try SyncPayloadJSON.set(id, forKey: .id, in: &c)
        try c.encode(user_id, forKey: .user_id)
        try c.encode(week_start, forKey: .week_start)
        try c.encode(wochentag, forKey: .wochentag)
        try c.encode(slot, forKey: .slot)
        try SyncPayloadJSON.set(recipe_id, forKey: .recipe_id, in: &c)
        try SyncPayloadJSON.set(household_id, forKey: .household_id, in: &c)
        try SyncPayloadJSON.set(deleted_at, forKey: .deleted_at, in: &c)
    }
}

// MARK: price_overrides

/// Upsert auf `price_overrides` (Unique: user_id+zutat_key).
struct PriceOverrideUpsertPayload: Encodable {
    enum CodingKeys: String, CodingKey {
        case id, user_id, zutat_key, preis, deleted_at
    }

    let id: UUID?
    let user_id: UUID
    let zutat_key: String
    let preis: Double
    let deleted_at: String?

    init(live override_: PriceOverride, userID: UUID) {
        self.id = override_.cloudID
        self.user_id = userID
        self.zutat_key = override_.zutatKey.lowercased()
        self.preis = override_.preis
        self.deleted_at = nil
    }

    init(softDeleted override_: PriceOverride, userID: UUID) {
        self.id = override_.cloudID
        self.user_id = userID
        self.zutat_key = override_.zutatKey.lowercased()
        self.preis = override_.preis
        self.deleted_at = override_.deletedAt.map { SyncClock.isoNow(from: $0) }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try SyncPayloadJSON.set(id, forKey: .id, in: &c)
        try c.encode(user_id, forKey: .user_id)
        try c.encode(zutat_key, forKey: .zutat_key)
        try c.encode(preis, forKey: .preis)
        try SyncPayloadJSON.set(deleted_at, forKey: .deleted_at, in: &c)
    }
}
