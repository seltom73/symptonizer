import SwiftUI
import SwiftData
import Charts

// MARK: - Tab „Heute“: Häkchen

struct HabitsCard: View {
    @Environment(\.modelContext) private var context
    @AppStorage(HabitStore.key) private var habitsRaw = ""
    let day: Date
    let entry: DayEntry?
    @State private var tapCount = 0

    private var habits: [Habit] { HabitStore.decode(habitsRaw).filter { !$0.hidden } }

    var body: some View {
        if !habits.isEmpty {
            VStack(spacing: 0) {
                ForEach(habits) { habit in
                    row(habit)
                    if habit.id != habits.last?.id {
                        Divider().padding(.leading, 44)
                    }
                }
            }
            .padding(.horizontal)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
            .sensoryFeedback(.selection, trigger: tapCount)
        }
    }

    @ViewBuilder
    private func row(_ habit: Habit) -> some View {
        let state = habit.state(entry)
        let done = state == true
        Button {
            guard habit.isTickable else { return }
            let e = entry ?? SharedStore.entry(for: day, in: context, create: true)!
            HabitStore.toggle(habit, on: e)
            try? context.save()
            tapCount += 1
        } label: {
            HStack {
                Image(systemName: habit.icon)
                    .frame(width: 28)
                    .foregroundStyle(Color.accentColor)
                Text(habit.name)
                    .foregroundStyle(.primary)
                Spacer()
                if let hint = hint(habit) {
                    Text(hint)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Image(systemName: done ? "checkmark.circle.fill" : "circle")
                    .font(.title2)
                    .foregroundStyle(done ? Color.green : Color.secondary.opacity(habit.isTickable ? 1 : 0.4))
            }
            .padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(done ? .isSelected : [])
    }

    private func hint(_ habit: Habit) -> String? {
        switch habit.kind {
        case .manual:
            return nil
        case .alcoholFree:
            return entry?.alcoholValue == nil ? "aus Alkohol-Angabe" : nil
        case .steps:
            if entry?.habitsDone?.contains(habit.id) == true { return nil }
            if let s = entry?.steps { return "\(s.formatted()) / \(habit.stepsGoal.formatted())" }
            return "ab \(habit.stepsGoal.formatted()) Schritten"
        }
    }
}

// MARK: - Tab „Verlauf“: Wochenansicht

struct HabitWeekView: View {
    @Environment(\.modelContext) private var context
    @AppStorage(HabitStore.key) private var habitsRaw = ""
    let entries: [DayEntry]
    @State private var weekOffset = 0

    private var habits: [Habit] { HabitStore.decode(habitsRaw).filter { !$0.hidden } }

    private var days: [Date] {
        var cal = Calendar(identifier: .iso8601)
        cal.timeZone = .current
        let today = Calendar.current.startOfDay(for: .now)
        let monday = cal.dateInterval(of: .weekOfYear, for: today)?.start ?? today
        let start = Calendar.current.date(byAdding: .day, value: 7 * weekOffset, to: monday) ?? monday
        return (0..<7).compactMap { Calendar.current.date(byAdding: .day, value: $0, to: start) }
    }

    var body: some View {
        let byDay = Dictionary(entries.map { (Calendar.current.startOfDay(for: $0.day), $0) },
                               uniquingKeysWith: { a, _ in a })
        let today = Calendar.current.startOfDay(for: .now)
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Button { weekOffset -= 1 } label: { Image(systemName: "chevron.left") }
                Spacer()
                Text(weekTitle).font(.subheadline.bold())
                Spacer()
                Button { weekOffset += 1 } label: { Image(systemName: "chevron.right") }
                    .disabled(weekOffset >= 0)
            }
            .buttonStyle(.borderless)

            Grid(horizontalSpacing: 4, verticalSpacing: 6) {
                GridRow {
                    Text("")
                    ForEach(days, id: \.self) { d in
                        Text(d.formatted(.dateTime.weekday(.narrow)))
                            .font(.caption2.bold())
                            .foregroundStyle(Calendar.current.isDateInToday(d) ? Color.accentColor : .secondary)
                            .frame(maxWidth: .infinity)
                    }
                }
                ForEach(habits) { habit in
                    GridRow {
                        Label(habit.name, systemImage: habit.icon)
                            .font(.caption)
                            .lineLimit(1)
                            .frame(width: 130, alignment: .leading)
                        ForEach(days, id: \.self) { d in
                            cell(habit, day: d, entry: byDay[d], future: d > today)
                        }
                    }
                }
            }
            Text("Antippen zum Abhaken. „Kein Alkohol“ kommt aus der Alkohol-Angabe, „Spazieren“ aus den Schritten.")
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
        .padding(.vertical, 6)
    }

    @ViewBuilder
    private func cell(_ habit: Habit, day: Date, entry: DayEntry?, future: Bool) -> some View {
        let state = future ? nil : habit.state(entry)
        Button {
            guard !future, habit.isTickable else { return }
            let e = entry ?? SharedStore.entry(for: day, in: context, create: true)!
            HabitStore.toggle(habit, on: e)
            try? context.save()
        } label: {
            Image(systemName: state == true ? "checkmark.square.fill" : "square")
                .font(.body)
                .foregroundStyle(state == true ? Color.green : Color.secondary.opacity(future ? 0.2 : 0.5))
                .frame(maxWidth: .infinity, minHeight: 26)
        }
        .buttonStyle(.plain)
        .disabled(future)
    }

    private var weekTitle: String {
        guard let first = days.first, let last = days.last else { return "" }
        if weekOffset == 0 { return "Diese Woche" }
        return first.formatted(.dateTime.day().month(.abbreviated)) + " – " + last.formatted(.dateTime.day().month(.abbreviated))
    }
}

// MARK: - Tab „Muster“: Langzeit-Bilanz

struct HabitBalanceSection: View {
    @AppStorage(HabitStore.key) private var habitsRaw = ""
    let entries: [DayEntry]
    @State private var months = 6

    private var habits: [Habit] { HabitStore.decode(habitsRaw).filter { !$0.hidden } }

    var body: some View {
        Section {
            Picker("Zeitraum", selection: $months) {
                Text("3 Monate").tag(3)
                Text("6 Monate").tag(6)
                Text("12 Monate").tag(12)
            }
            .pickerStyle(.segmented)
            ForEach(habits) { habit in
                let balance = HabitBalance(habit: habit, entries: entries, months: months)
                NavigationLink {
                    HabitDetailView(balance: balance)
                } label: {
                    HabitBalanceRow(balance: balance)
                }
            }
        } header: {
            Text("Gewohnheiten über längere Zeit")
        } footer: {
            Text("Übungen wirken eher über Monate als am nächsten Tag. Die Bilanz zeigt, wie oft du sie gemacht hast und wie sich die zugehörige Beschwerde entwickelt hat. Ein Trend hat viele Einflüsse (Jahreszeit, Stress, Behandlungen). Er zeigt, was zusammenfällt, nicht was wirkt. Aussagekräftig ab etwa drei Monaten.")
        }
    }
}

struct HabitBalanceRow: View {
    let balance: HabitBalance

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Label(balance.habit.name, systemImage: balance.habit.icon)
                    .font(.headline)
                Spacer()
                Text("\(balance.done)×")
                    .font(.headline.monospacedDigit())
            }
            Text("\(Int((balance.share * 100).rounded())) % von \(balance.days) Tagen")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            if let s = balance.habit.linkedSymptom, balance.done > 0 {
                TrendLine(symptom: s, balance: balance)
            }
        }
        .padding(.vertical, 2)
    }
}

struct TrendLine: View {
    let symptom: Symptom
    let balance: HabitBalance

    var body: some View {
        if let trend = balance.trend, let a = balance.firstHalfMean, let b = balance.secondHalfMean {
            let (text, color, icon): (String, Color, String) = switch trend {
            case .falling: ("Tendenz fallend", .green, "arrow.down.right")
            case .rising: ("Tendenz steigend", .red, "arrow.up.right")
            case .flat: ("etwa gleich", .secondary, "arrow.right")
            }
            VStack(alignment: .leading, spacing: 1) {
                Label("\(symptom.shortTitle): \(text)", systemImage: icon)
                    .foregroundStyle(color)
                Text("im Mittel \(Level.nearest(a).label) → \(Level.nearest(b).label)")
                    .foregroundStyle(.secondary)
            }
            .font(.subheadline)
        } else {
            Text("\(symptom.title): Trend ab etwa drei Monaten")
                .font(.subheadline)
                .foregroundStyle(.tertiary)
        }
    }
}

struct HabitDetailView: View {
    let balance: HabitBalance

    var body: some View {
        List {
            Section {
                LabeledContent("Gemacht", value: "\(balance.done)×")
                LabeledContent("Anteil der Tage", value: "\(Int((balance.share * 100).rounded())) % von \(balance.days)")
                if let s = balance.habit.linkedSymptom {
                    TrendLine(symptom: s, balance: balance)
                }
            }

            Section("Wie oft pro Monat") {
                Chart(balance.months) { m in
                    BarMark(
                        x: .value("Monat", m.start, unit: .month),
                        y: .value("Anteil", m.share * 100)
                    )
                    .foregroundStyle(Color.accentColor.gradient)
                }
                .chartYScale(domain: 0...100)
                .chartYAxis { AxisMarks(values: [0, 50, 100]) { v in
                    AxisGridLine()
                    AxisValueLabel { if let i = v.as(Int.self) { Text("\(i) %") } }
                } }
                .chartXAxis { AxisMarks(values: .stride(by: .month)) { _ in
                    AxisValueLabel(format: .dateTime.month(.abbreviated))
                } }
                .frame(height: 160)
                .padding(.vertical, 6)
            }

            if let s = balance.habit.linkedSymptom {
                Section("\(s.title) im Monatsmittel") {
                    let points = balance.months.filter { $0.symptomMean != nil }
                    if points.isEmpty {
                        Text("Noch keine Einträge im Zeitraum.").foregroundStyle(.secondary)
                    } else {
                        Chart(points) { m in
                            LineMark(
                                x: .value("Monat", m.start, unit: .month),
                                y: .value(s.title, m.symptomMean ?? 0)
                            )
                            .interpolationMethod(.monotone)
                            PointMark(
                                x: .value("Monat", m.start, unit: .month),
                                y: .value(s.title, m.symptomMean ?? 0)
                            )
                            .foregroundStyle(Color.level(m.symptomMean ?? 0))
                        }
                        .chartYScale(domain: 0...3)
                        .chartYAxis { AxisMarks(values: [0, 1, 2, 3]) { v in
                            AxisGridLine()
                            AxisValueLabel { if let i = v.as(Int.self), let l = Level(rawValue: i) { Text(l.label) } }
                        } }
                        .chartXAxis { AxisMarks(values: .stride(by: .month)) { _ in
                            AxisValueLabel(format: .dateTime.month(.abbreviated))
                        } }
                        .frame(height: 160)
                        .padding(.vertical, 6)
                    }
                }

                Section {
                    if let much = balance.muchMean, let little = balance.littleMean {
                        LabeledContent("Monate mit viel Übung", value: "Ø " + much.formatted(.number.precision(.fractionLength(1))))
                        LabeledContent("Monate mit wenig Übung", value: "Ø " + little.formatted(.number.precision(.fractionLength(1))))
                    } else {
                        Text("Vergleich ab vier Monaten mit Einträgen.")
                            .foregroundStyle(.secondary)
                    }
                } header: {
                    Text("Viel vs. wenig")
                } footer: {
                    Text("Stufe 0 = gut … 3 = sehr schlecht. Ein Zusammenhang ist ein Hinweis, kein Beweis, und eine gute Gesprächsgrundlage für Neurologie oder Logopädie.")
                }
            }
        }
        .navigationTitle(balance.habit.name)
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - Tab „Mehr“: Liste bearbeiten

struct HabitListView: View {
    @AppStorage(HabitStore.key) private var habitsRaw = ""

    private var habits: Binding<[Habit]> {
        Binding(get: { HabitStore.decode(habitsRaw) }, set: { habitsRaw = HabitStore.encode($0) })
    }

    var body: some View {
        List {
            Section {
                ForEach(habits) { $habit in
                    NavigationLink {
                        HabitEditView(habit: $habit)
                    } label: {
                        HStack {
                            Label(habit.name, systemImage: habit.icon)
                                .foregroundStyle(habit.hidden ? .secondary : .primary)
                            Spacer()
                            if habit.hidden {
                                Text("ausgeblendet").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                .onMove { habits.wrappedValue.move(fromOffsets: $0, toOffset: $1) }
                .onDelete { habits.wrappedValue.remove(atOffsets: $0) }
            } footer: {
                Text("Ausblenden statt löschen, wenn du die Bilanz behalten willst. Gelöschte Gewohnheiten verschwinden aus Auswertung und Export, die Häkchen bleiben aber in der Datenbank.")
            }

            Section {
                Button {
                    habits.wrappedValue.append(Habit(name: "Neue Gewohnheit"))
                } label: {
                    Label("Gewohnheit hinzufügen", systemImage: "plus")
                }
            }
        }
        .navigationTitle("Gewohnheiten")
        .toolbar { EditButton() }
    }
}

struct HabitEditView: View {
    @Binding var habit: Habit

    var body: some View {
        Form {
            Section {
                TextField("Name", text: $habit.name)
                Picker("Symbol", selection: $habit.icon) {
                    ForEach(Habit.iconChoices, id: \.self) { icon in
                        Image(systemName: icon).tag(icon)
                    }
                }
                .pickerStyle(.navigationLink)
                Toggle("Ausblenden", isOn: $habit.hidden)
            }

            Section {
                Picker("Erfassung", selection: $habit.kind) {
                    ForEach(Habit.Kind.allCases) { k in Text(k.title).tag(k) }
                }
                if habit.kind == .steps {
                    Stepper(value: $habit.stepsGoal, in: 1000...30000, step: 500) {
                        LabeledContent("Ab Schritten", value: habit.stepsGoal.formatted())
                    }
                }
            } footer: {
                switch habit.kind {
                case .manual: Text("Im Tab „Heute“ oder in der Wochenansicht abhaken.")
                case .alcoholFree: Text("Erledigt, wenn für den Tag „0“ Getränke angegeben sind.")
                case .steps: Text("Erledigt ab der Schrittzahl aus Apple Health. Abhaken von Hand geht zusätzlich.")
                }
            }

            Section {
                Picker("Beschwerde", selection: $habit.symptom) {
                    Text("keine").tag(String?.none)
                    ForEach(Symptom.allCases) { s in Text(s.title).tag(String?.some(s.rawValue)) }
                }
                Toggle("Auch „am Tag danach“ vergleichen", isOn: $habit.nextDay)
            } header: {
                Text("Auswertung")
            } footer: {
                Text("Die Beschwerde erscheint in der Langzeit-Bilanz (Tab „Muster“). „Am Tag danach“ lohnt sich nur bei Dingen mit schneller Wirkung, etwa Wasser oder Alkohol, nicht bei Übungen.")
            }
        }
        .navigationTitle(habit.name)
        .navigationBarTitleDisplayMode(.inline)
    }
}
