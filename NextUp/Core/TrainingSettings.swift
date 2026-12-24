import Foundation

/// Your routine and training settings: everything that should follow you to a new iPhone.
/// The gym you are at, notification permission and what you have already seen belong to each phone and stay out.
struct TrainingSettings: Codable, Equatable {
    var days: [DayType] = Presets.classic.days
    var weeklyGoal = 3
    var cardioCounts = true
    var absEveryDays = 3
    var restSeconds = 0
    var unit: WeightUnit = .lb
    var firstWeights: StartingLoad = .standard
    var keptPairs = ""

    /// What a phone should use after reading the shared copy. `base` is what this phone last agreed with iCloud:
    /// settings you changed here since then win, everything else follows the shared copy.
    /// A phone that has never synced takes the shared copy whole, so a new phone's defaults can't replace your setup.
    static func merged(base: TrainingSettings?, local: TrainingSettings, shared: TrainingSettings) -> TrainingSettings {
        guard let base else { return shared }
        var result = shared
        func keep<Value: Equatable>(_ field: WritableKeyPath<TrainingSettings, Value>) {
            if local[keyPath: field] != base[keyPath: field] { result[keyPath: field] = local[keyPath: field] }
        }
        keep(\.days)
        keep(\.weeklyGoal)
        keep(\.cardioCounts)
        keep(\.absEveryDays)
        keep(\.restSeconds)
        keep(\.unit)
        keep(\.firstWeights)
        keep(\.keptPairs)
        return result
    }
}
