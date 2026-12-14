import Foundation

/// The optional answer from first-run setup and Settings. It is used for one thing only: how heavy the
/// light starting guess is the first time you do an exercise. After that, your own logged sets take over.
enum LifterSex: String, CaseIterable, Codable {
    case unspecified, female, male

    var title: String {
        switch self {
        case .unspecified: return "Prefer not to say"
        case .female: return "Female"
        case .male: return "Male"
        }
    }
}

enum LifterProfile {
    static let sexKey = "lifterSex"

    /// Kept on this iPhone only, in the app's settings. Not synced, not exported, never sent anywhere.
    static var sex: LifterSex {
        get { LifterSex(rawValue: UserDefaults.standard.string(forKey: sexKey) ?? "") ?? .unspecified }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: sexKey) }
    }
}

/// First-time weights. The catalog's `starterWeight` values are deliberately light guesses for a
/// beginner man. With "Female" picked they are scaled down, more for upper body than for legs,
/// in line with common beginner strength standards (women's upper-body numbers run about half of
/// men's, lower-body about 60 to 65%). We use the lighter end on purpose: starting light and
/// going up next time is fine, starting too heavy is not. "Male" and "Prefer not to say" keep
/// the catalog values, so nothing changes for anyone who skips the question.
enum StarterWeights {
    static let femaleUpperFactor = 0.5
    static let femaleLowerFactor = 0.6
    /// Assisted pull-up and dip machines: the number is help, not load, so more help is the lighter start.
    static let femaleAssistFactor = 1.5

    static func weight(for exercise: ExerciseDef, sex: LifterSex = LifterProfile.sex) -> Double {
        let base = exercise.starterWeight
        guard base > 0, sex == .female else { return base }
        if exercise.equipment == "assistedPullup" { return base * femaleAssistFactor }
        let factor = isLowerBody(exercise.muscle) ? femaleLowerFactor : femaleUpperFactor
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
