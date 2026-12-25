import Foundation

/// Angebots-Champion (v1.4.0):wochenaktuelle Marktangebote aus dem
/// samstaeglichen Prospekt-Lauf (Repository `rezepte-ios`, Pfad
/// `SYNC/marktpreise.csv`).
///
/// Dateiformat (Semikolon-getrennt, Headerzeilen mit `#`):
///   # ha-rezepte prospekte-export <ts>
///   # MARKT lidl gueltig_bis 2026-12-26
///   # SECTION offerte
///   zutat;markt;artikel;preis;menge;einheit
///   # SECTION statisch
///   ...
///
/// - Zeilen in "offerte" laufen mit `gueltig_bis` ihres Markts ab.
/// - Zeilen in "statisch" sind Basispreise und gelten weiter, bis der
///   naechste Samstagslauf sie ueberschreibt.
///
/// Nur Zeilen der im Haushaltsprofil gewaehlten Maerkte fluessen in die
/// Champion-Berechnung ein.
enum AngeboteService {

    struct AngebotsZeile {
        var zutatKey: String       // kleingeschrieben
        var markt: String          // Profil-ID ("lidl", "rewe", ...)
        var artikel: String
        var preisCent: Int
        var menge: Double          // in basisEinheit
        var basisEinheit: String   // "g" | "ml" | "st"
    }

    static let rawURL = URL(string:
        "https://raw.githubusercontent.com/cmetka/rezepte-ios/main/SYNC/marktpreise.csv")!

    private static let throttle: TimeInterval = 6 * 60 * 60

    private static var cache: [String: [AngebotsZeile]] = [:]
    private static let lock = NSLock()

    // MARK: - Zugriff

    /// key = zutatKey (kleingeschrieben) -> alle Angebotszeilen dieser Zutat.
    /// Ließt die lokale Kopie (Application Support), sonst das Bundle-Asset.
    static func lade() -> [String: [AngebotsZeile]] {
        lock.lock(); defer { lock.unlock() }
        if !cache.isEmpty { return cache }
        guard let raw = rohText() else { return [:] }
        cache = parse(raw)
        return cache
    }

    /// Cache verwerfen (nach Refresh oder Import).
    static func invalide() {
        lock.lock(); defer { lock.unlock() }
        cache = [:]
    }

    /// Holt die aktuelle Samstags-Datei (Best Effort, 6-h-Throttle).
    /// Muss aus einem Hintergrund-Task heraus gerufen werden.
    @discardableResult
    static func aktualisiere(force: Bool = false) async -> Bool {
        let kopie = kopiePfad()
        let fm = FileManager.default
        if !force, let attr = try? fm.attributesOfItem(atPath: kopie.path),
           let modified = attr[.modificationDate] as? Date,
           Date().timeIntervalSince(modified) < throttle {
            return false
        }
        // Stamp, damit der Throttle auch ohne Erfolg greift (Rate begrenzen).
        try? Data().write(to: stampPfad())
        do {
            let (data, response) = try await URLSession.shared.data(from: rawURL)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200,
                  !data.isEmpty,
                  let text = String(data: data, encoding: .utf8),
                  text.contains("SECTION offerte") else { return false }
            if let alt = try? Data(contentsOf: kopie), alt == data { return true }
            try fm.createDirectory(at: kopie.deletingLastPathComponent(),
                                   withIntermediateDirectories: true)
            try data.write(to: kopie)
            invalide()
            return true
        } catch {
            return false
        }
    }

    // MARK: - Persistenz

    private static func verzeichnis() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory,
                                            in: .userDomainMask)[0]
        return base.appendingPathComponent("Angebote", isDirectory: true)
    }

    private static func kopiePfad() -> URL {
        verzeichnis().appendingPathComponent("marktpreise.csv")
    }

    private static func stampPfad() -> URL {
        verzeichnis().appendingPathComponent("letzter_versuch.stamp")
    }

    private static func rohText() -> String? {
        if let data = try? Data(contentsOf: kopiePfad()), !data.isEmpty,
           let text = String(data: data, encoding: .utf8) {
            return text
        }
        guard let url = Bundle.main.url(forResource: "marktpreise",
                                        withExtension: "csv") else { return nil }
        guard let data = try? Data(contentsOf: url),
              let text = String(data: data, encoding: .utf8) else { return nil }
        return text
    }

    // MARK: - Parsing

    /// Parst den CSV-Text; abgelaufene Prospektzeilen fallen heraus.
    static func parse(_ raw: String) -> [String: [AngebotsZeile]] {
        var section = "offerte"
        var laeuftAb: [String: Date] = [:]
        var zeilen: [AngebotsZeile] = []
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.timeZone = TimeZone(secondsFromGMT: 0)

        let marktRegex = try? NSRegularExpression(
            pattern: #"^MARKT\s+(\S+)\s+gueltig_bis\s+(\d{4}-\d{2}-\d{2})$"#,
            options: [.caseInsensitive])

        for roh in raw.split(whereSeparator: { $0 == "\n" || $0 == "\r" }) {
            let line = roh.trimmingCharacters(in: .whitespaces)
            if line.isEmpty { continue }
            if line.hasPrefix("#") {
                let tl = line.dropFirst().trimmingCharacters(in: .whitespaces)
                if tl.lowercased().hasPrefix("section") {
                    section = tl.dropFirst("section".count)
                        .trimmingCharacters(in: .whitespaces).lowercased()
                    continue
                }
                if let rx = marktRegex, let m = rx.firstMatch(
                    in: tl, range: NSRange(tl.startIndex..., in: tl)),
                   let range = Range(m.range(at: 2), in: tl),
                   let datum = formatter.date(from: String(tl[range])) {
                    let marktRange = Range(m.range(at: 1), in: tl)!
                    laeuftAb[String(tl[marktRange]).lowercased()] = datum
                }
                continue
            }
            if line.lowercased().hasPrefix("zutat;") { continue }
            let f = line.split(separator: ";", omittingEmptySubsequences: false)
                .map { $0.trimmingCharacters(in: .whitespaces) }
            guard f.count >= 6 else { continue }
            let zutat = f[0].lowercased()
            let markt = f[1].lowercased()
            guard !zutat.isEmpty, !markt.isEmpty else { continue }
            let preis = zahl(f[3]), menge = zahl(f[4])
            guard let p = preis, let m = menge, p > 0, m > 0 else { continue }
            let einheit: String
            switch f[5].lowercased() {
            case "g": einheit = "g"
            case "ml": einheit = "ml"
            case "st", "stück": einheit = "st"
            default: continue
            }
            if section == "offerte", let ablauf = laeuftAb[markt], ablauf < Date() {
                continue // Prospekt dieser Filiale ist abgelaufen
            }
            zeilen.append(AngebotsZeile(zutatKey: zutat, markt: markt,
                                        artikel: f[2],
                                        preisCent: Int((p * 100).rounded()),
                                        menge: m, basisEinheit: einheit))
        }
        var gruppiert: [String: [AngebotsZeile]] = [:]
        for z in zeilen { gruppiert[z.zutatKey, default: []].append(z) }
        return gruppiert
    }

    private static func zahl(_ s: String) -> Double? {
        Double(s.replacingOccurrences(of: ",", with: "."))
    }

    // MARK: - Champion

    /// Billigste Zeile einer Zutat, beschraenkt auf die gewaehlten Maerkte.
    static func besteZeile(key: String, maerkte: Set<String>)
        -> AngebotsZeile? {
        let wahl = Set(maerkte.map { $0.lowercased() })
        guard !wahl.isEmpty,
              let kandidaten = lade()[key.lowercased()] else { return nil }
        var best: AngebotsZeile?
        for z in kandidaten where wahl.contains(z.markt) {
            if best == nil || z.preisCent < best!.preisCent { best = z }
        }
        return best
    }
}
