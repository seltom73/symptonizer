import SwiftUI
import SwiftData
import WidgetKit

// MARK: - Tab „Heute“

struct TodayView: View {
    @Environment(\.scenePhase) private var scenePhase
    @State private var day = Date()
    /// true, solange „Heute“ gewählt ist. Dann springt der Tab nach Mitternacht
    /// bzw. beim nächsten Öffnen automatisch auf den neuen Tag.
    @State private var followsToday = true

    var body: some View {
        NavigationStack {
            EntryEditorView(day: day, showsQuickCards: true)
                .id(Calendar.current.startOfDay(for: day))
                .navigationTitle(title)
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        DatePicker("Tag", selection: pickedDay, in: ...Date(), displayedComponents: .date)
                            .labelsHidden()
                    }
                }
        }
        .onAppear(perform: catchUpToToday)
        .onChange(of: scenePhase) {
            if scenePhase == .active { catchUpToToday() }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in
            catchUpToToday()
        }
    }

    private var pickedDay: Binding<Date> {
        Binding(
            get: { day },
            set: { newValue in
                day = newValue
                followsToday = Calendar.current.isDateInToday(newValue)
            }
        )
    }

    private func catchUpToToday() {
        if followsToday && !Calendar.current.isDateInToday(day) {
            day = .now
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
    @AppStorage("healthOn") private var healthOn = false

    let day: Date
    let showsQuickCards: Bool
    @State private var draft = EntryDraft()
    /// Stand aus der Datenbank, auf dem der Entwurf beruht. Weicht der Entwurf davon ab,
    /// hat der Nutzer etwas geändert, das noch nicht gespeichert ist.
    @State private var baseline = EntryDraft()
    @State private var loaded = false
    @State private var savedCount = 0
    @State private var healthSteps: Int?

    init(day: Date, showsQuickCards: Bool = false) {
        let start = Calendar.current.startOfDay(for: day)
        self.day = start
        self.showsQuickCards = showsQuickCards
        _matches = Query(filter: #Predicate<DayEntry> { $0.day == start })
    }

    private var existing: DayEntry? { matches.first }
    private var isToday: Bool { Calendar.current.isDateInToday(day) }

    /// Gespeichert = Beschwerden sind erfasst und das Formular weicht nicht davon ab.
    private var isSaved: Bool {
        guard let existing, existing.hasSymptoms else { return false }
        var current = draft
        current.note = current.note.trimmingCharacters(in: .whitespacesAndNewlines)
        return current == EntryDraft(entry: existing)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if showsQuickCards && isToday {
                    AlcoholYesterdayCard()
                }

                PackCard(day: day, entry: existing)

                if existing?.hasSymptoms == true {
                    Label("Dieser Tag ist schon erfasst. Du kannst ihn hier ändern.", systemImage: "checkmark.circle.fill")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                SectionHeader(title: isToday ? "Wie war heute?" : "Wie war der Tag?",
                              subtitle: "Am besten am Abend, für den heutigen Tag.")
                    .padding(.top, 4)

                LevelLegend()

                VStack(spacing: 0) {
                    ForEach(Symptom.allCases) { symptom in
                        LevelRow(symptom: symptom, value: $draft[dynamicMember: symptom.draftKeyPath])
                        if symptom != Symptom.allCases.last {
                            Divider().padding(.leading, 44)
                        }
                    }
                }
                .padding(.horizontal)
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))

                SectionHeader(title: "Gewohnheiten", subtitle: "Antippen zum Abhaken. Wird sofort gespeichert.")
                    .padding(.top, 8)

                HabitsCard(day: day, entry: existing)

                SectionHeader(title: "Was war an diesem Tag?", subtitle: nil)
                    .padding(.top, 8)

                VStack(spacing: 0) {
                    SleepRow(value: $draft.sleepHours, fromHealth: $draft.sleepFromHealth)
                    Divider().padding(.leading, 44)
                    StepsRow(steps: existing?.steps ?? healthSteps, healthOn: healthOn)
                    Divider().padding(.leading, 44)
                    AlcoholRow(level: $draft.alcoholLevel, isToday: isToday)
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
        .onAppear { syncFromStore(force: !loaded) }
        .onChange(of: EntryDraft(entry: existing)) { syncFromStore(force: false) }
        .task { await loadHealth() }
    }

    /// Übernimmt die gespeicherten Werte (z. B. nach Änderungen im Verlauf, im Widget
    /// oder aus der Mitteilung), solange im Formular nichts Ungespeichertes steht.
    private func syncFromStore(force: Bool) {
        let stored = EntryDraft(entry: existing)
        if force || draft == baseline {
            draft = stored
        }
        baseline = stored
        loaded = true
    }

    /// Schlaf und Schritte aus Apple Health vorbelegen, ohne Werte von Hand zu überschreiben.
    private func loadHealth() async {
        guard healthOn, Health.isAvailable else { return }
        let steps = await Health.steps(from: day, through: day)
        healthSteps = steps[day]
        if existing?.sleep != .manual, let h = await Health.sleepHours(for: day) {
            if draft.sleepHours == nil || draft.sleepFromHealth {
                let untouched = draft == baseline
                draft.sleepHours = h
                draft.sleepFromHealth = true
                // Ein Wert aus Health ist keine Änderung des Nutzers.
                if untouched { baseline = draft }
            }
        }
    }

    private func save() {
        let entry = existing ?? SharedStore.entry(for: day, in: context, create: true)!
        draft.apply(to: entry)
        if let healthSteps { entry.steps = healthSteps }
        try? context.save()
        draft = EntryDraft(entry: entry)
        baseline = draft
        savedCount += 1
    }
}

// MARK: - Alkohol gestern (morgens)

struct AlcoholYesterdayCard: View {
    @Environment(\.modelContext) private var context
    @Query private var matches: [DayEntry]
    private let yesterday: Date

    init() {
        let cal = Calendar.current
        let y = cal.date(byAdding: .day, value: -1, to: cal.startOfDay(for: .now)) ?? .now
        yesterday = y
        _matches = Query(filter: #Predicate<DayEntry> { $0.day == y })
    }

    var body: some View {
        if matches.first?.alcoholLevel == nil {
            VStack(alignment: .leading, spacing: 10) {
                Label("Alkohol gestern?", systemImage: "wineglass")
                    .font(.headline)
                Text("Anzahl Getränke. Wird beim gestrigen Tag gespeichert.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                HStack(spacing: 8) {
                    ForEach(AlcoholLevel.allCases) { level in
                        Button(level.label) { answer(level) }
                            .buttonStyle(.bordered)
                            .frame(maxWidth: .infinity)
                    }
                }
            }
            .padding()
            .background(Color.accentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 16))
            .transition(.opacity)
        }
    }

    private func answer(_ level: AlcoholLevel) {
        withAnimation {
            let e = SharedStore.entry(for: yesterday, in: context, create: true)
            e?.alcoholLevel = level.rawValue
            try? context.save()
        }
    }
}

// MARK: - Packungs-Zähler

struct PackCard: View {
    @Environment(\.modelContext) private var context
    let day: Date
    let entry: DayEntry?
    @State private var tapCount = 0

    private var isToday: Bool { Calendar.current.isDateInToday(day) }
    private var count: Int { entry?.packs ?? 0 }
    private var times: [Date] { (entry?.packTimes ?? []).sorted() }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label(isToday ? "Zigarettenpackungen heute" : "Zigarettenpackungen", systemImage: "smoke")
                    .font(.headline)
                Spacer()
                Text("\(count)")
                    .font(.title2.bold().monospacedDigit())
                    .contentTransition(.numericText(value: Double(count)))
            }
            if !times.isEmpty {
                Text("angebrochen um " + times.map { $0.formatted(date: .omitted, time: .shortened) }.joined(separator: ", "))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            HStack {
                Button {
                    change(-1)
                } label: {
                    Label("Zurück", systemImage: "arrow.uturn.backward")
                }
                .buttonStyle(.bordered)
                .disabled(count == 0)

                if isToday {
                    Button {
                        change(1)
                    } label: {
                        Label("+1 Packung", systemImage: "plus")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
            if isToday {
                Text("Tipp: Mit dem Widget oder der Action-Taste geht es, ohne die App zu öffnen.")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
        }
        .padding()
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
        .sensoryFeedback(.increase, trigger: tapCount)
        .animation(.snappy, value: count)
    }

    private func change(_ delta: Int) {
        SharedStore.changePacks(by: delta, day: day, in: context)
        WidgetCenter.shared.reloadAllTimelines()
        tapCount += 1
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

struct LevelLegend: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            ForEach(Level.allCases) { level in
                HStack(spacing: 6) {
                    Circle().fill(Color.level(level.rawValue)).frame(width: 8, height: 8)
                    Text(level.label).bold()
                    Text(level.explanation).foregroundStyle(.secondary)
                }
            }
        }
        .font(.caption)
    }
}

struct LevelRow: View {
    let symptom: Symptom
    @Binding var value: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label {
                Text(symptom.title).font(.headline)
            } icon: {
                Image(systemName: symptom.icon)
                    .foregroundStyle(Color.level(value))
            }
            HStack(spacing: 6) {
                ForEach(Level.allCases) { level in
                    let selected = value == level.rawValue
                    Button {
                        value = level.rawValue
                    } label: {
                        Text(level.label)
                            .font(.subheadline.weight(selected ? .bold : .regular))
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                            .foregroundStyle(selected ? .white : .primary)
                            .background(
                                selected ? Color.level(level.rawValue) : Color(.tertiarySystemFill),
                                in: RoundedRectangle(cornerRadius: 10)
                            )
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
        }
        .padding(.vertical, 10)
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
    @Binding var value: Double?
    @Binding var fromHealth: Bool

    var body: some View {
        if let v = value {
            Stepper(value: Binding(get: { v }, set: { value = $0; fromHealth = false }), in: 0...14, step: 0.5) {
                HStack {
                    Label("Schlaf", systemImage: "bed.double.fill")
                    Spacer()
                    VStack(alignment: .trailing, spacing: 0) {
                        Text(v.formatted(.number.precision(.fractionLength(1))) + " h")
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                        if fromHealth {
                            Text("Apple Health").font(.caption2).foregroundStyle(.tertiary)
                        }
                    }
                }
            }
            .padding(.vertical, 8)
        } else {
            HStack {
                Label("Schlaf", systemImage: "bed.double.fill")
                Spacer()
                Text("nicht erfasst").foregroundStyle(.secondary)
                Button("eintragen") {
                    value = 7
                    fromHealth = false
                }
                .buttonStyle(.borderless)
            }
            .padding(.vertical, 12)
        }
    }
}

struct StepsRow: View {
    let steps: Int?
    let healthOn: Bool

    var body: some View {
        HStack {
            Label("Schritte", systemImage: "figure.walk")
            Spacer()
            if let steps {
                Text(steps.formatted())
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            } else {
                Text(healthOn ? "keine Daten" : "Apple Health unter „Mehr“")
                    .font(healthOn ? .body : .footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 12)
    }
}

struct AlcoholRow: View {
    @Binding var level: Int?
    let isToday: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Label("Alkohol (Getränke)", systemImage: "wineglass")
                Spacer()
                Picker("Alkohol", selection: $level) {
                    Text("offen").tag(Int?.none)
                    ForEach(AlcoholLevel.allCases) { a in
                        Text(a.label).tag(Int?.some(a.rawValue))
                    }
                }
                .labelsHidden()
            }
            if isToday && level == nil {
                Text("Wird morgen früh für heute abgefragt.")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(.vertical, 8)
    }
}
