import WidgetKit
import SwiftUI
import SwiftData
import AppIntents

struct PackEntry: TimelineEntry {
    let date: Date
    let packs: Int
    let lastTime: Date?
}

struct PackProvider: TimelineProvider {
    func placeholder(in context: Context) -> PackEntry {
        PackEntry(date: .now, packs: 1, lastTime: .now)
    }

    func getSnapshot(in context: Context, completion: @escaping (PackEntry) -> Void) {
        Task { @MainActor in completion(current()) }
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<PackEntry>) -> Void) {
        Task { @MainActor in
            // Um Mitternacht neu laden, damit der Zähler für den neuen Tag bei 0 beginnt.
            let midnight = Calendar.current.startOfDay(for: .now.addingTimeInterval(86_400))
            completion(Timeline(entries: [current()], policy: .after(midnight)))
        }
    }

    @MainActor
    private func current() -> PackEntry {
        let context = SharedStore.container.mainContext
        let e = SharedStore.entry(for: .now, in: context, create: false)
        return PackEntry(date: .now, packs: e?.packs ?? 0, lastTime: e?.packTimes?.max())
    }
}

struct PackWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: PackEntry

    var body: some View {
        switch family {
        case .accessoryCircular:
            Button(intent: AddPackIntent()) {
                ZStack {
                    AccessoryWidgetBackground()
                    VStack(spacing: 0) {
                        Image(systemName: "plus")
                            .font(.caption2.bold())
                        Text("\(entry.packs)")
                            .font(.title3.bold().monospacedDigit())
                    }
                }
            }
            .buttonStyle(.plain)
        case .accessoryRectangular:
            HStack {
                VStack(alignment: .leading) {
                    Text("Packungen heute").font(.caption)
                    Text("\(entry.packs)").font(.title2.bold().monospacedDigit())
                }
                Spacer()
                Button(intent: AddPackIntent()) {
                    Image(systemName: "plus.circle.fill").font(.title)
                }
                .buttonStyle(.plain)
            }
        default:
            VStack(alignment: .leading, spacing: 6) {
                Label("Packungen", systemImage: "smoke")
                    .font(.caption.bold())
                    .foregroundStyle(.secondary)
                Text("\(entry.packs)")
                    .font(.system(size: 40, weight: .bold, design: .rounded).monospacedDigit())
                    .contentTransition(.numericText(value: Double(entry.packs)))
                if let last = entry.lastTime {
                    Text("zuletzt \(last.formatted(date: .omitted, time: .shortened))")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                } else {
                    Text("heute noch keine")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                HStack(spacing: 6) {
                    Button(intent: RemovePackIntent()) {
                        Image(systemName: "arrow.uturn.backward")
                            .frame(maxHeight: .infinity)
                    }
                    .tint(.secondary)
                    .disabled(entry.packs == 0)
                    Button(intent: AddPackIntent()) {
                        Label("+1", systemImage: "plus")
                            .labelStyle(.titleOnly)
                            .font(.headline)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                    .tint(.accentColor)
                }
                .buttonStyle(.borderedProminent)
                .frame(height: 34)
            }
        }
    }
}

struct PackWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "PackWidget", provider: PackProvider()) { entry in
            PackWidgetView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("Zigarettenpackungen")
        .description("Ein Tipp pro angebrochener Packung, mit Uhrzeit.")
        .supportedFamilies([.systemSmall, .accessoryCircular, .accessoryRectangular])
    }
}

@main
struct SymptomizerWidgetBundle: WidgetBundle {
    var body: some Widget {
        PackWidget()
    }
}
