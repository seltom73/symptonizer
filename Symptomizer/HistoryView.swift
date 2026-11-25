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
        return Array(entries.filter { $0.day >= cutoff }.reversed())
    }

    private var chart: some View {
        Chart(chartEntries) { entry in
            let value = entry[keyPath: symptom.keyPath]
            LineMark(
                x: .value("Tag", entry.day, unit: .day),
                y: .value(symptom.title, value)
            )
            .interpolationMethod(.catmullRom)
            .foregroundStyle(Color.accentColor.opacity(0.6))

            PointMark(
                x: .value("Tag", entry.day, unit: .day),
                y: .value(symptom.title, value)
            )
            .foregroundStyle(Color.severity(value))
        }
        .chartYScale(domain: 0...10)
        .chartYAxis {
            AxisMarks(values: [0, 2, 4, 6, 8, 10])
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
            HStack(spacing: 10) {
                ForEach(Symptom.allCases) { s in
                    let v = entry[keyPath: s.keyPath]
                    VStack(spacing: 2) {
                        Text("\(v)")
                            .font(.caption.bold().monospacedDigit())
                            .foregroundStyle(.white)
                            .frame(width: 26, height: 26)
                            .background(Color.severity(v), in: Circle())
                        Text(s.shortTitle)
                            .font(.system(size: 9))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
        }
        .padding(.vertical, 4)
    }
}
