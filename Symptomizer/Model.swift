import Foundation
import SwiftData
import SwiftUI

// MARK: - Gespeicherter Tageseintrag

@Model
final class DayEntry {
    @Attribute(.unique) var day: Date

    // Beschwerden: 0 = keine, 10 = sehr stark
    var voice: Int
    var bloating: Int
    var diarrhea: Int
    var tension: Int
    var restlessness: Int
    var exhaustion: Int

    // Einflussfaktoren
    var sleepHours: Double
    var alcohol: Int
    var cigarettes: Int
    var coffee: Int
    var regularMeals: Bool
    var note: String

    init(day: Date) {
        self.day = Calendar.current.startOfDay(for: day)
        self.voice = 0
        self.bloating = 0
        self.diarrhea = 0
        self.tension = 0
        self.restlessness = 0
        self.exhaustion = 0
        self.sleepHours = 7
        self.alcohol = 0
        self.cigarettes = 0
        self.coffee = 0
        self.regularMeals = true
        self.note = ""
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
    var sleepHours = 7.0
    var alcohol = 0
    var cigarettes = 0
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
        sleepHours = e.sleepHours
        alcohol = e.alcohol
        cigarettes = e.cigarettes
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
        e.sleepHours = sleepHours
        e.alcohol = alcohol
        e.cigarettes = cigarettes
        e.coffee = coffee
        e.regularMeals = regularMeals
        e.note = note.trimmingCharacters(in: .whitespacesAndNewlines)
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

enum Factor: String, CaseIterable, Identifiable {
    case alcohol, shortSleep, coffee, cigarettes, irregularMeals

    var id: String { rawValue }

    var title: String {
        switch self {
        case .alcohol: "Alkohol getrunken"
        case .shortSleep: "Weniger als 6 h geschlafen"
        case .coffee: "Mehr als 2 Kaffee"
        case .cigarettes: "Mehr geraucht als üblich"
        case .irregularMeals: "Unregelmäßig gegessen"
        }
    }

    var icon: String {
        switch self {
        case .alcohol: "wineglass"
        case .shortSleep: "bed.double.fill"
        case .coffee: "cup.and.saucer.fill"
        case .cigarettes: "smoke"
        case .irregularMeals: "fork.knife"
        }
    }

    func applies(to e: DayEntry, cigaretteMedian: Double) -> Bool {
        switch self {
        case .alcohol: e.alcohol > 0
        case .shortSleep: e.sleepHours < 6
        case .coffee: e.coffee > 2
        case .cigarettes: Double(e.cigarettes) > cigaretteMedian
        case .irregularMeals: !e.regularMeals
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

enum Analysis {
    /// Vergleicht den Beschwerdewert an Tagen mit und ohne Faktor.
    /// lagDays = 0: am selben Tag, lagDays = 1: am Tag danach.
    static func compare(_ entries: [DayEntry], symptom: Symptom, factor: Factor, lagDays: Int) -> Comparison {
        let cal = Calendar.current
        var byDay: [Date: DayEntry] = [:]
        for e in entries { byDay[cal.startOfDay(for: e.day)] = e }

        let median = cigaretteMedian(entries)
        var with: [Int] = []
        var without: [Int] = []

        for e in entries {
            guard let target = cal.date(byAdding: .day, value: lagDays, to: e.day),
                  let t = byDay[cal.startOfDay(for: target)] else { continue }
            let value = t[keyPath: symptom.keyPath]
            if factor.applies(to: e, cigaretteMedian: median) {
                with.append(value)
            } else {
                without.append(value)
            }
        }
        return Comparison(withValues: with, withoutValues: without)
    }

    static func cigaretteMedian(_ entries: [DayEntry]) -> Double {
        let sorted = entries.map(\.cigarettes).sorted()
        guard !sorted.isEmpty else { return 0 }
        let mid = sorted.count / 2
        return sorted.count % 2 == 0 ? Double(sorted[mid - 1] + sorted[mid]) / 2 : Double(sorted[mid])
    }

    static func csv(_ entries: [DayEntry]) -> String {
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.dateFormat = "yyyy-MM-dd"

        var lines = ["Datum;Stimme;Blähbauch;Durchfall;Spannung;Unruhe;Erschöpfung;Schlaf_h;Alkohol;Zigaretten;Kaffee;Regelmäßig_gegessen;Notiz"]
        for e in entries.sorted(by: { $0.day < $1.day }) {
            let note = "\"" + e.note
                .replacingOccurrences(of: "\"", with: "\"\"")
                .replacingOccurrences(of: "\n", with: " ") + "\""
            let sleep = String(e.sleepHours).replacingOccurrences(of: ".", with: ",")
            lines.append([
                df.string(from: e.day),
                "\(e.voice)", "\(e.bloating)", "\(e.diarrhea)", "\(e.tension)",
                "\(e.restlessness)", "\(e.exhaustion)", sleep,
                "\(e.alcohol)", "\(e.cigarettes)", "\(e.coffee)",
                e.regularMeals ? "ja" : "nein", note
            ].joined(separator: ";"))
        }
        return lines.joined(separator: "\n")
    }
}

// MARK: - Farben

extension Color {
    /// Grün (0) über Gelb bis Rot (10).
    static func severity(_ value: Int) -> Color {
        let t = Double(min(max(value, 0), 10)) / 10
        return Color(hue: 0.33 * (1 - t), saturation: 0.7, brightness: 0.85)
    }

    static func severity(_ value: Double) -> Color {
        severity(Int(value.rounded()))
    }
}
