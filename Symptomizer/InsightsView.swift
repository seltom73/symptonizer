import SwiftUI
import SwiftData

struct InsightsView: View {
    @Query(sort: \DayEntry.day) private var entries: [DayEntry]
    @State private var symptom: Symptom = .voice

    private let minimumDays = 14

    var body: some View {
        NavigationStack {
            List {
                if entries.count < minimumDays {
                    ContentUnavailableView(
                        "Noch zu wenige Tage",
                        systemImage: "chart.bar.xaxis",
                        description: Text("Muster werden ab etwa 2–4 Wochen sichtbar. Bisher erfasst: \(entries.count) \(entries.count == 1 ? "Tag" : "Tage").\n\nEinfach jeden Abend eintragen und hier nicht täglich nachschauen.")
                    )
                } else {
                    Section("Durchschnitt der letzten 30 Tage") {
                        ForEach(Symptom.allCases) { s in
                            AverageRow(symptom: s, average: average(of: s, days: 30))
                        }
                    }

                    Section {
                        Picker("Beschwerde", selection: $symptom) {
                            ForEach(Symptom.allCases) { s in
                                Label(s.title, systemImage: s.icon).tag(s)
                            }
                        }
                    } footer: {
                        Text("Verglichen wird der Durchschnitt an Tagen mit und ohne den jeweiligen Faktor, am selben Tag und am Tag danach. Ein Zusammenhang zeigt, wo es sich lohnt hinzuschauen. Er beweist aber noch keine Ursache.")
                    }

                    Section("Mögliche Einflüsse auf: \(symptom.title)") {
                        ForEach(Factor.allCases) { factor in
                            FactorRow(
                                factor: factor,
                                sameDay: Analysis.compare(entries, symptom: symptom, factor: factor, lagDays: 0),
                                nextDay: Analysis.compare(entries, symptom: symptom, factor: factor, lagDays: 1)
                            )
                        }
                    }
                }
            }
            .navigationTitle("Muster")
        }
    }

    private func average(of symptom: Symptom, days: Int) -> Double? {
        let cutoff = Calendar.current.date(byAdding: .day, value: -days, to: .now) ?? .distantPast
        let values = entries.filter { $0.day >= cutoff }.map { $0[keyPath: symptom.keyPath] }
        guard !values.isEmpty else { return nil }
        return Double(values.reduce(0, +)) / Double(values.count)
    }
}

struct AverageRow: View {
    let symptom: Symptom
    let average: Double?

    var body: some View {
        HStack {
            Label(symptom.title, systemImage: symptom.icon)
            Spacer()
            if let average {
                ProgressView(value: average, total: 10)
                    .tint(Color.severity(average))
                    .frame(width: 80)
                Text(average.formatted(.number.precision(.fractionLength(1))))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .frame(width: 34, alignment: .trailing)
            } else {
                Text("–").foregroundStyle(.secondary)
            }
        }
    }
}

struct FactorRow: View {
    let factor: Factor
    let sameDay: Comparison
    let nextDay: Comparison

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(factor.title, systemImage: factor.icon)
                .font(.headline)
            line("Am selben Tag", sameDay)
            line("Am Tag danach", nextDay)
        }
        .padding(.vertical, 4)
    }

    @ViewBuilder
    private func line(_ label: String, _ c: Comparison) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .frame(width: 115, alignment: .leading)
            if let diff = c.difference, let with = c.withMean, let without = c.withoutMean {
                Text("Ø \(fmt(with)) statt \(fmt(without))")
                    .font(.subheadline.monospacedDigit())
                Spacer()
                Text((diff > 0 ? "+" : "") + fmt(diff))
                    .font(.subheadline.bold().monospacedDigit())
                    .foregroundStyle(color(for: diff))
            } else {
                Text("zu wenige Tage zum Vergleichen")
                    .font(.subheadline)
                    .foregroundStyle(.tertiary)
            }
        }
    }

    private func fmt(_ x: Double) -> String {
        x.formatted(.number.precision(.fractionLength(1)))
    }

    /// Ab etwa 1,5 Punkten Unterschied wird es interessant.
    private func color(for diff: Double) -> Color {
        if diff >= 1.5 { return .red }
        if diff >= 0.75 { return .orange }
        if diff <= -1.5 { return .green }
        return .secondary
    }
}
