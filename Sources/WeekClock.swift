import Foundation

/// Wochenuhr (Schema-Upgrade): Plan-Eintraege gehoeren immer zur Montagswoche
/// des heutigen Datums (`week_start`, ISO "yyyy-MM-dd", Pflichtfeld serverseitig).
enum WeekClock {
    /// ISO-Formatter fuer "yyyy-MM-dd" (POSIX, UTC-neutral via lokalem Kalender).
    private static let dayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    /// Montagsdatum der Kalenderwoche, die heute enthaelt (ISO-Woche:
    /// Montag = Wochenstart). Faellt hart auf "heute minus Wochentag" zurueck.
    static func currentMonday(reference: Date = Date(), calendar: Calendar = .current) -> Date {
        let weekday = calendar.component(.weekday, from: reference)
        let daysSinceMonday = (weekday + 5) % 7 // Mon=1 -> 0, Di=2 -> 1 ... So=7 -> 6
        return calendar.date(byAdding: .day, value: -daysSinceMonday,
                             to: calendar.startOfDay(for: reference)) ?? reference
    }

    /// "yyyy-MM-dd" der aktuellen Montagswoche.
    static func currentMondayISO(reference: Date = Date()) -> String {
        dayFormatter.string(from: currentMonday(reference: reference))
    }

    /// Vergleichsstempel (ISO-String) fuer Konflikt-Ordnung; nil-sortiert klein.
    static func isNewer(_ candidate: String?, than baseline: String?) -> Bool {
        switch (candidate, baseline) {
        case let (c?, b?): return c > b
        case (?_, nil): return true
        default: return false
        }
    }
}
