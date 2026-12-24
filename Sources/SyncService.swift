import Foundation
import SwiftData
import Supabase

/// Cloud-Sync (nur eingeloggte Konten), V1.3 mit Schema-Upgrade:
/// - Plan-Key ist (user_id, week_start, wochentag, slot) — `week_start` =
///   Montagswoche (ISO "yyyy-MM-dd"), beim Schreiben IMMER mitschicken.
/// - Soft-Delete: lokal `deleted_at = now()`; Pull liest soft-geloeschte
///   Zeilen MIT und loescht lokal echt; Neu-Beleben via Upsert mit
///   `deleted_at: null` im Payload (Unique-Constraint belebt die Zeile).
/// - `updated_at` pflegt ein DB-Trigger — beim Push NIE selbst mitschicken.
/// - Konflikt-Ordnung: VOR Upload Serverstamps je Tabelle holen und mit der
///   Baseline vom LETZTEN Sync vergleichen; nur Zeilen mit unveraendertem
///   Serverstand pushen — Drift => Konflikt-Badge, kein Blindoverwrite.
/// - Gaeste: bewusst KEIN Supabase-Aufruf (klassisches Offline-Verhalten).
@MainActor
final class SyncService: ObservableObject {
    static let shared = SyncService()

    @Published var isBusy = false
    @Published var lastError: String?
    @Published var lastSuccess: Date?
    @Published private(set) var lastActivitySummary = ""
    /// Zeilen, deren Push wegen Server-Drift zurueckgestellt wurde
    /// (=> "-sync-strategie-hinweis"-Badge im Zahnrad).
    @Published private(set) var conflictCount = 0

    private let client: SupabaseClient
    /// Grace-Fenster: eigene Pull-Inserts feuern `didSave` — 3 s keinen Push.
    private var suppressPushUntil: Date = .distantPast
    private var pendingSaveWork: DispatchWorkItem?
    private var observers: [NSObjectProtocol] = []

    /// Sync-Baseline: vom LETZTEN Pull/Push-Refresh bekannte Serverstamps.
    private var baselineProfiles: [UUID: String] = [:]
    private var baselineRecipes: [UUID: String] = [:]
    private var baselinePlan: [String: String] = [:]   // "tag-slot" -> stamp
    private var baselineOverrides: [String: String] = [:] // zutatkey -> stamp

    init(client: SupabaseClient = SupabaseService.client) {
        self.client = client
    }

    // MARK: - Live-Save-Beobachtung

    /// Startet debounced Push nach jeder lokalen Aenderung (idempotent).
    func startObservingChanges() {
        guard observers.isEmpty else { return }
        let observer = NotificationCenter.default.addObserver(
            forName: ModelContext.didSave, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.schedulePush()
            }
        }
        observers.append(observer)
    }

    private func schedulePush() {
        guard Date() >= suppressPushUntil else { return }
        pendingSaveWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self, let context = MainContextHolder.context else { return }
                Task { await self.pushAll(context: context, reason: "Änderungen erkannt") }
            }
        }
        pendingSaveWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 2, execute: work)
    }

    // MARK: - Session-Gate

    private func activeUserID() async -> UUID? {
        guard let session = try? await client.auth.session else { return nil }
        return session.user.id
    }

    // MARK: - Pull

    /// Holt Profil, Rezepte, Plan (nur aktuelle Woche), Overrides;Remote-
    /// Soft-Deletes => lokale Endloeschung; foellt die Sync-Baseline.
    func pullAndMerge(context: ModelContext) async {
        guard !isBusy else { return }
        guard let userID = await activeUserID() else {
            lastError = nil
            return
        }
        isBusy = true
        defer { isBusy = false }
        do {
            try await pullProfile(context: context, userID: userID)
            try await pullRecipes(context: context, userID: userID)
            try await pullPlanEntries(context: context, userID: userID)
            try await pullOverrides(context: context, userID: userID)
            try context.save()
            suppressPushUntil = Date().addingTimeInterval(3)
            lastError = nil
            lastSuccess = Date()
            lastActivitySummary = "Stand geholt"
        } catch {
            lastError = Self.describe(error)
        }
    }

    private func pullProfile(context: ModelContext, userID: UUID) async throws {
        let rows: [ProfileRow] = try await client.database
            .from("profiles")
            .select()
            .eq("id", value: userID.uuidString)
            .execute()
            .value
        guard let row = rows.first else { return }
        baselineProfiles[row.id] = row.updated_at
        let descriptor = FetchDescriptor<HouseholdsProfile>()
        let locals = (try? context.fetch(descriptor)) ?? []
        if let local = locals.first {
            if WeekClock.isNewer(row.updated_at, than: local.updatedAtISO) {
                ProfileMapper.apply(row, to: local)
            }
        } else {
            let profile = HouseholdsProfile()
            ProfileMapper.apply(row, to: profile)
            context.insert(profile)
        }
    }

    private func pullRecipes(context: ModelContext, userID: UUID) async throws {
        let rows: [RecipeRow] = try await client.database
            .from("recipes")
            .select()
            .eq("user_id", value: userID.uuidString)
            .execute()
            .value
        guard !rows.isEmpty else { return }
        let descriptor = FetchDescriptor<Recipe>()
        let locals = (try? context.fetch(descriptor)) ?? []
        var byCloudID: [UUID: Recipe] = [:]
        for recipe in locals {
            if let cid = recipe.cloudID { byCloudID[cid] = recipe }
        }
        for row in rows {
            if let stamp = row.updated_at { baselineRecipes[row.id] = stamp }
            if row.deleted_at != nil {
                // Remote weich geloescht: lokal endgueltig entfernen.
                if let existing = byCloudID[row.id] {
                    context.delete(existing)
                }
                continue
            }
            if let existing = byCloudID[row.id] {
                if WeekClock.isNewer(row.updated_at, than: existing.updatedAtISO) {
                    RecipeMapper.apply(row, to: existing)
                }
            } else {
                let fresh = RecipeMapper.makeLocal(row)
                context.insert(fresh)
                byCloudID[row.id] = fresh
            }
        }
    }

    private func pullPlanEntries(context: ModelContext, userID: UUID) async throws {
        let rows: [PlanEntryRow] = try await client.database
            .from("plan_entries")
            .select()
            .eq("user_id", value: userID.uuidString)
            .eq("week_start", value: WeekClock.currentMondayISO())
            .execute()
            .value
        guard !rows.isEmpty else { return }
        let recipeDescriptor = FetchDescriptor<Recipe>()
        let recipes = (try? context.fetch(recipeDescriptor)) ?? []
        var recipeByID: [UUID: Recipe] = [:]
        for recipe in recipes {
            if let cid = recipe.cloudID, !recipe.isTrashed { recipeByID[cid] = recipe }
        }
        let entryDescriptor = FetchDescriptor<PlanEntry>()
        let entries = (try? context.fetch(entryDescriptor)) ?? []
        var byCell: [String: PlanEntry] = [:]
        for entry in entries where !entry.isTrashed {
            byCell["\(entry.wochentag)-\(entry.slot)"] = entry
        }
        for row in rows {
            if let stamp = row.updated_at {
                baselinePlan["\(row.wochentag)-\(row.slot)"] = stamp
            }
            let cell = "\(row.wochentag)-\(row.slot)"
            if row.deleted_at != nil {
                if let local = byCell[cell] {
                    context.delete(local)
                    byCell[cell] = nil
                }
                continue
            }
            let recipe = row.recipe_id.flatMap { recipeByID[$0] }
            if let local = byCell[cell] {
                local.recipe = recipe
                local.cloudID = row.id
                local.updatedAtISO = row.updated_at
                if let ws = row.week_start { local.weekStart = ws }
            } else {
                let fresh = PlanEntry(wochentag: row.wochentag, slot: row.slot,
                                      recipe: recipe, weekStart: row.week_start)
                fresh.cloudID = row.id
                fresh.updatedAtISO = row.updated_at
                context.insert(fresh)
                byCell[cell] = fresh
            }
        }
    }

    private func pullOverrides(context: ModelContext, userID: UUID) async throws {
        let rows: [PriceOverrideRow] = try await client.database
            .from("price_overrides")
            .select()
            .eq("user_id", value: userID.uuidString)
            .execute()
            .value
        guard !rows.isEmpty else { return }
        let descriptor = FetchDescriptor<PriceOverride>()
        let locals = (try? context.fetch(descriptor)) ?? []
        var byKey: [String: PriceOverride] = [:]
        for entry in locals {
            byKey[entry.zutatKey.lowercased()] = entry
        }
        for row in rows {
            let key = row.zutat_key.lowercased()
            if let stamp = row.updated_at { baselineOverrides[key] = stamp }
            if row.deleted_at != nil {
                if let local = byKey[key] {
                    context.delete(local)
                    byKey[key] = nil
                }
                continue
            }
            if let local = byKey[key] {
                if WeekClock.isNewer(row.updated_at, than: local.updatedAtISO) {
                    local.preis = row.preis
                    local.updatedAtISO = row.updated_at
                }
            } else {
                let fresh = PriceOverride(zutatKey: key, preis: row.preis)
                fresh.cloudID = row.id
                fresh.updatedAtISO = row.updated_at
                context.insert(fresh)
                byKey[key] = fresh
            }
        }
    }

    // MARK: - Push

    /// Haupt-Push. Konflikt-Ordnung: Serverstand vs. Sync-Baseline je Zeile;
    /// nur bei unverändertem Serverstand wird geschrieben, Drift =>
    /// conflictCount++ (Badge) statt blindes Überschreiben.
    func pushAll(context: ModelContext, reason: String = "Änderungen erkannt") async {
        guard !isBusy else { return }
        guard await activeUserID() != nil else {
            lastError = nil
            return
        }
        isBusy = true
        defer { isBusy = false }
        do {
            var conflicts = 0
            try await pushProfileNow(context: context, conflicts: &conflicts)
            try await pushRecipesNow(context: context, conflicts: &conflicts)
            try await pushPlanNow(context: context, conflicts: &conflicts)
            try await pushOverridesNow(context: context, conflicts: &conflicts)
            try context.save()
            await refreshBaselines(userID: try await client.auth.session.user.id)
            TrashService.purgeTrashed(context: context)
            lastError = nil
            lastSuccess = Date()
            conflictCount = conflicts
            lastActivitySummary = conflicts == 0
                ? "\(reason) · hochgeladen"
                : "\(reason) · hochgeladen, \(conflicts) Konflikt(e) warten"
        } catch {
            lastError = Self.describe(error)
        }
    }

    /// Nach dem Onboarding: nur das Profil rausschieben.
    func pushProfileAfterOnboarding(context: ModelContext) async {
        guard !isBusy, await activeUserID() != nil else { return }
        isBusy = true
        defer { isBusy = false }
        do {
            var conflicts = 0
            try await pushProfileNow(context: context, conflicts: &conflicts)
            try context.save()
            await refreshBaselines(userID: try await client.auth.session.user.id)
            lastError = nil
            lastSuccess = Date()
            conflictCount = conflicts
            lastActivitySummary = "Profil gespeichert · hochgeladen"
        } catch {
            lastError = Self.describe(error)
        }
    }

    // MARK: Push: Profil

    private func pushProfileNow(context: ModelContext, conflicts: inout Int) async throws {
        let descriptor = FetchDescriptor<HouseholdsProfile>()
        guard let profile = (try? context.fetch(descriptor))?.first else { return }
        let session = try await client.auth.session
        // profiles.id ist PK auf der Auth-UID (FK zu auth.users) — nicht die
        // lokale Geraete-UUID.
        let uid = session.user.id
        // Serverstamp je Zeile vor dem Upload holen.
        let remote: [ProfileRow] = try await client.database
            .from("profiles")
            .select()
            .eq("id", value: uid.uuidString)
            .execute()
            .value
        let serverStamp = remote.first?.updated_at
        let baseline = baselineProfiles[uid]
        // Drift? (Server geaendert, seit wir zuletzt geschaut haben.)
        if stampsDiffer(serverStamp, baseline) {
            conflicts += 1
            return
        }
        // updated_at NICHT senden — DB-Trigger setzt die Serverzeit.
        let payload = ProfileUpsertPayload(from: profile, id: uid, email: session.user.email)
        try await client.database
            .from("profiles")
            .upsert(payload, onConflict: "id")
            .execute()
    }

    // MARK: Push: Rezepte

    private func pushRecipesNow(context: ModelContext, conflicts: inout Int) async throws {
        let userID = try await client.auth.session.user.id
        let descriptor = FetchDescriptor<Recipe>()
        let recipes = (try? context.fetch(descriptor)) ?? []
        guard !recipes.isEmpty else { return }
        var dirty = false
        for recipe in recipes where recipe.cloudID == nil {
            if recipe.isTrashed {
                // Nie gesynced und weich geloescht -> lokal endgueltig weg.
                context.delete(recipe)
            } else {
                recipe.cloudID = UUID()
            }
            dirty = true
        }
        if dirty { try? context.save() }

        let syncable = recipes.compactMap { recipe -> Recipe? in
            recipe.cloudID == nil ? nil : recipe
        }
        let ids = syncable.compactMap { $0.cloudID?.uuidString }
        guard !ids.isEmpty else { return }
        // Serverstamps der betroffenen Zeilen vor dem Upload holen.
        let remote: [RecipeRow] = try await client.database
            .from("recipes")
            .select("id,updated_at,deleted_at")
            .in("id", value: ids)
            .execute()
            .value
        var serverStamps: [UUID: String?] = [:]
        for row in remote { serverStamps[row.id] = row.updated_at }

        var upserts: [RecipeUpsertPayload] = []
        var acked: [Recipe] = []
        for recipe in syncable {
            guard let cid = recipe.cloudID else { continue }
            let serverStamp = serverStamps[cid] ?? nil
            let baseline = baselineRecipes[cid]
            if stampsDiffer(serverStamp, baseline) && !recipe.isTrashed {
                // Server meanwhile geaendert (anderes Geraet) — nicht blind
                // drueberschreiben, Konflikt anzeigen. Ausnahme: eigene
                // Soft-Delete-Spiegelung geht IMMER durch, sonst bleiben
                // Loeschungen ewig haengen.
                conflicts += 1
                continue
            }
            upserts.append(RecipeUpsertPayload(from: recipe, userID: userID))
            if recipe.isTrashed { acked.append(recipe) }
        }
        guard !upserts.isEmpty else { return }
        try await client.database
            .from("recipes")
            .upsert(upserts, onConflict: "id")
            .execute()
        // Bestaetigte Soft-Deletes lokal endgueltig abtragen.
        for recipe in acked { context.delete(recipe) }
    }

    // MARK: Push: Plan (week_start Pflicht; Soft-Delete-Spiegelung; Revive)

    private func pushPlanNow(context: ModelContext, conflicts: inout Int) async throws {
        let userID = try await client.auth.session.user.id
        let weekStart = WeekClock.currentMondayISO()

        let recipeDescriptor = FetchDescriptor<Recipe>()
        let recipes = (try? context.fetch(recipeDescriptor)) ?? []
        var recipeByID: [UUID: Recipe] = [:]
        for recipe in recipes {
            if let cid = recipe.cloudID { recipeByID[cid] = recipe }
        }

        let entryDescriptor = FetchDescriptor<PlanEntry>()
        let entries = (try? context.fetch(entryDescriptor)) ?? []
        let live = entries.filter { !$0.isTrashed }
        let trashed = entries.filter { $0.isTrashed }

        // Aktive Zeilen: Upsert mit week_start + deleted_at = null.
        var upserts: [PlanEntryUpsertPayload] = []
        var liveCells: Set<String> = []
        var liveByKey: [String: PlanEntry] = [:]
        for entry in live {
            guard let recipe = entry.recipe, let cid = recipe.cloudID else { continue }
            let cell = "\(entry.wochentag)-\(entry.slot)"
            liveCells.insert(cell)
            liveByKey[cell] = entry
            upserts.append(PlanEntryUpsertPayload(
                from: entry, userID: userID, weekStart: weekStart, recipeID: cid
            ))
        }
        // Weich geloeschte NUR spiegeln, wenn derselbe Slot nicht live neu
        // belegt wurde (sonst Uniq-Kollision).
        for entry in trashed {
            guard entry.cloudID != nil else {
                context.delete(entry) // nie gesynced -> gleich endgueltig weg
                continue
            }
            let cell = "\(entry.wochentag)-\(entry.slot)"
            if liveCells.contains(cell) {
                context.delete(entry) // Slot neu belegt: Upsert lebender Eintrag
                continue
            }
            upserts.append(PlanEntryUpsertPayload(
                softDeleted: entry, userID: userID,
                weekStart: entry.weekStart ?? weekStart
            ))
        }
        if !upserts.isEmpty {
            try await client.database
                .from("plan_entries")
                .upsert(upserts, onConflict: "user_id,week_start,wochentag,slot")
                .execute()
        }
        for (cell, entry) in liveByKey {
            entry.weekStart = weekStart
            baselinePlan[cell] = nil // Post-Refresh setzt konsistente Stamps
        }
    }

    // MARK: Push: Overrides (Revive via deleted_at null)

    private func pushOverridesNow(context: ModelContext, conflicts: inout Int) async throws {
        let userID = try await client.auth.session.user.id
        let descriptor = FetchDescriptor<PriceOverride>()
        let locals = (try? context.fetch(descriptor)) ?? []
        guard !locals.isEmpty else { return }
        let keys = locals.map { $0.zutatKey.lowercased() }
        // Serverstand vor dem Upload holen.
        let remote: [PriceOverrideRow] = try await client.database
            .from("price_overrides")
            .select()
            .eq("user_id", value: userID.uuidString)
            .in("zutat_key", value: keys)
            .execute()
            .value
        var serverByKey: [String: String?] = [:]
        for row in remote { serverByKey[row.zutat_key.lowercased()] = row.updated_at }

        var upserts: [PriceOverrideUpsertPayload] = []
        var ackedDeletes: [PriceOverride] = []
        for override in locals {
            let key = override.zutatKey.lowercased()
            let serverStamp = serverByKey[key] ?? nil
            let baseline = baselineOverrides[key]
            if stampsDiffer(serverStamp, baseline) {
                conflicts += 1
                continue
            }
            if override.isTrashed {
                guard override.cloudID != nil else {
                    context.delete(override)
                    continue
                }
                upserts.append(PriceOverrideUpsertPayload(softDeleted: override, userID: userID))
                ackedDeletes.append(override)
            } else {
                upserts.append(PriceOverrideUpsertPayload(live: override, userID: userID))
            }
        }
        if !upserts.isEmpty {
            try await client.database
                .from("price_overrides")
                .upsert(upserts, onConflict: "user_id,zutat_key")
                .execute()
        }
        // Bestaetigte Deletes lokal endgueltig abtragen.
        for entry in ackedDeletes {
            context.delete(entry)
        }
    }

    // MARK: Baseline-Refresh (nach erfolgreichem Push)

    private struct RecipeStampRow: Codable {
        let id: UUID
        let updated_at: String?
    }

    private struct PlanStampRow: Codable {
        let id: UUID
        let wochentag: Int
        let slot: Int
        let updated_at: String?
    }

    private struct OverrideStampRow: Codable {
        let zutat_key: String
        let updated_at: String?
    }

    private struct ProfileStampRow: Codable {
        let id: UUID
        let updated_at: String?
    }

    /// Holt id+updated_at aller eigenen Zeilen und friert die Baseline ein —
    /// der Massstab fuer die Drift-Detection des naechsten Pushs.
    private func refreshBaselines(userID: UUID) async {
        do {
            let profileRows: [ProfileStampRow] = try await client.database
                .from("profiles")
                .select("id,updated_at")
                .eq("id", value: userID.uuidString)
                .execute()
                .value
            var newProfiles: [UUID: String] = [:]
            for row in profileRows { newProfiles[row.id] = row.updated_at }
            baselineProfiles = newProfiles

            let recipeRows: [RecipeStampRow] = try await client.database
                .from("recipes")
                .select("id,updated_at")
                .eq("user_id", value: userID.uuidString)
                .execute()
                .value
            var newRecipes: [UUID: String] = [:]
            for row in recipeRows { newRecipes[row.id] = row.updated_at }
            baselineRecipes = newRecipes

            let planRows: [PlanStampRow] = try await client.database
                .from("plan_entries")
                .select("id,wochentag,slot,updated_at")
                .eq("user_id", value: userID.uuidString)
                .eq("week_start", value: WeekClock.currentMondayISO())
                .execute()
                .value
            var newPlan: [String: String] = [:]
            for row in planRows { newPlan["\(row.wochentag)-\(row.slot)"] = row.updated_at }
            baselinePlan = newPlan

            let overrideRows: [OverrideStampRow] = try await client.database
                .from("price_overrides")
                .select("zutat_key,updated_at")
                .eq("user_id", value: userID.uuidString)
                .execute()
                .value
            var newOverrides: [String: String] = [:]
            for row in overrideRows { newOverrides[row.zutat_key.lowercased()] = row.updated_at }
            baselineOverrides = newOverrides
        } catch {
            // Baseline veraltet -> naechster Push vergleicht konservativ.
        }
    }

    /// Zwei ISO-Stamps vergleichen; NIL-Muster: nil==nil gilt gleich.
    private func stampsDiffer(_ server: String?, _ baseline: String?) -> Bool {
        switch (server, baseline) {
        case (nil, nil): return false
        case let (s?, b?): return s != b
        default: return true // Seite kennt die Zeile nicht => Differenz
        }
    }

    // MARK: - Phase-Ausblick: price_catalog NUR LESEN

    /// Global lesbarer Katalog — nur VALIDIERTE Zeilen (markt null/leer).
    /// RAW-Crawler-Zeilen (markt="Lidl"/"Netto", teils fehlerhafte Mengen/
    /// Grundpreise) duerfen NICHT in Kosten-, Budget- oder Generatorrechnungen
    /// einfliessen und werden daher bewusst nicht geliefert.
    ///
    /// Supabase/PostgREST liefert serverseitig hoechstens 1000 Zeilen pro
    /// Abfrage — daher wird hier SEITENWEISE (.range) geladen, bis eine
    /// Seite unvollstaendig ist (oder das Sicherheitslimit erreicht ist).
    func fetchValidatedCatalog(pageSize: Int = 1000, maxPages: Int = 10) async -> [PriceCatalogRow] {
        var alle: [PriceCatalogRow] = []
        for seite in 0..<maxPages {
            let von = seite * pageSize
            let bis = von + pageSize - 1
            do {
                let teil: [PriceCatalogRow] = try await client.database
                    .from("price_catalog")
                    .select()

                    .order("zutat", ascending: true)
                    .range(from: von, to: bis)
                    .execute()
                    .value
                alle.append(contentsOf: teil.filter { ($0.markt ?? "").isEmpty })
                lastError = nil
                if teil.count < pageSize { break } // letzte (unvollstaendige) Seite
            } catch {
                lastError = Self.describe(error)
                // Teilergebnis behalten: bereits geladene Seiten bleiben nutzbar
                break
            }
        }
        return alle
    }

    // MARK: - Helpers

    nonisolated static func describe(_ error: Error) -> String {
        if let postgrestError = error as? PostgrestError {
            return "Sync-Fehler (Datenbank): \(postgrestError.message)"
        }
        return "Offline/Fehler — lokale Änderungen bleiben erhalten: \(error.localizedDescription)"
    }
}

/// Haelt den Haupt-ModelContext fuer den SaveObserver (wird beim Start gesetzt).
@MainActor
enum MainContextHolder {
    static var context: ModelContext?
}
