import SwiftUI
import SwiftData
import UserNotifications

struct SettingsView: View {
    @Query(sort: \DayEntry.day) private var entries: [DayEntry]

    @AppStorage("reminderOn") private var reminderOn = false
    @AppStorage("reminderMinutes") private var reminderMinutes = 21 * 60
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
                    Toggle(isOn: $reminderOn) {
                        Label("Tägliche Erinnerung", systemImage: "bell.badge")
                    }
                    if reminderOn {
                        DatePicker("Uhrzeit", selection: reminderTime, displayedComponents: .hourAndMinute)
                    }
                    if permissionDenied {
                        Text("Mitteilungen sind nicht erlaubt. Du kannst sie in den iPhone-Einstellungen unter „Mitteilungen“ für diese App einschalten.")
                            .font(.footnote)
                            .foregroundStyle(.orange)
                    }
                } footer: {
                    Text("Am besten jeden Abend zur gleichen Zeit, das dauert etwa eine Minute.")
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
                    Text("Skala: 0 = keine Beschwerden, 10 = sehr stark, bei allen Beschwerden in derselben Richtung.")
                }
                .font(.footnote)
                .foregroundStyle(.secondary)
            }
            .navigationTitle("Mehr")
            .onChange(of: reminderOn) { updateReminder() }
            .onChange(of: reminderMinutes) { updateReminder() }
        }
    }

    private var reminderTime: Binding<Date> {
        Binding(
            get: {
                Calendar.current.date(bySettingHour: reminderMinutes / 60,
                                      minute: reminderMinutes % 60,
                                      second: 0, of: .now) ?? .now
            },
            set: { newValue in
                let c = Calendar.current.dateComponents([.hour, .minute], from: newValue)
                reminderMinutes = (c.hour ?? 21) * 60 + (c.minute ?? 0)
            }
        )
    }

    private func updateReminder() {
        let on = reminderOn
        let minutes = reminderMinutes
        Task {
            let granted = await Reminder.update(on: on, minutes: minutes)
            permissionDenied = on && !granted
        }
    }

    private func exportFile() -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("Symptomizer.csv")
        // BOM, damit Excel die Umlaute richtig erkennt
        let text = "\u{FEFF}" + Analysis.csv(entries)
        try? text.data(using: .utf8)?.write(to: url, options: .atomic)
        return url
    }
}

@MainActor
enum Reminder {
    static let identifier = "daily-entry-reminder"

    /// Plant die tägliche Erinnerung neu. Gibt zurück, ob Mitteilungen erlaubt sind.
    static func update(on: Bool, minutes: Int) async -> Bool {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [identifier])
        guard on else { return true }

        let granted = (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
        guard granted else { return false }

        let content = UNMutableNotificationContent()
        content.title = "Symptomizer"
        content.body = "Eine Minute für heute: Wie ging es dir?"
        content.sound = .default

        var components = DateComponents()
        components.hour = minutes / 60
        components.minute = minutes % 60

        let request = UNNotificationRequest(
            identifier: identifier,
            content: content,
            trigger: UNCalendarNotificationTrigger(dateMatching: components, repeats: true)
        )
        try? await center.add(request)
        return true
    }
}
