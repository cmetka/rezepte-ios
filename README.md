# Rezepte

„Rezepte“ ist eine eigenständige Offline-iOS-App (SwiftUI + SwiftData, iOS 17) mit
Wochenplan, Rezeptverwaltung und automatischer Einkaufsliste. Kein Networking,
kein Login, keine externen Pakete.

## Features

- **Plan**: Woche Mo–So mit je drei Slots (Frühstück/Mittag/Abend). Leere Slots
  zeigen „+ Rezept hinzufügen“. Antippen öffnet die Rezeptauswahl (Sheet mit Suche),
  langer Druck entfernt einen Eintrag (zusätzlich Wischen zum Entfernen).
- **Rezepte**: Vollständige Rezeptliste mit Suche (Titel + Zutaten), Detailansicht
  mit Zutatenliste (Menge/Einheit/Name) und mehrzeiligem Zubereitungstext,
  Bearbeiten/Löschen sowie Formular für neue Rezepte mit dynamischen Zutatenzeilen.
- **Einkauf**: Aggregiert alle Zutaten der aktuell geplanten Woche. Gleichnamige
  Zutaten (Einheit+Name, case-insensitive) werden zusammengefasst; g/kg bzw.
  ml/cl/dl/l werden aufaddiert und ab 1000 als kg/l angezeigt. Abhakbare Zeilen
  (Checkmark) — Zustand nur im Speicher, zurücksetzen per Button „Liste neu“.
- **Preiskatalog (V1)**: Gebündelte CSV `Prices/catalog.csv` (Quelle:
  persönliche Preisliste, Netto/Lidl/Markt-blank) wird beim ersten Start in
  SwiftData (`CatalogPrice`) importiert — pro Zutat gewinnt der kleinste
  Grundpreis (EUR je Basiseinheit g/ml/stk). Jede Einkaufszeile zeigt die
  geschätzte Preisangabe, unten steht die Summe „Geschätzt: 12,34 €“
  (de_DE/EUR-Formatierung). Zeile antippen öffnet ein Sheet: dort lässt sich
  ein manueller Preis (Dezimalkomma) setzen (`PriceOverride`, case-insensitiver
  Zutatenschlüssel) oder per „Katalogwert wiederherstellen“ widerrufen.
- Beim ersten Start werden 6 Beispielrezepte angelegt (u. a. Spaghetti Carbonara,
  Kartoffelsuppe, Chili sin Carne).
- **Onboarding-Assistent (V1.1)**: 5 Schritte (Markt › Budget › Küche › Wie du
  isst › Vorlieben) mit Segmentleiste, Serif-Headlines und Dashboard-Design.
  Er erscheint nach dem Seed beim ersten Start und lässt sich jederzeit über
  das Zahnrad in der Navigationsleiste erneut öffnen.
- **Dashboard-Theme (V1.1)**: Akzent #ff7a3d (Pills/Buttons/Hero), dunkle
  Hero-Kacheln #24213a mit Creme-Schrift #f6f1ea, helle Karten (#fff) auf
  Fläche #faf8f5, Radien 16/24, Pills voll gerundet, Serif-Headlines mit
  kursivem Akzent.
- **Profil-Wirkung (V1.1)**: Rezepte tragen optionale Merkmale (Dauer in Min.,
  kcal pro Portion, frei vergerbare Tags). Passt ein Merkmal zum Profil,
  zeigen Plan-Auswahl und Rezeptdetail Badge-Pills (⚡ ≤ 30 Min, 🪶 ≤ 600 kcal,
  🥩 protein-/fleischlastig …). Rezeptliste und Plan-Auswahl blenden Rezepte
  aus, die eine „Nie-auf-den-Teller“-Kategorie treffen (🐞→⚠️ kleines
  Warnbanner nennt die Anzahl). Der Einkaufs-Fuß zeigt „von X € – Geschätzt:
  Y,ZZ €“ mit Fortschrittsbalken gegen das Wochenbudget und markiert die im
  Assistenten gewählten Märkte (noch reine Markierung).
- **Rezeptgenerator (V1.2.0)**: Vollständig offline laufender, deterministischer Generator —
  großer oranger Button **„✨ Woche generieren“** über dem Plan. Er komponiert aus
  13 Archetypen (Pasta, Auflauf, Bowl, Suppe, Pfanne, Ofen, Curry, warmer Salat,
  Heißluftfritteuse, Schnellkochtopf, Grill, Mikrowelle, Küchenmaschinen-Teig) und
  Slot-Bausteinen (Protein, 2 × Gemüse, Sättigungsbeilage, Fett, Würzung) komplette
  Gerichte mit Name, Zutaten + Mengen, Schritten, Dauer, kcal- und Preisschätzung.
  Zutaten kommen **ausschließlich** aus dem importierten Preiskatalog. Regeln analog
  `vorschlaege.regeln()`: Geräte-Superset (Sondergeräte nur, wenn im Profil
  freigegeben), Ernährungsform strikt (vegan/vegetarisch/pescetarisch/flexitarisch),
  „Nie auf den Teller“ strikt (auch versteckt in Soßen/Brühe/Fertigprodukten),
  Kochzeit-Cap, kcal-Ziel ≈ kcalTag × 0,35 je Hauptmahlzeit (±10 %), Kinder rechnen
  als kleinere Portionen, Keto halbiert die Beilage und verdoppelt das Protein.
  Budget: nach der Erstkomposition wird die Kostensumme geprüft — darüber hinaus
  werden teurere Proteine durch günstigere ersetzt bzw. Mengen verschoben;
  unauflösbar → sauberer Hinweis. Abwechslung: keine Hauptzutat doppelt pro Woche,
  bereits geplante Gerichte/Kombinationen werden gemieden. Random ist über
  Seed = Wochentag + Profil-Hash deterministisch, lange auf einen Planeintrag
  tippen → „✨ Alternative generieren“ füllt nur diesen Slot neu (Iteration erhöht
  den Seed). Beim Generieren läuft eine kurze Fortune-Dive-Animation (1 s); alle
  erzeugten Rezepte landen in der Bibliothek mit Tag `generiert` + Archetyp +
  Merkmalen. Im Rezepte-Tab blendet die Ansicht „✨ Nur generierte“ auf die
  Generator-Treffer.
- **Eigenes App-Icon (V1.2.0)**: Die App erhält ihr eigenes Icon (1024 × 1024,
  Asset-Katalog `Assets.xcassets/AppIcon.appiconset`, universelles Single-Size-Icon,
  kompiliert via `ASSETCATALOG_COMPILER_APPICON_NAME = AppIcon`).

## Changelog: Anmeldung & Cloud-Sync (Supabase) — V1.3.0

- **Anmeldung vor dem ersten Start**: Die App zeigt nun einen Login-Screen
  (auch später im Zahnrad erreichbar) mit drei Wegen: *Anmelden*,
  *Registrieren* (mit „Bitte bestätige die E-Mail“-Hinweis, bis die Supabase-
  Bestätigungsmail geklickt ist) und *Ohne Konto (Gast)* — der Gastmodus ist
  exakt das frühere Offline-Verhalten, es fließt kein einziger Supabase-Aufruf.
- **Session-Persistenz**: Übernimmt das supabase-swift-SDK (Keychain,
  asymmetrische Tokens) — ein einmal angemeldetes Gerät bleibt angemeldet.
  Passwort-Reset per Mail ist in „Konto & Sync“ integriert.
- **Cloud-Sync (nur angemeldet)**: Profil, Rezepte, Plan und Preis-Overrides
  synchronisieren mit dem Supabase-Projekt. Pull beim App-Start und direkt
  nach dem Login, Push debounced nach jeder lokalen Änderung sowie beim
  Wechsel in den Hintergrund. Schema-Upgrade: Plan-Einträge gehören immer zu
  einer Montagswoche (`week_start`), Slots mehrfach pro Woche trennscharf.
- **Konflikt-Ordnung**: Vor jedem Upload werden die Server-Stempel der
  betroffenen Zeilen geholt und mit der Baseline des letzten Syncs
  verglichen. Nur unveränderte Serverzeilen werden geschrieben; bei
  parallelen Änderungen von einem zweiten Gerät entsteht ein
  „Sync-Konflikt“-Badge im Zahnrad statt eines blinden Überschreibens.
  `updated_at` setzt stets der Datenbank-Trigger — die App schickt ihn nie.
- **Soft-Delete & Revive**: Löschungen werden als `deleted_at` synchronisiert,
  Pull zieht gelöschte Zeilen lokal endgültig raus; eine neu belegte
  Plan-Zelle oder ein neu gesetzter Override belebt die betreffende
  Serverzeile per Upsert (`deleted_at = null` auf dem Unique-Index) wieder.
- **Haushalt**: Ein Haushalt wird per reinem INSERT in `households` angelegt —
  der Datenbank-Trigger macht den Ersteller automatisch Owner. Der Owner sieht
  in „Konto & Sync“ die Mitgliederliste und kann bestehende Konten per
  RPC `add_household_member` hinzufügen („Konto nicht gefunden“ und
  Rechte-Fehler werden verständlich gemeldet).
- **Offline/Ausfall-Verhalten**: Bei Netzwerkproblemen arbeitet die App
  stillschweigend lokal weiter und zeigt stattdessen den
  `-sync-strategie-hinweis` im Zahnrad; nach erneutem Speichern/Start wird
  nachgesendet.
- **Preiskatalog bleibt global lesbar**: Die Tabelle `price_catalog` wird von
  der App nur gelesen (Reader vorbereitet, Beschreibung durch die App ist und
  bleibt ausgeschlossen). Berechnungen — Kostenschätzung, Budget-Optimierung,
  Generatoren, „günstigster Preis“ — verwenden ausschließlich validierte
  Zeilen mit leerem/null `markt`; die 1517 RAW-Crawler-Zeilen („Lidl“,
  „Netto“, …, teils fehlerhafte Mengen wie „Frische Hefe 3000 ml“) fließen
  nirgendwo ein und würden nur hinter einem künftigen expliziten
  Markt-Filter erscheinen.

## Technisches

- Bundle-ID: `de.cmetka.rezepte`, Version 1.3.0 (Build 4)
- iOS Deployment Target: 17.0, iPhone, Portrait only
- SwiftData-Modelle: `Recipe` (Codable-`Ingredient`-Array, Schritte als Text,
  seit 1.1 optional `dauerMin`/`kcal`/`tags`),
  `PlanEntry` (wochentag 0–6, slot 0–2, Beziehung zu `Recipe`),
  `CatalogPrice` (Preiskatalog je Zutat inkl. Grundpreis),
  `PriceOverride` (manuelle Preise, Schlüssel = Zutat case-insensitive) und
  `HouseholdsProfile` (einzelne Zeile: Märkte, Budget, Personen, Geräte,
  Ziel, kcal-Ziel, Ernährungsform, Gemiedenes, Schwerpunkte, Kochzeiten)
- Info.plist (UIApplicationSceneManifest, Portrait) wird von **xcodegen**
  generiert — das Xcode-Projekt selbst liegt nicht im Repo.

## Geplante Architektur: Preiskatalog-Sync (Backend)

In dieser Version läuft die App **komplett offline**. Für kommende Releases
ist folgende Erweiterung vorbereitet (der Code-Seam dafür existiert bereits
als Protokoll `PriceCatalogService` in `Sources/PriceCatalogService.swift`):

1. **REST-API auf dem eigenen NAS (Docker)** stellt eine versionierte
   Preiskatalog-Datei bereit (z. B. `GET /version` + `GET /catalog.csv`).
2. Die App prüft beim Start die Version und pulled den Katalog nur bei Änderung;
   danach importiert derselbe `CatalogImporter` die Einträge nach SwiftData.
3. **Register/Login folgt mit einer Bezahlversion (StoreKit 2)**: Das Konto
   sichert dann u. a. manuelle Preis-Overrides geräteübergreifend.

Aktiviert wird der Weg über `LocalPriceCatalogService.syncFromServer(baseURL:)`
(`TODO(sync)`-Stub). In V1 gibt es bewusst **keinen Netzcode** — die App bleibt
sofort offline-fähig.

## Selbst bauen

```bash
brew install xcodegen
xcodegen generate
open Rezepte.xcodeproj
```

oder headless:

```bash
xcodegen generate
xcodebuild -project Rezepte.xcodeproj -scheme Rezepte -configuration Release \
  -destination 'generic/platform=iOS' -sdk iphoneos CODE_SIGNING_ALLOWED=NO \
  -derivedDataPath ./dd build
```

## CI (GitHub Actions)

`.github/workflows/build.yml` läuft auf `macos-14` (Push auf `main` +
manuell), generiert das Projekt mit xcodegen, baut mit `xcodebuild` gegen
`generic/platform=iOS` (Release) und paketiert ein **signierungsloses** IPA:
`Rezepte-1.2.0-unsigned.ipa`. Das IPA ist als Actions-Artifact abgelegt.

## Installation per SideStore

Das IPA ist **nicht signiert** (`CODE_SIGNING_ALLOWED=NO`):

1. Artifact `Rezepte-1.2.0-unsigned.ipa` herunterladen.
2. IPA am Gerät (oder per AltServer/SideStore auf dem Mac) mit der eigenen
   Apple-ID neu signieren und installieren — SideStore resigniert die App
   direkt auf dem iPhone (Free Developer Account reicht, 7-Tage-Signatur).
3. Erststart: iOS-Meldung „Nicht vertrauenswürdiger Entwickler“ unter
   Einstellungen › Allgemein › VPN & Geräteverwaltung der Apple-ID vertrauen.
