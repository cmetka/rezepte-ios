import Foundation
import SwiftData

/// Ein roher Zeileneintrag des Preiskatalogs (aus der CSV gelesen).
struct CatalogEntry {
    var zutat: String
    var markt: String
    var artikel: String
    /// Preis in Cent fuer die angegebene Menge/Einheit.
    var preisCent: Int
    var menge: Double
    var einheit: String
}

/// Abstraktion ueber die Preiskatalog-Beschaffung.
///
/// Aktuell (V1) wird ausschliesslich die lokal gebuendelte Datei
/// `Prices/catalog.csv` gelesen. Fuer die geplante Server-Synchronisation
/// (REST-API auf dem eigenen NAS) ist die Schnittstelle bereits vorgesehen;
/// siehe `syncFromServer()` und README ("Geplante Architektur: Preiskatalog-Sync").
protocol PriceCatalogService {
    /// Laedt den Katalog aus der lokalen, eingebuendelten CSV.
    func loadLocal() throws -> [CatalogEntry]

    /// Synchronisiert den Katalog mit einem Server (aktuell bewusst
    /// unimplementiert; wird erst mit dem NAS-Backend / Account-System
    /// in einer spaeteren Version aktiviert).
    func syncFromServer(baseURL: URL) async throws -> [CatalogEntry]
}

/// Standard-Implementierung ohne Netzwerkzugriff.
final class LocalPriceCatalogService: PriceCatalogService {

    static let shared = LocalPriceCatalogService()

    enum CatalogError: LocalizedError {
        case fileNotFound
        case notParsable

        var errorDescription: String? {
            switch self {
            case .fileNotFound:
                return "Preiskatalog (catalog.csv) wurde im Bundle nicht gefunden."
            case .notParsable:
                return "Preiskatalog konnte nicht ausgewertet werden."
            }
        }
    }

    func loadLocal() throws -> [CatalogEntry] {
        guard let url = Bundle.main.url(forResource: "catalog", withExtension: "csv", subdirectory: nil) else {
            throw CatalogError.fileNotFound
        }
        let data = try Data(contentsOf: url)
        return try Self.parse(data: data)
    }

    /// Parst die Semikolon-getrennte CSV mit Dezimalkomma.
    /// Format: zutat;markt;artikel;preis;menge;einheit;packung;kategorie
    static func parse(data: Data) throws -> [CatalogEntry] {
        // Notfalls auch UTF-16-BOM tolerieren, sonst normales UTF-8.
        var text: String
        if data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF]) {
            text = String(data: data, encoding: .utf16) ?? ""
        } else {
            text = String(decoding: data, as: UTF8.self)
        }
        text = text.replacingOccurrences(of: "\u{FEFF}", with: "")
        guard !text.isEmpty else { throw CatalogError.notParsable }

        var entries: [CatalogEntry] = []
        let lines = text.split(whereSeparator: { $0 == "\n" || $0 == "\r\n" })
        for (index, line) in lines.enumerated() {
            let fields = line.split(separator: ";", omittingEmptySubsequences: false)
                .map { $0.trimmingCharacters(in: .whitespaces) }
            if index == 0 {
                // Kopfzeile ueberspringen ("zutat;markt;artikel;...").
                if fields.first?.lowercased() == "zutat" { continue }
            }
            guard fields.count >= 6 else { continue }
            let zutat = fields[0]
            guard !zutat.isEmpty else { continue }

            // Preis: Dezimalkomma -> Punkt (z.B. "2,92").
            let preisNorm = fields[3].replacingOccurrences(of: ",", with: ".")
            let preisValue = Double(preisNorm)
            let mengeNorm = fields[4].replacingOccurrences(of: ",", with: ".")
            var mengeValue = Double(mengeNorm)
            guard let preisValue, let mengeValue, mengeValue > 0 else { continue }

            // Auf Basiseinheit (g/ml/stk) skalieren, damit der Grundpreis stimmt.
            let einheitRaw = fields[5].lowercased().trimmingCharacters(in: .whitespaces)
            let mengeFaktor: Double
            switch einheitRaw {
            case "kg": mengeFaktor = 1000
            case "mg": mengeFaktor = 0.001
            case "l": mengeFaktor = 1000
            case "dl": mengeFaktor = 100
            case "cl": mengeFaktor = 10
            default: mengeFaktor = 1
            }
            mengeValue *= mengeFaktor

            entries.append(CatalogEntry(
                zutat: zutat,
                markt: fields.count > 1 ? fields[1] : "",
                artikel: fields.count > 2 ? fields[2] : "",
                preisCent: Int((preisValue * 100).rounded()),
                menge: mengeValue,
                einheit: normalizeUnit(fields[5])
            ))
        }
        return entries
    }

    /// Normalisiert Einheiten auf g / ml / stk (Grundrechenbereich der App).
    static func normalizeUnit(_ unit: String) -> String {
        let lower = unit.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        switch lower {
        case "kg":
            return "g"
        case "mg":
            return "g"
        case "l", "dl", "cl":
            return "ml"
        case "st", "stk", "st\u{fc}ck", "st\u{fc}ck(e)", "pieces", "pcs":
            return "stk"
        default:
            return lower
        }
    }

    func syncFromServer(baseURL: URL) async throws -> [CatalogEntry] {
        // TODO(sync): Implementierung folgt mit dem NAS-Backend.
        //
        // Geplanter Ablauf:
        // 1. GET baseURL/version --> aktuelle Katalog-Version pruefen
        // 2. Bei neuer Version: GET baseURL/catalog.csv laden und
        //    die gebuendelte Version ergaenzen/ersetzen.
        // 3. Rueckgabe: [CatalogEntry], danach erneutes `CatalogImporter.run(...)`.
        //
        // In dieser Version bewusst deaktiviert (siehe README).
        throw CatalogError.notParsable
    }
}

/// Importiert den Katalog einmalig in SwiftData. Mehrere CSV-Zeilen pro
/// Zutat werden dabei zusammengefuehrt: kleinster Grundpreis (EUR je
/// Basiseinheit) gewinnt.
enum CatalogImporter {

    static func importIfNeeded(context: ModelContext) {
        let service = LocalPriceCatalogService.shared
        do {
            let entries = try service.loadLocal()
            guard !entries.isEmpty else { return }

            let existing = try context.fetchCount(FetchDescriptor<CatalogPrice>())
            guard existing == 0 else { return }

            try importCatalog(entries: entries, context: context)
        } catch {
            // Katalog fehlt/unparsbar: App funktioniert trotzdem weiter,
            // Einkaufsliste zeigt dann keine Schaetzungen an.
            NSLog("Preiskatalog-Import \u{fc}bersprungen: \(error.localizedDescription)")
        }
    }

    /// Erzeugt aus den Roheintraegen pro Zutat genau einen `CatalogPrice`
    /// mit dem kleinsten Grundpreis.
    ///
    /// PREISKATALOG-REGEL: Nur VALIDIERTE Zeilen (markt leer/null) duerfen
    /// in Berechnungen einfliesst — RAW-Crawler-Zeilen mit markt ("Lidl",
    /// "Netto", ...) haben teils fehlerhafte Mengen/Grundpreise und werden
    /// bewusst nicht importiert (Anzeige waere nur mit explizitem
    /// Markt-Filter; existiert noch nicht).
    static func importCatalog(entries: [CatalogEntry], context: ModelContext) throws {
        // key: zutatKey + "|" + einheit --> bester Grundpreis (EUR je Basiseinheit)
        var best: [String: (entry: CatalogEntry, unitPrice: Double)] = [:]
        for entry in entries {
            guard entry.markt.isEmpty else { continue } // nur validierte Zeilen
            let key = entry.zutat.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
                + "\u{31}" + entry.einheit
            let unitPrice = Double(entry.preisCent) / 100.0 / entry.menge
            if let current = best[key] {
                if unitPrice < current.unitPrice {
                    best[key] = (entry, unitPrice)
                }
            } else {
                best[key] = (entry, unitPrice)
            }
        }

        for (_, candidate) in best.sorted(by: { $0.value.entry.zutat < $1.value.entry.zutat }) {
            let entry = candidate.entry
            // Kg-Angaben wurden zu g normalisiert; Menge entsprechend skalieren,
            // damit preisProBasis korrekt bleibt.
            let preis = Double(entry.preisCent) / 100.0
            let menge = entry.menge
            let model = CatalogPrice(
                zutat: entry.zutat,
                markt: entry.markt,
                artikel: entry.artikel,
                preis: preis,
                menge: menge,
                basisEinheit: entry.einheit
            )
            context.insert(model)
        }
        try context.save()
    }
}
