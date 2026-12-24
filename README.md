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

## Technisches

- Bundle-ID: `de.cmetka.rezepte`, Version 1.0.0
- iOS Deployment Target: 17.0, iPhone, Portrait only
- SwiftData-Modelle: `Recipe` (Codable-`Ingredient`-Array, Schritte als Text),
  `PlanEntry` (wochentag 0–6, slot 0–2, Beziehung zu `Recipe`),
  `CatalogPrice` (Preiskatalog je Zutat inkl. Grundpreis) und
  `PriceOverride` (manuelle Preise, Schlüssel = Zutat case-insensitive)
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
`Rezepte-1.0.0-unsigned.ipa`. Das IPA ist als Actions-Artifact abgelegt.

## Installation per SideStore

Das IPA ist **nicht signiert** (`CODE_SIGNING_ALLOWED=NO`):

1. Artifact `Rezepte-1.0.0-unsigned.ipa` herunterladen.
2. IPA am Gerät (oder per AltServer/SideStore auf dem Mac) mit der eigenen
   Apple-ID neu signieren und installieren — SideStore resigniert die App
   direkt auf dem iPhone (Free Developer Account reicht, 7-Tage-Signatur).
3. Erststart: iOS-Meldung „Nicht vertrauenswürdiger Entwickler“ unter
   Einstellungen › Allgemein › VPN & Geräteverwaltung der Apple-ID vertrauen.
