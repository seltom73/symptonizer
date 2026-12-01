import Foundation
import HealthKit
import SwiftData

/// Liest Schlaf und Schritte aus Apple Health (nur lesen, nichts schreiben).
@MainActor
enum Health {
    static let store = HKHealthStore()
    static var isAvailable: Bool { HKHealthStore.isHealthDataAvailable() }

    private static let sleepType = HKCategoryType(.sleepAnalysis)
    private static let stepType = HKQuantityType(.stepCount)

    /// Fragt einmalig nach der Erlaubnis. iOS verrät aus Datenschutzgründen nicht,
    /// ob Lesen erlaubt wurde; fehlende Daten erscheinen einfach als leer.
    static func requestAccess() async -> Bool {
        guard isAvailable else { return false }
        do {
            try await store.requestAuthorization(toShare: [], read: [sleepType, stepType])
            return true
        } catch {
            return false
        }
    }

    // MARK: Schlaf

    /// Schlaf der Nacht, die am Morgen von `day` endet: Zeitfenster Vortag 18 Uhr bis 14 Uhr.
    /// Überlappende Daten (Watch und Sleep Cycle) werden zusammengeführt, nicht doppelt gezählt.
    static func sleepHours(for day: Date) async -> Double? {
        let cal = Calendar.current
        let start = cal.startOfDay(for: day)
        guard let from = cal.date(byAdding: .hour, value: -6, to: start),
              let to = cal.date(byAdding: .hour, value: 14, to: start) else { return nil }

        let predicate = HKQuery.predicateForSamples(withStart: from, end: to)
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.categorySample(type: sleepType, predicate: predicate)],
            sortDescriptors: [SortDescriptor(\.startDate)]
        )
        guard let samples = try? await descriptor.result(for: store) else { return nil }

        let asleep: Set<Int> = [
            HKCategoryValueSleepAnalysis.asleepUnspecified.rawValue,
            HKCategoryValueSleepAnalysis.asleepCore.rawValue,
            HKCategoryValueSleepAnalysis.asleepDeep.rawValue,
            HKCategoryValueSleepAnalysis.asleepREM.rawValue
        ]
        let intervals = samples
            .filter { asleep.contains($0.value) }
            .map { (max($0.startDate, from), min($0.endDate, to)) }
            .filter { $0.0 < $0.1 }
            .sorted { $0.0 < $1.0 }

        var total: TimeInterval = 0
        var current: (Date, Date)?
        for iv in intervals {
            if let c = current, iv.0 <= c.1 {
                current = (c.0, max(c.1, iv.1))
            } else {
                if let c = current { total += c.1.timeIntervalSince(c.0) }
                current = iv
            }
        }
        if let c = current { total += c.1.timeIntervalSince(c.0) }

        guard total > 0 else { return nil }
        return (total / 3600 * 10).rounded() / 10
    }

    // MARK: Schritte

    /// Schritte pro Tag. Die Statistikabfrage verhindert, dass Watch und iPhone doppelt zählen.
    static func steps(from first: Date, through last: Date) async -> [Date: Int] {
        let cal = Calendar.current
        let start = cal.startOfDay(for: first)
        guard let end = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: last)) else { return [:] }

        let predicate = HKQuery.predicateForSamples(withStart: start, end: end)
        let descriptor = HKStatisticsCollectionQueryDescriptor(
            predicate: .quantitySample(type: stepType, predicate: predicate),
            options: .cumulativeSum,
            anchorDate: start,
            intervalComponents: DateComponents(day: 1)
        )
        guard let collection = try? await descriptor.result(for: store) else { return [:] }

        var result: [Date: Int] = [:]
        collection.enumerateStatistics(from: start, to: end) { stats, _ in
            if let sum = stats.sumQuantity()?.doubleValue(for: .count()), sum > 0 {
                result[cal.startOfDay(for: stats.startDate)] = Int(sum)
            }
        }
        return result
    }

    // MARK: Abgleich mit den Einträgen

    /// Aktualisiert die letzten Tage, damit nachträglich synchronisierte Watch-Daten mitkommen.
    /// Schlaf, der von Hand eingetragen wurde, bleibt unangetastet.
    static func refresh(days: Int = 14, in context: ModelContext) async {
        guard isAvailable, UserDefaults.standard.bool(forKey: "healthOn") else { return }
        let cal = Calendar.current
        let today = cal.startOfDay(for: .now)
        guard let first = cal.date(byAdding: .day, value: -(days - 1), to: today) else { return }

        let steps = await steps(from: first, through: today)
        let descriptor = FetchDescriptor<DayEntry>(predicate: #Predicate { $0.day >= first })
        guard let entries = try? context.fetch(descriptor) else { return }

        for e in entries {
            if let s = steps[cal.startOfDay(for: e.day)] { e.steps = s }
            if e.sleep != .manual, let h = await sleepHours(for: e.day) {
                e.sleepHours = h
                e.sleepState = SleepState.health.rawValue
            }
        }
        try? context.save()
    }
}
