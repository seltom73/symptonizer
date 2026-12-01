import SwiftUI
import SwiftData

struct InsightsView: View {
    @Query(sort: \DayEntry.day) private var entries: [DayEntry]
    @State private var symptom: Symptom = .voice
    @AppStorage(HabitStore.key) private var habitsRaw = ""

    private let minimumDays = 14

    private var recordedDays: Int { entries.filter(\.hasSymptoms).count }

    var body: some View {
        NavigationStack {
            List {
                let pace = SmokingPace(entries)
                if pace.days > 0 {
                    SmokingSection(pace: pace)
                }

                HabitBalanceSection(entries: entries)

                if recordedDays < minimumDays {
                    ContentUnavailableView(
                        "Noch zu wenige Tage",
                        systemImage: "chart.bar.xaxis",
                        description: Text("Muster werden ab etwa 2–4 Wochen sichtbar. Bisher erfasst: \(recordedDays) \(recordedDays == 1 ? "Tag" : "Tage").\n\nEinfach jeden Abend eintragen und hier nicht täglich nachschauen.")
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
                        Text("Verglichen wird die durchschnittliche Stufe (0 = gut … 3 = sehr schlecht) an Tagen mit und ohne den jeweiligen Faktor, am selben Tag und am Tag danach. Ein Zusammenhang zeigt, wo es sich lohnt hinzuschauen. Er beweist aber noch keine Ursache.")
                    }

                    Section("Mögliche Einflüsse auf: \(symptom.title)") {
                        ForEach(Factor.allCases) { factor in
                            FactorRow(
                                factor: factor,
                                sameDay: Analysis.compare(entries, symptom: symptom, factor: factor, lagDays: 0),
                                nextDay: Analysis.compare(entries, symptom: symptom, factor: factor, lagDays: 1)
                            )
                        }
                        ForEach(HabitStore.decode(habitsRaw).filter { $0.nextDay && !$0.hidden }) { habit in
                            FactorRow(
                                title: "Ohne „\(habit.name)“",
                                icon: habit.icon,
                                hint: nil,
                                sameDay: Analysis.compare(entries, symptom: symptom, lagDays: 0) { e in habit.state(e).map { !$0 } },
                                nextDay: Analysis.compare(entries, symptom: symptom, lagDays: 1) { e in habit.state(e).map { !$0 } }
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
        let values = entries.filter { $0.day >= cutoff && $0.hasSymptoms }.map { $0[keyPath: symptom.keyPath] }
        guard !values.isEmpty else { return nil }
        return Double(values.reduce(0, +)) / Double(values.count)
    }
}

struct SmokingSection: View {
    let pace: SmokingPace

    var body: some View {
        Section {
            if let h = pace.hoursPerPack, let perHour = pace.cigarettesPerHour {
                LabeledContent("Eine Packung reicht etwa", value: hm(h))
                LabeledContent("Das sind ungefähr", value: perHour.formatted(.number.precision(.fractionLength(1))) + " Zig./Stunde")
            } else {
                Text("Die Zeit pro Packung lässt sich berechnen, sobald an einem Tag mindestens zwei Packungen mit Uhrzeit erfasst sind.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            if let m = pace.firstPackMinutes {
                LabeledContent("Erste Packung im Schnitt um", value: String(format: "%d:%02d", m / 60, m % 60))
            }
            let maxCount = max(pace.byDaytime.map(\.count).max() ?? 1, 1)
            ForEach(pace.byDaytime, id: \.name) { block in
                HStack {
                    Text(block.name).font(.subheadline)
                    Spacer()
                    ProgressView(value: Double(block.count), total: Double(maxCount))
                        .frame(width: 90)
                    Text("\(block.count)")
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .frame(width: 28, alignment: .trailing)
                }
            }
        } header: {
            Text("Rauchen nach Uhrzeit")
        } footer: {
            Text("Aus \(pace.days) \(pace.days == 1 ? "Tag" : "Tagen") mit erfassten Uhrzeiten. Gerechnet wird mit 20 Zigaretten pro Packung, nur innerhalb eines Tages (die Nacht zählt nicht mit).")
        }
    }

    private func hm(_ hours: Double) -> String {
        let total = Int((hours * 60).rounded())
        return "\(total / 60) h \(String(format: "%02d", total % 60)) min"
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
                ProgressView(value: average, total: 3)
                    .tint(Color.level(average))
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
    let title: String
    let icon: String
    let hint: String?
    let sameDay: Comparison
    let nextDay: Comparison

    init(factor: Factor, sameDay: Comparison, nextDay: Comparison) {
        self.init(title: factor.title, icon: factor.icon, hint: factor.hint, sameDay: sameDay, nextDay: nextDay)
    }

    init(title: String, icon: String, hint: String?, sameDay: Comparison, nextDay: Comparison) {
        self.title = title
        self.icon = icon
        self.hint = hint
        self.sameDay = sameDay
        self.nextDay = nextDay
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(title, systemImage: icon)
                .font(.headline)
            line("Am selben Tag", sameDay)
            line("Am Tag danach", nextDay)
            if let hint {
                Text(hint)
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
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

    /// Auf der Skala 0–3 ist eine halbe Stufe Unterschied schon deutlich.
    private func color(for diff: Double) -> Color {
        if diff >= 0.5 { return .red }
        if diff >= 0.25 { return .orange }
        if diff <= -0.5 { return .green }
        return .secondary
    }
}
