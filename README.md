![Symptomizer](docs/banner.png)

# Symptomizer

Ein schlankes Symptomtagebuch für das iPhone. Du brauchst etwa eine Minute am Tag, und nach ein paar Wochen
zeigt die App, ob deine Beschwerden mit Schlaf, Alkohol, Kaffee, Rauchen oder unregelmäßigem Essen zusammenhängen.
Das gilt am selben Tag und auch am Tag danach.

Alle Daten bleiben **nur auf dem iPhone**. Es gibt kein Konto, keine Cloud und kein Tracking.

## Funktionen

| Tab | Was er macht |
|---|---|
| **Heute** | Sechs Beschwerden in vier Stufen (gut · merklich · schlecht · sehr schlecht): Stimme, Blähbauch, Durchfall, Nacken- & Bauchspannung, innere Unruhe, Erschöpfung. Packungs-Zähler mit Uhrzeit, „Alkohol gestern?“ am Morgen, Schlaf und Schritte aus Apple Health, Kaffee, regelmäßige Mahlzeiten, Notiz. Nachtragen über das Datum oben rechts. |
| **Verlauf** | Diagramm pro Beschwerde (30 Tage / 90 Tage / alles) und eine Liste aller Tage zum Ansehen, Ändern und Löschen |
| **Muster** | Rauchen nach Uhrzeit (Zeit pro Packung, Tageszeiten). Ab 14 Tagen: Durchschnitt an Tagen *mit* vs. *ohne* Faktor, am selben Tag und am Folgetag |
| **Mehr** | Erinnerungen morgens (Alkohol, direkt beantwortbar) und abends, Apple Health, CSV-Export |
| **Widget** | Packungen zählen auf Home- und Sperrbildschirm, ohne die App zu öffnen. Dazu Kurzbefehle für Action-Taste und Siri |

## Bauen & installieren

Voraussetzungen: **Xcode 16 oder neuer**, iPhone mit **iOS 17 oder neuer**.

1. Repository klonen und `Symptomizer.xcodeproj` öffnen.
2. Targets **Symptomizer** und **SymptomizerWidget** → **Signing & Capabilities** → bei **Team** deine Apple-ID wählen.
   Beide brauchen die App Group `group.at.seltom73.symptomizer`, die App zusätzlich HealthKit.
   Ein kostenloser Account reicht. Falls der Bundle Identifier schon vergeben ist, ändere `at.seltom73.symptomizer` auf etwas Eigenes.
3. Auf dem iPhone den **Entwicklermodus** einschalten: *Einstellungen → Datenschutz & Sicherheit → Entwicklermodus*.
4. iPhone anschließen, oben als Ziel wählen und **▶ Run** drücken.
5. Beim ersten Start auf dem iPhone: *Einstellungen → Allgemein → VPN & Geräteverwaltung → Entwicklerprofil vertrauen*.

> **Kostenlose Apple-ID:** Die Signatur gilt 7 Tage. Danach die App einfach erneut aus Xcode starten.
> Die Einträge bleiben erhalten, solange die App nicht vom iPhone gelöscht wird. Zur Sicherheit ab und zu
> unter *Mehr → Daten exportieren* sichern.

## Technik

- SwiftUI, **SwiftData** (lokale Datenbank) und **Swift Charts**
- keine externen Abhängigkeiten
- Projektstruktur: Der Ordner `Symptomizer/` wird von Xcode automatisch synchronisiert. Neue `.swift`-Dateien
  einfach dort ablegen, ein manuelles Hinzufügen zum Projekt ist nicht nötig.

```
Symptomizer/
├── SymptomizerApp.swift   App-Einstieg & Tab-Leiste
├── Model.swift            Datenmodell, Beschwerden, Faktoren, Auswertung, CSV
├── EntryViews.swift       Tab „Heute“ und Eingabeformular
├── HistoryView.swift      Tab „Verlauf“ mit Diagramm
├── InsightsView.swift     Tab „Muster“
├── SettingsView.swift     Tab „Mehr“: Erinnerungen, Health, Export
├── Health.swift           Schlaf und Schritte aus Apple Health
└── Assets.xcassets        App-Icon (hell/dunkel/getönt), Akzentfarbe, Logo
Shared/                    Datenmodell, gemeinsame Datenbank, Packungs-Intents (App + Widget)
SymptomizerWidget/         Widget für den Packungs-Zähler
```

## Hinweis

Die Mustersuche zeigt Zusammenhänge, keine Ursachen. Sie hilft, die richtigen Fragen zu stellen,
zum Beispiel beim nächsten Arzttermin. Sie ersetzt keine ärztliche Beurteilung.
