import Foundation

/// Keep existing first-session weights when upgrading, without asking for personal details.
enum StartingLoad: String, CaseIterable, Codable {
    case lighter = "Lighter", standard = "Standard"
    static let key = "startingLoad"
    static var current: StartingLoad {
        resolve(saved: UserDefaults.standard.string(forKey: key),
                legacy: UserDefaults.standard.string(forKey: "lifterSex"))
    }
    static func resolve(saved: String?, legacy: String?) -> StartingLoad {
        saved.flatMap(StartingLoad.init(rawValue:)) ?? (legacy == "female" ? .lighter : .standard)
    }
}

enum StarterWeights {
    static let lighterUpperFactor = 0.5
    static let lighterLowerFactor = 0.6
    /// Assisted pull-up and dip machines: the number is help, not load, so more help is the lighter start.
    static let lighterAssistFactor = 1.5

    static func weight(for exercise: ExerciseDef, load: StartingLoad = .current) -> Double {
        let base = exercise.starterWeight
        guard base > 0, load == .lighter else { return base }
        if exercise.equipment == "assistedPullup" { return base * lighterAssistFactor }
        let factor = isLowerBody(exercise.muscle) ? lighterLowerFactor : lighterUpperFactor
        var weight = base * factor
        // Never lighter than the empty bar: that is as light as a barbell gets.
        if let bar = barWeight(exercise.equipment), bar > 0 { weight = max(weight, bar) }
        return weight
    }

    /// Legs, lower back and abs scale less than arms, chest, back and shoulders.
    static func isLowerBody(_ muscle: Muscle) -> Bool {
        switch muscle {
        case .quads, .hamstrings, .glutes, .calves, .lowerBack, .abs: return true
        default: return false
        }
    }

    private static func barWeight(_ equipment: String) -> Double? {
        if equipment == "trapBar" { return Plates.barWeight }
        return Plates.bar(forEquipment: equipment)
    }
}
