import Foundation
import SwiftUI

// MARK: - Gewohnheit (Definition)

/// Eine Gewohnheit zum Abhaken. Die Liste liegt als JSON in den Einstellungen,
/// die Häkchen pro Tag in `DayEntry.habitsDone`.
struct Habit: Codable, Identifiable, Hashable {
    enum Kind: String, Codable, CaseIterable, Identifiable {
        case manual        // von Hand abhaken
        case alcoholFree   // ergibt sich aus „Alkohol“ = 0
        case steps         // erledigt ab einer Schrittzahl (oder von Hand)

        var id: String { rawValue }

        var title: String {
            switch self {
            case .manual: "Von Hand abhaken"
            case .alcoholFree: "Automatisch: kein Alkohol"
            case .steps: "Automatisch: Schritte"
            }
        }
    }

    var id: String = UUID().uuidString
    var name: String
    var icon: String = "checkmark.circle"
    var kind: Kind = .manual
    var stepsGoal: Int = 6000
    /// Beschwerde für die Langzeit-Bilanz (Symptom.rawValue), nil = keine.
    var symptom: String? = nil
    /// Zusätzlich „mit vs. ohne am Tag danach“ vergleichen.
    var nextDay: Bool = false
    var hidden: Bool = false

    var linkedSymptom: Symptom? { symptom.flatMap(Symptom.init(rawValue:)) }

    /// Bekannt und erledigt (true), bekannt und nicht erledigt (false), unbekannt (nil).
    func state(_ e: DayEntry?) -> Bool? {
        let ticked = e?.habitsDone?.contains(id) ?? false
        switch kind {
        case .manual:
            if ticked { return true }
            return e?.hasSymptoms == true ? false : nil
        case .alcoholFree:
            return e?.alcoholValue.map { $0 == AlcoholLevel.none }
        case .steps:
            if ticked { return true }
            if let s = e?.steps { return s >= stepsGoal }
            return e?.hasSymptoms == true ? false : nil
        }
    }

    func isDone(_ e: DayEntry?) -> Bool { state(e) == true }

    /// Lässt sich von Hand abhaken (bei „kein Alkohol“ nicht, das kommt aus der Alkohol-Angabe).
    var isTickable: Bool { kind != .alcoholFree }

    static let defaults: [Habit] = [
        Habit(name: "Kein Alkohol", icon: "wineglass", kind: .alcoholFree),
        Habit(name: "Spazieren", icon: "figure.walk", kind: .steps, stepsGoal: 6000),
        Habit(name: "Schulter- und Rückenkreisen", icon: "figure.cooldown", symptom: Symptom.tension.rawValue),
        Habit(name: "Dystonie-Übung", icon: "figure.mind.and.body", symptom: Symptom.voice.rawValue),
        Habit(name: "Leseprobe", icon: "book", symptom: Symptom.voice.rawValue),
        Habit(name: "Wasser trinken", icon: "drop", nextDay: true),
    ]

    static let iconChoices = [
        "checkmark.circle", "figure.walk", "figure.cooldown", "figure.mind.and.body", "figure.strengthtraining.traditional",
        "book", "drop", "wineglass", "leaf", "moon.zzz", "music.note", "guitars", "lungs", "heart", "sun.max", "fork.knife"
    ]
}

// MARK: - Liste speichern und laden

enum HabitStore {
    static let key = "habits"

    static func decode(_ raw: String) -> [Habit] {
        guard !raw.isEmpty, let data = raw.data(using: .utf8),
              let list = try? JSONDecoder().decode([Habit].self, from: data) else { return Habit.defaults }
        return list
    }

    static func encode(_ list: [Habit]) -> String {
        (try? JSONEncoder().encode(list)).flatMap { String(data: $0, encoding: .utf8) } ?? ""
    }

    /// Für Code außerhalb von Views (Export).
    static var current: [Habit] { decode(UserDefaults.standard.string(forKey: key) ?? "") }

    /// Häkchen für einen Tag setzen oder entfernen.
    static func toggle(_ habit: Habit, on e: DayEntry) {
        var done = e.habitsDone ?? []
        if let i = done.firstIndex(of: habit.id) { done.remove(at: i) } else { done.append(habit.id) }
        e.habitsDone = done
    }
}

// MARK: - Langzeit-Bilanz

struct HabitBalance {
    struct Month: Identifiable {
        let start: Date
        let done: Int
        let days: Int
        let symptomMean: Double?
        var id: Date { start }
        var share: Double { days > 0 ? Double(done) / Double(days) : 0 }
    }

    let habit: Habit
    let done: Int
    let days: Int
    let months: [Month]
    /// Mittel der Beschwerde in der ersten bzw. zweiten Hälfte des Zeitraums.
    let firstHalfMean: Double?
    let secondHalfMean: Double?
    /// Vergleich von Monaten mit viel vs. wenig Übung (ab 4 Monaten mit Daten).
    let muchMean: Double?
    let littleMean: Double?

    var share: Double { days > 0 ? Double(done) / Double(days) : 0 }

    enum Trend { case falling, rising, flat }

    /// Fallend = besser (Skala 0 gut … 3 sehr schlecht).
    var trend: Trend? {
        guard let a = firstHalfMean, let b = secondHalfMean else { return nil }
        if b - a <= -0.25 { return .falling }
        if b - a >= 0.25 { return .rising }
        return .flat
    }

    init(habit: Habit, entries: [DayEntry], months monthCount: Int, now: Date = .now) {
        self.habit = habit
        let cal = Calendar.current
        let today = cal.startOfDay(for: now)
        let periodStart = cal.date(byAdding: .month, value: -monthCount, to: today) ?? today
        let firstEntry = entries.map(\.day).min() ?? today
        let start = max(periodStart, cal.startOfDay(for: firstEntry))

        var byDay: [Date: DayEntry] = [:]
        for e in entries { byDay[cal.startOfDay(for: e.day)] = e }

        var done = 0
        var days = 0
        var monthBuckets: [Date: (done: Int, days: Int, values: [Int])] = [:]
        var firstHalf: [Int] = []
        var secondHalf: [Int] = []
        let mid = start.addingTimeInterval(today.timeIntervalSince(start) / 2)
        let symptom = habit.linkedSymptom

        var d = start
        while d <= today {
            let e = byDay[d]
            let isDone = habit.isDone(e)
            days += 1
            if isDone { done += 1 }
            let m = cal.dateInterval(of: .month, for: d)?.start ?? d
            var bucket = monthBuckets[m] ?? (0, 0, [])
            bucket.days += 1
            if isDone { bucket.done += 1 }
            if let symptom, let e, e.hasSymptoms {
                let v = e[keyPath: symptom.keyPath]
                bucket.values.append(v)
                if d < mid { firstHalf.append(v) } else { secondHalf.append(v) }
            }
            monthBuckets[m] = bucket
            guard let next = cal.date(byAdding: .day, value: 1, to: d) else { break }
            d = next
        }

        self.done = done
        self.days = days
        let months = monthBuckets.keys.sorted().map { k in
            let b = monthBuckets[k]!
            return Month(start: k, done: b.done, days: b.days, symptomMean: Self.mean(b.values))
        }
        self.months = months

        // Trend erst ab rund drei Monaten und genug Einträgen auf beiden Seiten.
        let longEnough = today.timeIntervalSince(start) >= 80 * 86_400
        if longEnough, firstHalf.count >= 10, secondHalf.count >= 10 {
            firstHalfMean = Self.mean(firstHalf)
            secondHalfMean = Self.mean(secondHalf)
        } else {
            firstHalfMean = nil
            secondHalfMean = nil
        }

        let withData = months.filter { $0.symptomMean != nil && $0.days >= 14 }
        if withData.count >= 4 {
            let sorted = withData.sorted { $0.share < $1.share }
            let half = sorted.count / 2
            muchMean = Self.mean(sorted.suffix(half).compactMap(\.symptomMean))
            littleMean = Self.mean(sorted.prefix(half).compactMap(\.symptomMean))
        } else {
            muchMean = nil
            littleMean = nil
        }
    }

    private static func mean(_ v: [Int]) -> Double? {
        v.isEmpty ? nil : Double(v.reduce(0, +)) / Double(v.count)
    }

    private static func mean(_ v: [Double]) -> Double? {
        v.isEmpty ? nil : v.reduce(0, +) / Double(v.count)
    }
}

extension Level {
    /// Nächstliegende Stufe für einen Mittelwert.
    static func nearest(_ x: Double) -> Level {
        Level(rawValue: Int(min(max(x, 0), 3).rounded())) ?? .good
    }
}
