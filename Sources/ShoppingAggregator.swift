import Foundation
import SwiftData

struct ShoppingItem: Identifiable {
    let key: String
    let display: String
    /// Klartext-Name der Zutat (fuer Preiskatalog-Match).
    let name: String
    /// Gesamtmenge bezogen auf `baseUnit` (g/ml bzw. Stueckzaehler bei "sonst").
    let baseQty: Double
    /// Basiseinheit: "g", "ml" oder z.B. "stk"/"el" (kleingeschrieben).
    let baseUnit: String
    var id: String { key }
}

/// Aggregiert alle Zutaten der Planeintr\u{e4}ge:
/// - gleiche Einheitstypen werden addiert (g/kg zu Gramm, ml/cl/dl/l zu Milliliter)
/// - andere Einheiten (Stk, TL, EL, ...) und mengenlose Angaben werden separat gehalten
/// - Schl\u{fc}ssel ist Einheit+Name, case-insensitive zusammengefasst
enum ShoppingAggregator {

    static func aggregate(entries: [PlanEntry]) -> [ShoppingItem] {
        var buckets: [String: Bucket] = [:]
        var order: [String] = []

        for entry in entries {
            guard let recipe = entry.recipe else { continue }
            for ingredient in recipe.ingredients {
                let unitRaw = ingredient.unit.trimmingCharacters(in: .whitespacesAndNewlines)
                let nameRaw = ingredient.name.trimmingCharacters(in: .whitespacesAndNewlines)
                let amountRaw = ingredient.amount.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !nameRaw.isEmpty else { continue }

                let key = unitRaw.lowercased() + "\u{31}" + nameRaw.lowercased()
                if buckets[key] == nil {
                    buckets[key] = Bucket(unitRaw: unitRaw, nameRaw: nameRaw, kind: classify(unitRaw))
                    order.append(key)
                }
                buckets[key]?.add(amountRaw: amountRaw, unitRaw: unitRaw)
            }
        }

        var items: [ShoppingItem] = []
        for key in order {
            if let bucket = buckets[key] {
                items.append(ShoppingItem(
                    key: key,
                    display: bucket.display(),
                    name: bucket.nameRaw,
                    baseQty: bucket.baseQuantity(),
                    baseUnit: bucket.baseUnit()
                ))
            }
        }
        return items.sorted {
            $0.display.localizedStandardCompare($1.display) == .orderedAscending
        }
    }

    private static func classify(_ unitRaw: String) -> Bucket.Kind {
        switch unitRaw.lowercased() {
        case "g", "kg":
            return .mass
        case "ml", "cl", "dl", "l":
            return .volume
        default:
            return .other
        }
    }
}

private struct Bucket {
    enum Kind { case mass, volume, other }

    let unitRaw: String
    let nameRaw: String
    let kind: Kind
    var total: Double = 0
    var extras: [String] = []

    mutating func add(amountRaw: String, unitRaw: String) {
        let normalized = amountRaw.replacingOccurrences(of: ",", with: ".")
        let value = Double(normalized)
        let lower = unitRaw.lowercased()

        switch kind {
        case .mass:
            let factor: Double = lower == "kg" ? 1000 : 1
            if let value {
                total += value * factor
            } else if !amountRaw.isEmpty {
                extras.append(amountRaw)
            }
        case .volume:
            let factor: Double
            switch lower {
            case "l": factor = 1000
            case "dl": factor = 100
            case "cl": factor = 10
            default: factor = 1
            }
            if let value {
                total += value * factor
            } else if !amountRaw.isEmpty {
                extras.append(amountRaw)
            }
        case .other:
            if let value {
                total += value
            } else if !amountRaw.isEmpty {
                extras.append(amountRaw)
            }
        }
    }

    func display() -> String {
        var amountParts: [String] = []
        switch kind {
        case .mass:
            if total >= 1000 { amountParts.append(formatNumber((total / 1000 * 10).rounded() / 10) + " kg") }
            else if total > 0 { amountParts.append(formatNumber(total) + " g") }
        case .volume:
            if total >= 1000 { amountParts.append(formatNumber((total / 1000 * 10).rounded() / 10) + " l") }
            else if total > 0 { amountParts.append(formatNumber(total) + " ml") }
        case .other:
            if total > 0 { amountParts.append(formatNumber(total)) }
        }
        amountParts.append(contentsOf: extras)
        let amountText = amountParts.joined(separator: ", ")

        if amountText.isEmpty { return nameRaw }
        switch kind {
        case .mass, .volume:
            return amountText + " " + nameRaw
        case .other:
            return unitRaw.isEmpty ? amountText + " " + nameRaw
                                   : amountText + " " + unitRaw + " " + nameRaw
        }
    }

    /// Menge bezogen auf `baseUnit()` (Gramm, Milliliter oder Stueck/Loeffel-Zaehler).
    func baseQuantity() -> Double {
        switch kind {
        case .mass, .volume, .other:
            return total
        }
    }

    /// Basiseinheit fuer Preiskatalog-Vergleich: "g", "ml" oder die
    /// kleingeschriebene Original-Einheit (z.B. "stk", "el").
    func baseUnit() -> String {
        switch kind {
        case .mass:
            return "g"
        case .volume:
            return "ml"
        case .other:
            let lower = unitRaw.lowercased()
            if ["st", "stk", "st\u{fc}ck"].contains(lower) { return "stk" }
            return lower
        }
    }

    private func formatNumber(_ value: Double) -> String {
        let roundedToTwo = (value * 100).rounded() / 100
        if abs(roundedToTwo.rounded() - roundedToTwo) < 0.001 {
            return String(Int(roundedToTwo.rounded()))
        }
        let text = String(format: "%.2f", roundedToTwo)
        let trimmed = text
            .replacingOccurrences(of: ".", with: ",")
            .trimmingTrailingZeros()
        return trimmed
    }
}

private extension String {
    func trimmingTrailingZeros() -> String {
        var result = self
        while result.hasSuffix("0") && !result.hasSuffix(",0") {
            result.removeLast()
        }
        if result.hasSuffix(",") {
            result.removeLast()
        }
        return result
    }
}
