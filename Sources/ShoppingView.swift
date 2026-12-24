import SwiftUI
import SwiftData

struct ShoppingView: View {
    @Query private var entries: [PlanEntry]
    @Query private var catalogPrices: [CatalogPrice]
    @Query private var overrides: [PriceOverride]
    @Query private var profiles: [HouseholdsProfile]

    private var profile: HouseholdsProfile? { profiles.first }

    /// Abgehakte Positionen: nur im Speicher, nicht persistiert.
    @State private var checked: Set<String> = []
    @State private var editingItem: ShoppingItem?

    private static let euroFormatter: NumberFormatter = {
        let nf = NumberFormatter()
        nf.locale = Locale(identifier: "de_DE")
        nf.numberStyle = .currency
        nf.currencyCode = "EUR"
        return nf
    }()

    var body: some View {
        NavigationStack {
            Group {
                if items.isEmpty {
                    ContentUnavailableView(
                        "Die Einkaufsliste ist leer",
                        systemImage: "basket",
                        description: Text("Plane zuerst Rezepte unter \u{201e}Plan\u{201c} \u{2013} dann erscheinen hier automatisch alle ben\u{f6}tigen Zutaten.")
                    )
                } else {
                    listView
                }
            }
            .navigationTitle("Einkauf")
            .onboardingGear()
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        checked.removeAll()
                    } label: {
                        Label("Liste neu", systemImage: "arrow.counterclockwise")
                    }
                    .disabled(items.isEmpty && checked.isEmpty)
                }
            }
            .sheet(item: $editingItem) { item in
                PriceOverrideSheet(
                    item: item,
                    overrideEntry: overrideEntry(for: item),
                    catalogEntry: catalogEntry(for: item)
                )
                .presentationDetents([.medium])
            }
        }
    }

    private var listView: some View {
        List {
            Section {
                ForEach(items) { item in
                    row(for: item)
                }
            } header: {
                Text("Woche \u{2013} gesamt")
            } footer: {
                shoppingFooter
            }
        }
        .animation(.default, value: checked)
    }

    /// Footer mit Schaetzung, Budget-"von"-Etikett + Fortschrittsbalken und
    /// Markierung der gewaehkten Maerkte.
    @ViewBuilder
    private var shoppingFooter: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let total = totalPriceText {
                if let profile {
                    HStack(spacing: 6) {
                        Text("von \(profile.wochenbudget) \u{20ac} \u{2013} Gesch\u{e4}tzt: \(total)")
                            .font(.headline)
                    }
                    ProgressView(value: min(totalEstimated / Double(max(profile.wochenbudget, 1)), 1.0))
                        .progressViewStyle(.linear)
                        .tint(Theme.accent)
                        .animation(.easeInOut, value: totalEstimated)
                } else {
                    Text("Gesch\u{e4}tzt: \(total)")
                        .font(.headline)
                }
            } else {
                Text("Preise folgen, sobald die Zutaten im Katalog gefunden werden.")
            }

            if let profile, !profile.maerkte.isEmpty {
                // Maerkte wirken bisher nur als Markierung im Warenkorb.
                HStack(spacing: 6) {
                    Text("\u{1f6d2}")
                    ForEach(ProfileOptions.maerkte.filter { profile.maerkte.contains($0.id) }, id: \.id) { m in
                        Text(m.titel)
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Capsule().fill(Theme.accent.opacity(0.14)))
                            .overlay(Capsule().strokeBorder(Theme.accent.opacity(0.35), lineWidth: 1))
                            .foregroundColor(Theme.accentText)
                    }
                    Text("(Markierung)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private var totalEstimated: Double {
        items.compactMap { effectivePrice(for: $0) }.reduce(0, +)
    }

    @ViewBuilder
    private func row(for item: ShoppingItem) -> some View {
        HStack(spacing: 12) {
            // Abhaken: eigener Button-Bereich, oeffnet keine Preisbearbeitung.
            Button {
                toggle(item.key)
            } label: {
                Image(systemName: checked.contains(item.key) ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(checked.contains(item.key) ? Color.green : Color.secondary)
            }
            .buttonStyle(.plain)

            // Zeile antippen: Preis manuell ueberschreiben.
            Button {
                editingItem = item
            } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.display)
                            .strikethrough(checked.contains(item.key), color: .secondary)
                            .foregroundStyle(checked.contains(item.key) ? Color.secondary : Color.primary)
                            .multilineTextAlignment(.leading)
                        if hasManualOverride(item) {
                            Text("manuell gesetzt")
                                .font(.caption2)
                                .foregroundStyle(Color.orange)
                        }
                    }
                    Spacer()
                    if let priceText = priceText(for: item) {
                        Text(priceText)
                            .foregroundStyle(hasManualOverride(item) ? Color.primary : Color.secondary)
                    }
                }
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: - Preise

    private var items: [ShoppingItem] {
        ShoppingAggregator.aggregate(entries: entries.filter { !$0.isTrashed })
    }

    /// Zugehoerige PriceOverride-Entitaet fuer ein Item (sofern vorhanden).
    private func overrideEntry(for item: ShoppingItem) -> PriceOverride? {
        let key = item.name.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        return overrides.first { $0.zutatKey == key && !$0.isTrashed }
    }

    private func hasManualOverride(_ item: ShoppingItem) -> Bool {
        overrideEntry(for: item) != nil
    }

    /// Bester Katalog-Eintrag fuer die Zutat (case-insensitiv), bevorzugt mit
    /// passender Basiseinheit.
    private func catalogEntry(for item: ShoppingItem) -> CatalogPrice? {
        let wanted = item.name.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        guard !wanted.isEmpty else { return nil }

        // PREISKATALOG-REGEL: Nur validierte Zeilen (markt leer) in allen
        // Berechnungen; RAW-Zeilen mit Markt sind bewusst außen vor.
        let pool = catalogPrices.filter { $0.markt.isEmpty }

        if let exact = pool.first(where: { $0.zutatKey == wanted && $0.basisEinheit == item.baseUnit }) {
            return exact
        }
        if let exactAnyUnit = pool.first(where: { $0.zutatKey == wanted }) {
            return exactAnyUnit
        }
        // Weiche Treffer: Teilstring-Vergleich (z.B. "Champignons" vs. "Champignon"),
        // bevorzugt gleiche Einheit, danach kuerzeste Bezeichnung.
        let fuzzy = pool.filter {
            ($0.basisEinheit == item.baseUnit)
                && ($0.zutatKey.contains(wanted) || wanted.contains($0.zutatKey))
        }
        if fuzzy.isEmpty {
            let anyUnit = pool.filter {
                $0.zutatKey.contains(wanted) || wanted.contains($0.zutatKey)
            }
            return anyUnit.min { $0.zutatKey.count < $1.zutatKey.count }
        }
        return fuzzy.min { $0.zutatKey.count < $1.zutatKey.count }
    }

    /// Effektiver Preis der Zeile: manueller Override schlaegt Katalog-Schaetzung.
    private func effectivePrice(for item: ShoppingItem) -> Double? {
        if let manual = overrideEntry(for: item)?.preis {
            return manual
        }
        guard let catalog = catalogEntry(for: item),
              catalog.menge > 0,
              catalog.basisEinheit == item.baseUnit
        else { return nil }
        return catalog.preisProBasis * item.baseQty
    }

    private func priceText(for item: ShoppingItem) -> String? {
        guard let price = effectivePrice(for: item) else { return nil }
        return Self.euroFormatter.string(from: NSNumber(value: price)) ?? String(format: "%.2f \u{20AC}", price)
    }

    private var totalPriceText: String? {
        let values = items.compactMap { effectivePrice(for: $0) }
        guard !values.isEmpty else { return nil }
        let total = values.reduce(0, +)
        return Self.euroFormatter.string(from: NSNumber(value: total))
    }

    private func toggle(_ key: String) {
        if checked.contains(key) {
            checked.remove(key)
        } else {
            checked.insert(key)
        }
    }
}

// MARK: - Manuelles Ueberschreiben

private struct PriceOverrideSheet: View {
    let item: ShoppingItem
    let overrideEntry: PriceOverride?
    let catalogEntry: CatalogPrice?

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var auth: AuthService

    @State private var priceInput: String = ""

    private static let euroFormatter: NumberFormatter = {
        let nf = NumberFormatter()
        nf.locale = Locale(identifier: "de_DE")
        nf.numberStyle = .currency
        nf.currencyCode = "EUR"
        return nf
    }()

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text(item.display)
                        .font(.headline)
                    TextField("Preis (EUR)", text: $priceInput)
                        .keyboardType(.decimalPad)
                } header: {
                    Text("Preis f\u{fc}r diese Position")
                } footer: {
                    Text("Dezimalkomma erlaubt, z.B. \u{201e}2,49\u{201c}. Leer lassen, um den Katalogwert zu verwenden.")
                }

                if let catalogEntry {
                    Section {
                        Text("Beste Katalogbasis f\u{fc}r \u{201e}\(catalogEntry.zutat)\u{201c}: " +
                             "\(Self.euroFormatter.string(from: NSNumber(value: catalogEntry.preisProBasis)) ?? "?") je \(catalogEntry.basisEinheit)" +
                             (catalogEntry.markt.isEmpty ? "" : " (\(catalogEntry.markt))"))
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    } header: {
                        Text("Katalog")
                    }
                }

                Section {
                    Button("\u{dc}bernehmen") { save() }
                        .disabled(parsedPrice == nil)
                    Button("Katalogwert wiederherstellen") { restoreCatalog() }
                        .disabled(overrideEntry == nil)
                }
            }
            .navigationTitle("Preis anpassen")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Fertig") { dismiss() }
                }
            }
        }
    }

    private var parsedPrice: Double? {
        let norm = priceInput
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: ",", with: ".")
        let value = Double(norm)
        guard let value, value >= 0, value < 10_000 else { return nil }
        return value
    }

    private func save() {
        guard let price = parsedPrice else { return }
        let key = item.name.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        if let existing = overrideEntry {
            existing.preis = price
            existing.deletedAt = nil // Revive, falls zuvor soft-deleted
        } else {
            context.insert(PriceOverride(zutatKey: key, preis: price))
        }
        do { try context.save() } catch { /* SwiftData-Fehler bewusst auffangen */ }
        dismiss()
    }

    private func restoreCatalog() {
        if let existing = overrideEntry {
            TrashService.removeOverride(existing, context: context, loggedIn: auth.isLoggedIn)
        }
        dismiss()
    }
}

/// Dummy-Typ entfernt: Der Katalogtreffer wird dem Sheet direkt mitgegeben.
