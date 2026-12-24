import Foundation

/// Activities shared by phone logging and Apple Health.
enum CardioKind: String, CaseIterable, Codable {
    case run, walk, cycle, elliptical, stairs, hike, row, swim, hiit, other

    var title: String {
        switch self {
        case .run: return "Run"
        case .walk: return "Walk"
        case .cycle: return "Ride"
        case .elliptical: return "Elliptical"
        case .stairs: return "Stairs"
        case .hike: return "Hike"
        case .row: return "Row"
        case .swim: return "Swim"
        case .hiit: return "Intervals"
        case .other: return "Cardio"
        }
    }

    var symbol: String {
        switch self {
        case .run: return "figure.run"
        case .walk: return "figure.walk"
        case .cycle: return "figure.outdoor.cycle"
        case .elliptical: return "figure.elliptical"
        case .stairs: return "figure.stair.stepper"
        case .hike: return "figure.hiking"
        case .row: return "figure.rower"
        case .swim: return "figure.pool.swim"
        case .hiit: return "figure.highintensity.intervaltraining"
        case .other: return "heart.circle"
        }
    }
}

/// Whether cardio counts toward the weekly goal and streak. On unless turned off.
enum CardioSetting {
    static let key = "cardioCountsTowardGoal"
}

/// "2 lifts + 1 cardio", for the week card.
enum WeekText {
    static func breakdown(lifts: Int, cardio: Int) -> String {
        let liftText = "\(lifts) lift\(lifts == 1 ? "" : "s")"
        return cardio > 0 ? "\(liftText) + \(cardio) cardio" : liftText
    }
}

struct CardioItem: Identifiable, Codable, Equatable {
    let id: UUID
    let date: Date
    let kind: CardioKind
    let minutes: Double
    let miles: Double?

    var calories: Int?
    var local = false
    var isRun: Bool { kind == .run }

    var title: String {
        if let miles, miles > 0 { return "\(kind.title) · \(Units.distance(miles: miles, short: true))" }
        return kind.title
    }

    var durationText: String {
        let total = Int((minutes * 60).rounded())
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}

/// Wall-clock timestamps keep the timer accurate across sleep and process termination.
struct CardioTimer: Codable, Equatable {
    var kind: CardioKind
    var start: Date
    var end: Date?

    func seconds(at now: Date) -> Int { max(0, Int((end ?? now).timeIntervalSince(start))) }
}

struct CardioJournal: Codable {
    var timer: CardioTimer?
    var entries: [CardioItem] = []

    static func load(from file: URL) throws -> Self {
        do { return try JSONDecoder().decode(Self.self, from: Data(contentsOf: file)) }
        catch CocoaError.fileReadNoSuchFile { return Self() }
    }

    func save(to file: URL?) throws {
        guard let file else { return } // Demo data is in memory only.
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        #if os(iOS)
        try JSONEncoder().encode(self).write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        #else
        try JSONEncoder().encode(self).write(to: file, options: .atomic)
        #endif
    }

    func merged(with imported: [CardioItem]) -> [CardioItem] {
        // Resolve app entries first, even if a Watch started slightly earlier.
        let owned = CardioItem.distinct(entries)
        let ids = Set(owned.map(\.id))
        let extra = CardioItem.distinct(imported.filter { item in
            !ids.contains(item.id) && !owned.contains { $0.matches(item) }
        })
        return (owned + extra).sorted { $0.date > $1.date }
    }
}

extension CardioItem {
    var validTrainingEntry: Bool {
        local && abs(date.timeIntervalSince1970) < 10_000_000_000 &&
        (1.0 / 60...1440).contains(minutes) &&
        (miles.map { $0 > 0 && $0 <= 10000 } ?? true) &&
        (calories.map { (1...100000).contains($0) } ?? true)
    }

    /// A restore and a later iCloud delivery may describe one session. Pick the
    /// same representative on each phone, regardless of arrival order.
    static func distinct(_ rows: [Self]) -> [Self] {
        var seen = Set<UUID>()
        var result = [Self]()
        for row in rows.sorted(by: {
            $0.date == $1.date ? $0.id.uuidString < $1.id.uuidString : $0.date > $1.date
        }) {
            guard seen.insert(row.id).inserted else { continue }
            let recent = result.reversed().prefix { $0.date.timeIntervalSince(row.date) <= 120 }
            if !recent.contains(where: { $0.matches(row) }) { result.append(row) }
        }
        return result
    }

    /// Allow for slightly different start/stop taps on a watch or gym console.
    func matches(_ other: CardioItem) -> Bool {
        if id == other.id { return true }
        guard kind == other.kind else { return false }
        let tolerance = min(120, min(minutes, other.minutes) * 12)
        return abs(date.timeIntervalSince(other.date)) <= tolerance &&
            abs(date.addingTimeInterval(minutes * 60).timeIntervalSince(
                other.date.addingTimeInterval(other.minutes * 60))) <= tolerance
    }

    static func entry(kind: CardioKind, end: Date, seconds: Int, distance: String,
                      kilometers: Bool, calories: String) -> CardioItem? {
        guard seconds > 0, seconds <= 86400 else { return nil }
        let value = Double(distance.replacingOccurrences(of: ",", with: "."))
        let energy = Int(calories)
        guard distance.isEmpty || (value.map { $0 > 0 && $0 <= 10000 } ?? false),
              calories.isEmpty || (energy.map { (1...100000).contains($0) } ?? false) else { return nil }
        return CardioItem(id: UUID(), date: end.addingTimeInterval(-Double(seconds)), kind: kind,
                          minutes: Double(seconds) / 60, miles: value.map { kilometers ? $0 / 1.609344 : $0 },
                          calories: energy, local: true)
    }
}
