import Foundation
import SwiftData
import SwiftUI

// DayEntry, Level, AlcoholLevel und SharedStore liegen in Shared/DayEntry.swift.

// MARK: - Umstieg auf Wort-Stufen

enum Migration {
    /// Rechnet alte Einträge (0–10, Alkohol als Anzahl) einmalig auf die neuen Stufen um.
    @MainActor
    static func run(in context: ModelContext) {
        guard let all = try? context.fetch(FetchDescriptor<DayEntry>()) else { return }
        var changed = false
        for e in all where e.scaleVersion == nil || e.scaleVersion == 1 {
            for s in Symptom.allCases {
                e[keyPath: s.keyPath] = Level.from(oldScale: e[keyPath: s.keyPath]).rawValue
            }
            e.alcoholLevel = AlcoholLevel.from(count: e.alcohol).rawValue
            e.symptomsRecorded = true
            e.sleepState = SleepState.manual.rawValue
            e.scaleVersion = 2
            changed = true
        }
        if changed { try? context.save() }
    }
}

// MARK: - Entwurf, der im Formular bearbeitet wird

struct EntryDraft: Equatable {
    var voice = 0
    var bloating = 0
    var diarrhea = 0
    var tension = 0
    var restlessness = 0
    var exhaustion = 0
    var sleepHours: Double? = nil
    var sleepFromHealth = false
    var alcoholLevel: Int? = nil
    var coffee = 0
    var regularMeals = true
    var note = ""

    init() {}

    init(entry: DayEntry?) {
        guard let e = entry else { return }
        voice = e.voice
        bloating = e.bloating
        diarrhea = e.diarrhea
        tension = e.tension
        restlessness = e.restlessness
        exhaustion = e.exhaustion
        sleepHours = e.sleepValue
        sleepFromHealth = e.sleep == .health
        alcoholLevel = e.alcoholLevel
        coffee = e.coffee
        regularMeals = e.regularMeals
        note = e.note
    }

    func apply(to e: DayEntry) {
        e.voice = voice
        e.bloating = bloating
        e.diarrhea = diarrhea
        e.tension = tension
        e.restlessness = restlessness
        e.exhaustion = exhaustion
        if let sleepHours {
            e.sleepHours = sleepHours
            e.sleepState = (sleepFromHealth ? SleepState.health : SleepState.manual).rawValue
        } else {
            e.sleepState = SleepState.unknown.rawValue
        }
        e.alcoholLevel = alcoholLevel
        e.coffee = coffee
        e.regularMeals = regularMeals
        e.note = note.trimmingCharacters(in: .whitespacesAndNewlines)
        e.symptomsRecorded = true
        e.scaleVersion = 2
    }
}

// MARK: - Beschwerden

enum Symptom: String, CaseIterable, Identifiable {
    case voice, bloating, diarrhea, tension, restlessness, exhaustion

    var id: String { rawValue }

    var title: String {
        switch self {
        case .voice: "Stimme"
        case .bloating: "Blähbauch"
        case .diarrhea: "Durchfall"
        case .tension: "Nacken- & Bauchspannung"
        case .restlessness: "Innere Unruhe"
        case .exhaustion: "Erschöpfung"
        }
    }

    var shortTitle: String {
        switch self {
        case .voice: "Stimme"
        case .bloating: "Bauch"
        case .diarrhea: "Durchfall"
        case .tension: "Spannung"
        case .restlessness: "Unruhe"
        case .exhaustion: "Müde"
        }
    }

    var icon: String {
        switch self {
        case .voice: "waveform"
        case .bloating: "wind"
        case .diarrhea: "drop.fill"
        case .tension: "figure.mind.and.body"
        case .restlessness: "waveform.path.ecg"
        case .exhaustion: "battery.25"
        }
    }

    var keyPath: ReferenceWritableKeyPath<DayEntry, Int> {
        switch self {
        case .voice: \.voice
        case .bloating: \.bloating
        case .diarrhea: \.diarrhea
        case .tension: \.tension
        case .restlessness: \.restlessness
        case .exhaustion: \.exhaustion
        }
    }

    var draftKeyPath: WritableKeyPath<EntryDraft, Int> {
        switch self {
        case .voice: \.voice
        case .bloating: \.bloating
        case .diarrhea: \.diarrhea
        case .tension: \.tension
        case .restlessness: \.restlessness
        case .exhaustion: \.exhaustion
        }
    }
}

// MARK: - Einflussfaktoren für die Mustersuche

/// Kennzahlen über alle Tage, die einzelne Faktoren brauchen.
struct FactorContext {
    let smokingMedian: Double?
    let stepsLowerThird: Int?

    init(_ entries: [DayEntry]) {
        smokingMedian = Analysis.median(entries.compactMap(\.smokingPacks))
        let steps = entries.compactMap(\.steps).sorted()
        stepsLowerThird = steps.count >= 6 ? steps[steps.count / 3] : nil
    }
}

enum Factor: String, CaseIterable, Identifiable {
    case alcohol, alcoholMuch, shortSleep, lowSteps, coffee, smoking, irregularMeals

    var id: String { rawValue }

    var title: String {
        switch self {
        case .alcohol: "Alkohol getrunken"
        case .alcoholMuch: "3 oder mehr Getränke"
        case .shortSleep: "Weniger als 6 h geschlafen"
        case .lowSteps: "Weniger bewegt als üblich"
        case .coffee: "Mehr als 2 Kaffee"
        case .smoking: "Mehr geraucht als üblich"
        case .irregularMeals: "Unregelmäßig gegessen"
        }
    }

    var icon: String {
        switch self {
        case .alcohol: "wineglass"
        case .alcoholMuch: "wineglass.fill"
        case .shortSleep: "bed.double.fill"
        case .lowSteps: "figure.walk"
        case .coffee: "cup.and.saucer.fill"
        case .smoking: "smoke"
        case .irregularMeals: "fork.knife"
        }
    }

    /// Hinweis, welche Zeile bei diesem Faktor mehr aussagt.
    var hint: String? {
        switch self {
        case .alcohol, .alcoholMuch: "Vor allem „am Tag danach“ ansehen."
        case .lowSteps: "An schlechten Tagen bewegt man sich ohnehin weniger. Aussagekräftiger ist „am Tag danach“."
        default: nil
        }
    }

    /// nil = für diesen Tag unbekannt, der Tag zählt dann nicht mit.
    func applies(to e: DayEntry, _ ctx: FactorContext) -> Bool? {
        switch self {
        case .alcohol:
            return e.alcoholValue.map { $0 != AlcoholLevel.none }
        case .alcoholMuch:
            return e.alcoholValue.map { $0.rawValue >= AlcoholLevel.several.rawValue }
        case .shortSleep:
            return e.sleepValue.map { $0 < 6 }
        case .lowSteps:
            guard let s = e.steps, let limit = ctx.stepsLowerThird else { return nil }
            return s <= limit
        case .coffee:
            return e.hasSymptoms ? e.coffee > 2 : nil
        case .smoking:
            guard let p = e.smokingPacks, let m = ctx.smokingMedian else { return nil }
            return p > m
        case .irregularMeals:
            return e.hasSymptoms ? !e.regularMeals : nil
        }
    }
}

// MARK: - Auswertung

struct Comparison {
    let withValues: [Int]
    let withoutValues: [Int]

    var withMean: Double? { Self.mean(withValues) }
    var withoutMean: Double? { Self.mean(withoutValues) }

    /// Nur aussagekräftig, wenn es auf beiden Seiten genug Tage gibt.
    var isMeaningful: Bool { withValues.count >= 3 && withoutValues.count >= 3 }

    var difference: Double? {
        guard isMeaningful, let a = withMean, let b = withoutMean else { return nil }
        return a - b
    }

    private static func mean(_ v: [Int]) -> Double? {
        v.isEmpty ? nil : Double(v.reduce(0, +)) / Double(v.count)
    }
}

/// Wie schnell eine Packung aufgebraucht wird, aus den erfassten Uhrzeiten.
struct SmokingPace {
    /// Stunden zwischen zwei angebrochenen Packungen am selben Tag (über alle Tage gemittelt).
    let hoursPerPack: Double?
    /// Anzahl Abstände, aus denen gerechnet wurde.
    let intervals: Int
    /// Packungen je Tageszeit.
    let byDaytime: [(name: String, count: Int)]
    /// Durchschnittliche Uhrzeit der ersten Packung (Minuten nach Mitternacht).
    let firstPackMinutes: Int?
    /// Tage mit erfassten Uhrzeiten.
    let days: Int

    /// Grobe Schätzung bei 20 Zigaretten pro Packung.
    var cigarettesPerHour: Double? { hoursPerPack.map { 20 / $0 } }

    static let blocks: [(String, ClosedRange<Int>)] = [
        ("Nacht 0–5", 0...4), ("Morgen 5–11", 5...10), ("Mittag 11–14", 11...13),
        ("Nachmittag 14–18", 14...17), ("Abend 18–24", 18...23)
    ]

    init(_ entries: [DayEntry]) {
        let cal = Calendar.current
        var totalHours = 0.0
        var count = 0
        var blockCounts = Array(repeating: 0, count: Self.blocks.count)
        var firsts: [Int] = []

        for e in entries {
            let times = (e.packTimes ?? []).sorted()
            guard let first = times.first, let last = times.last else { continue }
            if times.count >= 2 {
                totalHours += last.timeIntervalSince(first) / 3600
                count += times.count - 1
            }
            let c = cal.dateComponents([.hour, .minute], from: first)
            firsts.append((c.hour ?? 0) * 60 + (c.minute ?? 0))
            for t in times {
                let h = cal.component(.hour, from: t)
                if let i = Self.blocks.firstIndex(where: { $0.1.contains(h) }) { blockCounts[i] += 1 }
            }
        }
        hoursPerPack = count > 0 && totalHours > 0 ? totalHours / Double(count) : nil
        intervals = count
        byDaytime = zip(Self.blocks.map(\.0), blockCounts).map { (name: $0, count: $1) }
        firstPackMinutes = firsts.isEmpty ? nil : firsts.reduce(0, +) / firsts.count
        days = firsts.count
    }
}

enum Analysis {
    /// Vergleicht die Beschwerde-Stufe an Tagen mit und ohne Faktor.
    /// lagDays = 0: am selben Tag, lagDays = 1: am Tag danach.
    static func compare(_ entries: [DayEntry], symptom: Symptom, factor: Factor, lagDays: Int) -> Comparison {
        let ctx = FactorContext(entries)
        return compare(entries, symptom: symptom, lagDays: lagDays) { factor.applies(to: $0, ctx) }
    }

    /// Allgemeine Form: `condition` sagt für einen Tag, ob der Faktor zutrifft (nil = unbekannt).
    static func compare(_ entries: [DayEntry], symptom: Symptom, lagDays: Int,
                        condition: (DayEntry) -> Bool?) -> Comparison {
        let cal = Calendar.current
        var byDay: [Date: DayEntry] = [:]
        for e in entries { byDay[cal.startOfDay(for: e.day)] = e }

        var with: [Int] = []
        var without: [Int] = []

        for e in entries {
            guard let applies = condition(e),
                  let target = cal.date(byAdding: .day, value: lagDays, to: e.day),
                  let t = byDay[cal.startOfDay(for: target)], t.hasSymptoms else { continue }
            let value = t[keyPath: symptom.keyPath]
            if applies { with.append(value) } else { without.append(value) }
        }
        return Comparison(withValues: with, withoutValues: without)
    }

    static func median(_ values: [Double]) -> Double? {
        let sorted = values.sorted()
        guard !sorted.isEmpty else { return nil }
        let mid = sorted.count / 2
        return sorted.count % 2 == 0 ? (sorted[mid - 1] + sorted[mid]) / 2 : sorted[mid]
    }

    static func csv(_ entries: [DayEntry], habits: [Habit] = []) -> String {
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.dateFormat = "yyyy-MM-dd"
        let tf = DateFormatter()
        tf.locale = Locale(identifier: "en_US_POSIX")
        tf.dateFormat = "HH:mm"

        func dec(_ x: Double) -> String { String(format: "%.1f", x).replacingOccurrences(of: ".", with: ",") }

        var lines = ["Datum;Beschwerden_erfasst;Stimme;Blähbauch;Durchfall;Spannung;Unruhe;Erschöpfung;Schlaf_h;Schlaf_Quelle;Schritte;Alkohol;Packungen;Packung_Uhrzeiten;Zigaretten_alt;Kaffee;Regelmäßig_gegessen"]
        let header = lines[0] + habits.map { ";Gewohnheit_" + $0.name.replacingOccurrences(of: ";", with: ",") }.joined() + ";Notiz"
        lines = [header]
        for e in entries.sorted(by: { $0.day < $1.day }) {
            let note = "\"" + e.note
                .replacingOccurrences(of: "\"", with: "\"\"")
                .replacingOccurrences(of: "\n", with: " ") + "\""
            let symptoms = Symptom.allCases.map { e.hasSymptoms ? "\(e[keyPath: $0.keyPath])" : "" }
            let sleepSource: String
            switch e.sleep {
            case .unknown: sleepSource = ""
            case .manual: sleepSource = "Hand"
            case .health: sleepSource = "Health"
            }
            let times = (e.packTimes ?? []).sorted().map { tf.string(from: $0) }.joined(separator: " ")
            var fields = [df.string(from: e.day), e.hasSymptoms ? "ja" : "nein"]
            fields += symptoms
            fields += [
                e.sleepValue.map(dec) ?? "", sleepSource,
                e.steps.map { "\($0)" } ?? "",
                e.alcoholValue?.label ?? "",
                e.packs.map { "\($0)" } ?? "",
                times,
                e.packs == nil && e.cigarettes > 0 ? "\(e.cigarettes)" : "",
                "\(e.coffee)",
                e.regularMeals ? "ja" : "nein"
            ]
            fields += habits.map { h in h.state(e).map { $0 ? "ja" : "nein" } ?? "" }
            fields.append(note)
            lines.append(fields.joined(separator: ";"))
        }
        return lines.joined(separator: "\n")
    }
}

// MARK: - Farben

extension Color {
    /// Grün (gut) über Gelb und Orange bis Rot (sehr schlecht).
    static func level(_ value: Double) -> Color {
        let t = min(max(value, 0), 3) / 3
        return Color(hue: 0.33 * (1 - t), saturation: 0.7, brightness: 0.85)
    }

    static func level(_ value: Int) -> Color { level(Double(value)) }
}
