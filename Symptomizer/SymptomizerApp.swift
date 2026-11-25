import SwiftUI
import SwiftData

@main
struct SymptomizerApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
        }
        .modelContainer(for: DayEntry.self)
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
