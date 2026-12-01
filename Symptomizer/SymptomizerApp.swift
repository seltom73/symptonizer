import SwiftUI
import SwiftData
import UserNotifications
import AppIntents
import WidgetKit

@main
struct SymptomizerApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @Environment(\.scenePhase) private var scenePhase

    init() {
        Migration.run(in: SharedStore.container.mainContext)
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
        }
        .modelContainer(SharedStore.container)
        .onChange(of: scenePhase) {
            guard scenePhase == .active else { return }
            Task { await Health.refresh(in: SharedStore.container.mainContext) }
            WidgetCenter.shared.reloadAllTimelines()
        }
    }
}

struct ContentView: View {
    var body: some View {
        TabView {
            TodayView()
                .tabItem { Label("Heute", systemImage: "square.and.pencil") }
            HistoryView()
                .tabItem { Label("Verlauf", systemImage: "chart.xyaxis.line") }
            InsightsView()
                .tabItem { Label("Muster", systemImage: "sparkle.magnifyingglass") }
            SettingsView()
                .tabItem { Label("Mehr", systemImage: "ellipsis.circle") }
        }
    }
}

// MARK: - Antworten auf die Morgen-Mitteilung

final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        Task { @MainActor in Reminder.registerCategories() }
        return true
    }

    /// Mitteilung auch zeigen, wenn die App offen ist.
    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }

    /// „Alkohol gestern?“ direkt aus der Mitteilung beantwortet: beim Vortag speichern.
    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                didReceive response: UNNotificationResponse) async {
        let id = response.actionIdentifier
        guard id.hasPrefix(Reminder.actionPrefix),
              let raw = Int(id.dropFirst(Reminder.actionPrefix.count)),
              let level = AlcoholLevel(rawValue: raw) else { return }
        let delivered = response.notification.date
        await MainActor.run {
            let cal = Calendar.current
            guard let yesterday = cal.date(byAdding: .day, value: -1, to: cal.startOfDay(for: delivered)) else { return }
            let context = SharedStore.container.mainContext
            let e = SharedStore.entry(for: yesterday, in: context, create: true)
            e?.alcoholLevel = level.rawValue
            try? context.save()
        }
    }
}

// MARK: - Kurzbefehle (Action-Taste, Siri, Spotlight)

struct SymptomizerShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: AddPackIntent(),
            phrases: ["Packung in \(.applicationName) zählen", "Neue Packung mit \(.applicationName)"],
            shortTitle: "+1 Packung",
            systemImageName: "smoke"
        )
        AppShortcut(
            intent: RemovePackIntent(),
            phrases: ["Packung in \(.applicationName) zurücknehmen"],
            shortTitle: "Packung zurück",
            systemImageName: "arrow.uturn.backward"
        )
    }
}
