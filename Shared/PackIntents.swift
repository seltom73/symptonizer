import AppIntents
import SwiftData
import WidgetKit

// Packungs-Zähler ohne die App zu öffnen: Widget-Knöpfe, Kurzbefehle, Action-Taste, Siri.

struct AddPackIntent: AppIntent {
    static var title: LocalizedStringResource = "Zigarettenpackung zählen"
    static var description = IntentDescription("Zählt eine angebrochene Zigarettenpackung für heute, mit Uhrzeit.")
    static var openAppWhenRun = false

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let context = SharedStore.container.mainContext
        let count = SharedStore.changePacks(by: 1, in: context)
        WidgetCenter.shared.reloadAllTimelines()
        return .result(dialog: "Heute \(count) \(count == 1 ? "Packung" : "Packungen").")
    }
}

struct RemovePackIntent: AppIntent {
    static var title: LocalizedStringResource = "Zigarettenpackung zurücknehmen"
    static var description = IntentDescription("Nimmt die zuletzt gezählte Packung von heute zurück.")
    static var openAppWhenRun = false

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let context = SharedStore.container.mainContext
        let count = SharedStore.changePacks(by: -1, in: context)
        WidgetCenter.shared.reloadAllTimelines()
        return .result(dialog: "Heute \(count) \(count == 1 ? "Packung" : "Packungen").")
    }
}
