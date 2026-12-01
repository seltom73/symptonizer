import SwiftUI
import SwiftData
import UserNotifications

struct SettingsView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \DayEntry.day) private var entries: [DayEntry]

    @AppStorage("reminderOn") private var reminderOn = false
    @AppStorage("reminderMinutes") private var reminderMinutes = 21 * 60
    @AppStorage("morningOn") private var morningOn = false
    @AppStorage("morningMinutes") private var morningMinutes = 8 * 60
    @AppStorage("healthOn") private var healthOn = false
    @AppStorage(HabitStore.key) private var habitsRaw = ""
    @State private var permissionDenied = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack(spacing: 16) {
                        Image("Logo")
                            .resizable()
                            .scaledToFit()
                            .frame(width: 64, height: 64)
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .shadow(color: .black.opacity(0.15), radius: 6, y: 3)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Symptomizer").font(.title2.bold())
                            Text("Muster erkennen statt raten.")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 6)
                }

                Section {
                    Toggle(isOn: $morningOn) {
                        Label("Morgens: Alkohol gestern?", systemImage: "sunrise")
                    }
                    if morningOn {
                        DatePicker("Uhrzeit", selection: time($morningMinutes, fallback: 8), displayedComponents: .hourAndMinute)
                    }
                    Toggle(isOn: $reminderOn) {
                        Label("Abends: Wie war heute?", systemImage: "moon.stars")
                    }
                    if reminderOn {
                        DatePicker("Uhrzeit", selection: time($reminderMinutes, fallback: 21), displayedComponents: .hourAndMinute)
                    }
                    if permissionDenied {
                        Text("Mitteilungen sind nicht erlaubt. Du kannst sie in den iPhone-Einstellungen unter „Mitteilungen“ für diese App einschalten.")
                            .font(.footnote)
                            .foregroundStyle(.orange)
                    }
                } header: {
                    Text("Erinnerungen")
                } footer: {
                    Text("Die Morgen-Mitteilung lässt sich direkt beantworten: lange drücken und 0, 1–2, 3–5 oder 6+ wählen.")
                }

                Section {
                    Toggle(isOn: $healthOn) {
                        Label("Schlaf und Schritte aus Apple Health", systemImage: "heart.text.square")
                    }
                    .disabled(!Health.isAvailable)
                } footer: {
                    Text("Liest nur, schreibt nichts. Schlaf: die Nacht, die am Morgen des Tages endet. Von Hand eingetragener Schlaf wird nicht überschrieben.")
                }

                Section {
                    NavigationLink {
                        HabitListView()
                    } label: {
                        Label("Gewohnheiten", systemImage: "checklist")
                    }
                } footer: {
                    Text("Liste zum Abhaken im Tab „Heute“. Bearbeiten, sortieren, ausblenden oder neue hinzufügen.")
                }

                Section {
                    ShareLink(
                        item: exportFile(),
                        preview: SharePreview("Symptomizer.csv", image: Image(systemName: "tablecells"))
                    ) {
                        Label("Daten exportieren (CSV)", systemImage: "square.and.arrow.up")
                    }
                    .disabled(entries.isEmpty)
                } footer: {
                    Text("\(entries.count) Tage erfasst. Die Datei lässt sich in Numbers oder Excel öffnen, per Mail verschicken oder zur Auswertung an Claude geben.")
                }

                Section("Über diese App") {
                    Text("Alle Daten bleiben nur auf diesem iPhone. Es gibt kein Konto, keine Cloud und keine Weitergabe.")
                    Text("Beschwerden in vier Stufen: gut (fällt kaum auf) · merklich (stört, Alltag läuft normal) · schlecht (schränkt deutlich ein) · sehr schlecht (der Tag dreht sich darum). Im Export als 0–3.")
                    Text("Ältere Einträge mit 0–10 wurden umgerechnet: 0–2 gut, 3–5 merklich, 6–8 schlecht, 9–10 sehr schlecht.")
                }
                .font(.footnote)
                .foregroundStyle(.secondary)
            }
            .navigationTitle("Mehr")
            .onChange(of: reminderOn) { updateReminders() }
            .onChange(of: reminderMinutes) { updateReminders() }
            .onChange(of: morningOn) { updateReminders() }
            .onChange(of: morningMinutes) { updateReminders() }
            .onChange(of: healthOn) {
                guard healthOn else { return }
                Task {
                    _ = await Health.requestAccess()
                    await Health.refresh(in: context)
                }
            }
        }
    }

    private func time(_ minutes: Binding<Int>, fallback: Int) -> Binding<Date> {
        Binding(
            get: {
                Calendar.current.date(bySettingHour: minutes.wrappedValue / 60,
                                      minute: minutes.wrappedValue % 60,
                                      second: 0, of: .now) ?? .now
            },
            set: { newValue in
                let c = Calendar.current.dateComponents([.hour, .minute], from: newValue)
                minutes.wrappedValue = (c.hour ?? fallback) * 60 + (c.minute ?? 0)
            }
        )
    }

    private func updateReminders() {
        let evening = reminderOn ? reminderMinutes : nil
        let morning = morningOn ? morningMinutes : nil
        Task {
            let granted = await Reminder.update(evening: evening, morning: morning)
            permissionDenied = (evening != nil || morning != nil) && !granted
        }
    }

    private func exportFile() -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("Symptomizer.csv")
        // BOM, damit Excel die Umlaute richtig erkennt
        let text = "\u{FEFF}" + Analysis.csv(entries, habits: HabitStore.decode(habitsRaw).filter { !$0.hidden })
        try? text.data(using: .utf8)?.write(to: url, options: .atomic)
        return url
    }
}

@MainActor
enum Reminder {
    static let eveningID = "daily-entry-reminder"
    static let morningID = "morning-alcohol-reminder"
    static let alcoholCategory = "ALCOHOL_YESTERDAY"
    static let actionPrefix = "alcohol-"

    /// Kategorie mit vier Antwort-Knöpfen für die Morgen-Mitteilung.
    static func registerCategories() {
        let actions = AlcoholLevel.allCases.map {
            UNNotificationAction(identifier: actionPrefix + "\($0.rawValue)", title: $0.label + " Getränke", options: [])
        }
        let category = UNNotificationCategory(identifier: alcoholCategory, actions: actions, intentIdentifiers: [])
        UNUserNotificationCenter.current().setNotificationCategories([category])
    }

    /// Plant beide Erinnerungen neu (nil = aus). Gibt zurück, ob Mitteilungen erlaubt sind.
    static func update(evening: Int?, morning: Int?) async -> Bool {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [eveningID, morningID])
        guard evening != nil || morning != nil else { return true }

        let granted = (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
        guard granted else { return false }

        if let evening {
            let content = UNMutableNotificationContent()
            content.title = "Symptomizer"
            content.body = "Zwanzig Sekunden für heute: Wie war der Tag?"
            content.sound = .default
            try? await center.add(request(eveningID, content, minutes: evening))
        }
        if let morning {
            let content = UNMutableNotificationContent()
            content.title = "Alkohol gestern?"
            content.body = "Lange drücken und die Anzahl Getränke wählen."
            content.sound = .default
            content.categoryIdentifier = alcoholCategory
            try? await center.add(request(morningID, content, minutes: morning))
        }
        return true
    }

    private static func request(_ id: String, _ content: UNNotificationContent, minutes: Int) -> UNNotificationRequest {
        var components = DateComponents()
        components.hour = minutes / 60
        components.minute = minutes % 60
        return UNNotificationRequest(
            identifier: id,
            content: content,
            trigger: UNCalendarNotificationTrigger(dateMatching: components, repeats: true)
        )
    }
}
