import Foundation
import SwiftData

// Wird von der App und vom Widget gemeinsam benutzt.

// MARK: - Gespeicherter Tageseintrag

@Model
final class DayEntry {
    @Attribute(.unique) var day: Date

    // Beschwerden. Ab Version 2: Stufe 0–3 (gut · merklich · schlecht · sehr schlecht).
    // Alte Einträge (Version 1) hatten 0–10 und werden beim Start umgerechnet.
    var voice: Int
    var bloating: Int
    var diarrhea: Int
    var tension: Int
    var restlessness: Int
    var exhaustion: Int

    // Einflussfaktoren (Version 1)
    var sleepHours: Double
    var alcohol: Int          // alt: Anzahl Getränke
    var cigarettes: Int       // alt: Anzahl Zigaretten
    var coffee: Int
    var regularMeals: Bool
    var note: String

    // Neu ab Version 2. Optional, damit die bestehende Datenbank ohne Verlust weiterläuft.
    var scaleVersion: Int?       // nil = alter Eintrag (0–10), 2 = Wort-Stufen
    var symptomsRecorded: Bool?  // false = Tag existiert nur wegen Packung/Alkohol/Health
    var alcoholLevel: Int?       // nil = noch offen, 0–3 siehe AlcoholLevel
    var packs: Int?              // angebrochene Zigarettenpackungen
    var packTimes: [Date]?       // Uhrzeit jeder angebrochenen Packung
    var steps: Int?              // Schritte aus Apple Health
    var sleepState: Int?         // nil/1 = von Hand, 0 = unbekannt, 2 = Apple Health
    var habitsDone: [String]?    // Ab Version 3: IDs der abgehakten Gewohnheiten

    init(day: Date) {
        self.day = Calendar.current.startOfDay(for: day)
        self.voice = 0
        self.bloating = 0
        self.diarrhea = 0
        self.tension = 0
        self.restlessness = 0
        self.exhaustion = 0
        self.sleepHours = 0
        self.alcohol = 0
        self.cigarettes = 0
        self.coffee = 0
        self.regularMeals = true
        self.note = ""
        self.scaleVersion = 2
        self.symptomsRecorded = false
        self.alcoholLevel = nil
        self.packs = nil
        self.packTimes = nil
        self.steps = nil
        self.sleepState = SleepState.unknown.rawValue
        self.habitsDone = nil
    }

    // MARK: Bequeme Zugriffe

    var hasSymptoms: Bool { symptomsRecorded ?? true }

    var sleep: SleepState { SleepState(rawValue: sleepState ?? SleepState.manual.rawValue) ?? .manual }

    /// Schlaf in Stunden, nil wenn unbekannt.
    var sleepValue: Double? { sleep == .unknown ? nil : sleepHours }

    var alcoholValue: AlcoholLevel? { alcoholLevel.flatMap(AlcoholLevel.init(rawValue:)) }

    /// Rauchmenge in Packungen. Alte Einträge: Zigaretten / 20.
    var smokingPacks: Double? {
        if let packs { return Double(packs) }
        if scaleVersion == nil || scaleVersion == 1 { return Double(cigarettes) / 20 }
        return nil
    }
}

enum SleepState: Int {
    case unknown = 0, manual = 1, health = 2
}

// MARK: - Alkohol in Stufen

enum AlcoholLevel: Int, CaseIterable, Identifiable {
    case none = 0, few = 1, several = 2, many = 3

    var id: Int { rawValue }

    var label: String {
        switch self {
        case .none: "0"
        case .few: "1–2"
        case .several: "3–5"
        case .many: "6+"
        }
    }

    static func from(count: Int) -> AlcoholLevel {
        switch count {
        case ...0: .none
        case 1...2: .few
        case 3...5: .several
        default: .many
        }
    }
}

// MARK: - Beschwerde-Stufen

enum Level: Int, CaseIterable, Identifiable {
    case good = 0, noticeable = 1, bad = 2, veryBad = 3

    var id: Int { rawValue }

    var label: String {
        switch self {
        case .good: "gut"
        case .noticeable: "merklich"
        case .bad: "schlecht"
        case .veryBad: "sehr schlecht"
        }
    }

    var explanation: String {
        switch self {
        case .good: "fällt kaum auf"
        case .noticeable: "stört, Alltag läuft normal"
        case .bad: "schränkt deutlich ein"
        case .veryBad: "der Tag dreht sich darum"
        }
    }

    /// Umrechnung alter Werte 0–10: 0–2 gut, 3–5 merklich, 6–8 schlecht, 9–10 sehr schlecht.
    static func from(oldScale v: Int) -> Level {
        switch v {
        case ...2: .good
        case 3...5: .noticeable
        case 6...8: .bad
        default: .veryBad
        }
    }
}

// MARK: - Gemeinsame Datenbank (App und Widget)

enum SharedStore {
    static let appGroup = "group.at.seltom73.symptomizer"

    /// Ort der Datenbank: im App-Group-Ordner, falls verfügbar, sonst wie bisher.
    static var storeURL: URL {
        if let group = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup) {
            return group.appendingPathComponent("Symptomizer.store")
        }
        return URL.applicationSupportDirectory.appendingPathComponent("default.store")
    }

    static let container: ModelContainer = {
        moveOldStoreIfNeeded()
        let config = ModelConfiguration(url: storeURL)
        do {
            return try ModelContainer(for: DayEntry.self, configurations: config)
        } catch {
            fatalError("Datenbank konnte nicht geöffnet werden: \(error)")
        }
    }()

    /// Die erste Version speicherte unter Application Support/default.store.
    /// Beim ersten Start mit App Group wird die Datei einmalig in den gemeinsamen Ordner kopiert.
    private static func moveOldStoreIfNeeded() {
        let fm = FileManager.default
        let old = URL.applicationSupportDirectory.appendingPathComponent("default.store")
        let new = storeURL
        guard old != new, fm.fileExists(atPath: old.path), !fm.fileExists(atPath: new.path) else { return }
        for suffix in ["", "-shm", "-wal"] {
            let src = URL(fileURLWithPath: old.path + suffix)
            let dst = URL(fileURLWithPath: new.path + suffix)
            if fm.fileExists(atPath: src.path) {
                try? fm.copyItem(at: src, to: dst)
            }
        }
    }

    /// Eintrag für einen Tag holen, bei Bedarf anlegen.
    static func entry(for day: Date, in context: ModelContext, create: Bool) -> DayEntry? {
        let start = Calendar.current.startOfDay(for: day)
        let descriptor = FetchDescriptor<DayEntry>(predicate: #Predicate { $0.day == start })
        if let found = try? context.fetch(descriptor).first { return found }
        guard create else { return nil }
        let e = DayEntry(day: start)
        context.insert(e)
        return e
    }

    /// Packungen eines Tages ändern (+1 / −1). +1 merkt sich die Uhrzeit,
    /// −1 nimmt die zuletzt gezählte Packung zurück.
    @discardableResult
    static func changePacks(by delta: Int, day: Date = .now, at time: Date = .now, in context: ModelContext) -> Int {
        guard let e = entry(for: day, in: context, create: delta > 0) else { return 0 }
        var times = e.packTimes ?? []
        if delta > 0 {
            times.append(time)
        } else if !times.isEmpty {
            times.removeLast()
        }
        times.sort()
        let count = max(0, (e.packs ?? 0) + delta)
        e.packTimes = times
        e.packs = count
        try? context.save()
        return count
    }

    static func packs(on day: Date = .now, in context: ModelContext) -> Int {
        entry(for: day, in: context, create: false)?.packs ?? 0
    }
}
