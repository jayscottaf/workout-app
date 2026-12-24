import Foundation

/// Your routine: the days and their exercises. Saved on the phone, kept in iCloud by SettingsSync and shared with the planning rules.
@MainActor
final class RoutineStore: ObservableObject {
    static let shared = RoutineStore()
    private static let key = "routineDays"
    private static let earlierKey = "routineBeforeSync"

    /// Sample-data runs (screenshots and UI tests) always start from the original three days and save nothing.
    private let demo = ProcessInfo.processInfo.arguments.contains("-demoData")

    @Published var days: [DayType] {
        didSet {
            guard days != oldValue else { return }
            Routine.days = days
            if !demo, let data = try? JSONEncoder().encode(days) {
                UserDefaults.standard.set(data, forKey: RoutineStore.key)
            }
            // The Watch shows the next day too.
            WatchLink.shared.push()
        }
    }

    private init() {
        var saved: [DayType] = []
        if !demo, let data = UserDefaults.standard.data(forKey: RoutineStore.key) {
            saved = (try? JSONDecoder().decode([DayType].self, from: data)) ?? []
        }
        days = saved.isEmpty ? Presets.classic.days : saved
        Routine.days = days
    }

    /// Which ready-made routine this is, if it has not been changed.
    var preset: RoutinePreset? { Presets.all.first { $0.days == days } }

    func use(_ preset: RoutinePreset) { days = preset.days }

    /// The days this iPhone had before your routine arrived from iCloud, if they were your own and differ.
    var earlierDays: [DayType]? {
        guard let data = UserDefaults.standard.data(forKey: Self.earlierKey),
              let saved = try? JSONDecoder().decode([DayType].self, from: data), !saved.isEmpty, saved != days else { return nil }
        return saved
    }

    /// Kept only when it is not a ready-made routine: those are one tap away anyway.
    func keepEarlier(_ old: [DayType]) {
        guard !Presets.all.contains(where: { $0.days == old }), let data = try? JSONEncoder().encode(old) else { return }
        UserDefaults.standard.set(data, forKey: Self.earlierKey)
    }

    func restoreEarlier(_ old: [DayType]) {
        days = old
        UserDefaults.standard.removeObject(forKey: Self.earlierKey)
    }

    func addDay() {
        days.append(DayType(title: "Day \(days.count + 1)", exercises: []))
    }
}
