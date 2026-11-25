import SwiftUI
import SwiftData

// MARK: - Tab „Heute“

struct TodayView: View {
    @State private var day = Date()

    var body: some View {
        NavigationStack {
            EntryEditorView(day: day)
                .id(Calendar.current.startOfDay(for: day))
                .navigationTitle(title)
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        DatePicker("Tag", selection: $day, in: ...Date(), displayedComponents: .date)
                            .labelsHidden()
                    }
                }
        }
    }

    private var title: String {
        let cal = Calendar.current
        if cal.isDateInToday(day) { return "Heute" }
        if cal.isDateInYesterday(day) { return "Gestern" }
        return day.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
    }
}

// MARK: - Formular für einen Tag

struct EntryEditorView: View {
    @Environment(\.modelContext) private var context
    @Query private var matches: [DayEntry]

    let day: Date
    @State private var draft = EntryDraft()
    @State private var loaded = false
    @State private var savedCount = 0

    init(day: Date) {
        let start = Calendar.current.startOfDay(for: day)
        self.day = start
        _matches = Query(filter: #Predicate<DayEntry> { $0.day == start })
    }

    private var existing: DayEntry? { matches.first }

    /// Gespeichert = es gibt einen Eintrag und das Formular weicht nicht davon ab.
    private var isSaved: Bool {
        guard let existing else { return false }
        var current = draft
        current.note = current.note.trimmingCharacters(in: .whitespacesAndNewlines)
        return current == EntryDraft(entry: existing)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if existing != nil {
                    Label("Dieser Tag ist schon erfasst. Du kannst ihn hier ändern.", systemImage: "checkmark.circle.fill")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                SectionHeader(title: "Wie ging es dir?", subtitle: "0 = keine Beschwerden · 10 = sehr stark")

                ForEach(Symptom.allCases) { symptom in
                    SymptomCard(symptom: symptom, value: $draft[dynamicMember: symptom.draftKeyPath])
                }

                SectionHeader(title: "Was war an diesem Tag?", subtitle: nil)
                    .padding(.top, 8)

                VStack(spacing: 0) {
                    SleepRow(value: $draft.sleepHours)
                    Divider().padding(.leading, 44)
                    CountRow(title: "Alkohol (Getränke)", icon: "wineglass", value: $draft.alcohol, range: 0...30)
                    Divider().padding(.leading, 44)
                    CountRow(title: "Zigaretten", icon: "smoke", value: $draft.cigarettes, range: 0...80)
                    Divider().padding(.leading, 44)
                    CountRow(title: "Kaffee (Tassen)", icon: "cup.and.saucer.fill", value: $draft.coffee, range: 0...15)
                    Divider().padding(.leading, 44)
                    Toggle(isOn: $draft.regularMeals) {
                        Label("Regelmäßig gegessen", systemImage: "fork.knife")
                    }
                    .padding(.vertical, 10)
                }
                .padding(.horizontal)
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))

                TextField("Besonderes (optional) – z. B. Infekt, Streit, viel gesprochen …", text: $draft.note, axis: .vertical)
                    .lineLimit(2...5)
                    .padding()
                    .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))

                Button(action: save) {
                    Label(isSaved ? "Gespeichert" : "Speichern",
                          systemImage: isSaved ? "checkmark" : "square.and.arrow.down")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .padding(.top, 6)
                .sensoryFeedback(.success, trigger: savedCount)
            }
            .padding()
        }
        .background(Color(.systemGroupedBackground))
        .scrollDismissesKeyboard(.interactively)
        .onAppear {
            guard !loaded else { return }
            draft = EntryDraft(entry: existing)
            loaded = true
        }
    }

    private func save() {
        let entry: DayEntry
        if let existing {
            entry = existing
        } else {
            entry = DayEntry(day: day)
            context.insert(entry)
        }
        draft.apply(to: entry)
        try? context.save()
        savedCount += 1
    }
}

// MARK: - Bausteine

struct SectionHeader: View {
    let title: String
    let subtitle: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.title3.bold())
            if let subtitle {
                Text(subtitle).font(.footnote).foregroundStyle(.secondary)
            }
        }
    }
}

struct SymptomCard: View {
    let symptom: Symptom
    @Binding var value: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: symptom.icon)
                    .font(.title3)
                    .foregroundStyle(Color.severity(value))
                    .frame(width: 30)
                Text(symptom.title).font(.headline)
                Spacer()
                Text("\(value)")
                    .font(.title2.bold().monospacedDigit())
                    .foregroundStyle(Color.severity(value))
                    .contentTransition(.numericText(value: Double(value)))
            }
            Slider(
                value: Binding(get: { Double(value) }, set: { value = Int($0.rounded()) }),
                in: 0...10,
                step: 1
            )
            .tint(Color.severity(value))
        }
        .padding()
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
        .animation(.snappy, value: value)
        .sensoryFeedback(.selection, trigger: value)
    }
}

struct CountRow: View {
    let title: String
    let icon: String
    @Binding var value: Int
    let range: ClosedRange<Int>

    var body: some View {
        Stepper(value: $value, in: range) {
            HStack {
                Label(title, systemImage: icon)
                Spacer()
                Text("\(value)")
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 8)
    }
}

struct SleepRow: View {
    @Binding var value: Double

    var body: some View {
        Stepper(value: $value, in: 0...14, step: 0.5) {
            HStack {
                Label("Schlaf", systemImage: "bed.double.fill")
                Spacer()
                Text(value.formatted(.number.precision(.fractionLength(1))) + " h")
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 8)
    }
}
