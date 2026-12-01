import SwiftUI
import SwiftData
import Charts

struct HistoryView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \DayEntry.day, order: .reverse) private var entries: [DayEntry]

    @State private var symptom: Symptom = .voice
    @State private var rangeDays = 30

    var body: some View {
        NavigationStack {
            List {
                if entries.isEmpty {
                    ContentUnavailableView(
                        "Noch keine Einträge",
                        systemImage: "book.closed",
                        description: Text("Trag im Tab „Heute“ deinen ersten Tag ein.")
                    )
                } else {
                    Section {
                        Picker("Beschwerde", selection: $symptom) {
                            ForEach(Symptom.allCases) { s in
                                Label(s.title, systemImage: s.icon).tag(s)
                            }
                        }
                        Picker("Zeitraum", selection: $rangeDays) {
                            Text("30 Tage").tag(30)
                            Text("90 Tage").tag(90)
                            Text("Alles").tag(100_000)
                        }
                        .pickerStyle(.segmented)

                        chart
                            .frame(height: 200)
                            .padding(.vertical, 8)
                    }

                    Section("Gewohnheiten") {
                        HabitWeekView(entries: entries)
                    }

                    Section("Einträge") {
                        ForEach(entries) { entry in
                            NavigationLink {
                                EntryEditorView(day: entry.day)
                                    .navigationTitle(entry.day.formatted(.dateTime.weekday(.wide).day().month(.wide)))
                                    .navigationBarTitleDisplayMode(.inline)
                            } label: {
                                EntryRow(entry: entry)
                            }
                        }
                        .onDelete(perform: delete)
                    }
                }
            }
            .navigationTitle("Verlauf")
        }
    }

    private var chartEntries: [DayEntry] {
        let cutoff = Calendar.current.date(byAdding: .day, value: -rangeDays, to: .now) ?? .distantPast
        return Array(entries.filter { $0.day >= cutoff && $0.hasSymptoms }.reversed())
    }

    private var chart: some View {
        Chart(chartEntries) { entry in
            let value = entry[keyPath: symptom.keyPath]
            LineMark(
                x: .value("Tag", entry.day, unit: .day),
                y: .value(symptom.title, value)
            )
            .interpolationMethod(.monotone)
            .foregroundStyle(Color.accentColor.opacity(0.6))

            PointMark(
                x: .value("Tag", entry.day, unit: .day),
                y: .value(symptom.title, value)
            )
            .foregroundStyle(Color.level(value))
        }
        .chartYScale(domain: 0...3)
        .chartYAxis {
            AxisMarks(values: [0, 1, 2, 3]) { v in
                AxisGridLine()
                AxisValueLabel {
                    if let i = v.as(Int.self), let level = Level(rawValue: i) {
                        Text(level.label)
                    }
                }
            }
        }
    }

    private func delete(at offsets: IndexSet) {
        for index in offsets {
            context.delete(entries[index])
        }
        try? context.save()
    }
}

struct EntryRow: View {
    let entry: DayEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(entry.day.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)))
                    .font(.headline)
                Spacer()
                if !entry.note.isEmpty {
                    Image(systemName: "text.bubble")
                        .foregroundStyle(.secondary)
                }
            }
            if entry.hasSymptoms {
                HStack(spacing: 10) {
                    ForEach(Symptom.allCases) { s in
                        let v = entry[keyPath: s.keyPath]
                        VStack(spacing: 2) {
                            Circle()
                                .fill(Color.level(v))
                                .frame(width: 22, height: 22)
                            Text(s.shortTitle)
                                .font(.system(size: 9))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        .frame(maxWidth: .infinity)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("\(s.title): \(Level(rawValue: v)?.label ?? "")")
                    }
                }
            } else {
                Text("Beschwerden noch nicht eingetragen")
                    .font(.footnote)
                    .foregroundStyle(.orange)
            }
            Text(factsLine)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
    }

    private var factsLine: String {
        var parts: [String] = []
        if let s = entry.sleepValue { parts.append("Schlaf " + s.formatted(.number.precision(.fractionLength(1))) + " h") }
        if let st = entry.steps { parts.append(st.formatted() + " Schritte") }
        if let a = entry.alcoholValue { parts.append("Alkohol " + a.label) }
        if let p = entry.packs { parts.append("\(p) Pkg.") }
        else if entry.cigarettes > 0 { parts.append("\(entry.cigarettes) Zig.") }
        return parts.joined(separator: " · ")
    }
}
