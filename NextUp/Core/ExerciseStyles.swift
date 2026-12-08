import Foundation

/// Where in the movement an exercise is hardest, or what position it puts you in. Two exercises with the
/// same pattern but a different style work the muscle differently enough to pair on one day
/// (barbell curl and preacher curl), so they are not called "the same job". Same pattern and same style
/// (barbell curl and dumbbell curl, barbell row and T-bar row) still is.
///
/// Patterns stay as they are: they still pick the closest swap for an exercise.
enum ExerciseStyle {
    /// The default style of every pattern. Exercises not listed in `styles` have it.
    static let main = "main"

    struct Info: Equatable {
        /// "preacher curls", for "both preacher curls for biceps".
        var name: String
        /// What this style does differently, short: "arm braced in front, hardest at the bottom; more short head and brachialis".
        var focus: String
    }

    static func key(of exercise: ExerciseDef) -> String { styles[exercise.id] ?? main }

    /// Name and focus of the exercise's style, if its pattern has more than one style.
    static func info(of exercise: ExerciseDef) -> Info? { infos["\(exercise.pattern)/\(key(of: exercise))"] }

    /// "Pairs well with Barbell curl. This one: … Barbell curl: …" when
    /// the two share a movement but not a style. Nil when they are not that kind of pair.
    static func difference(_ a: ExerciseDef, _ b: ExerciseDef) -> String? {
        guard a.id != b.id, a.muscle == b.muscle, a.pattern == b.pattern, key(of: a) != key(of: b),
              let infoA = info(of: a), let infoB = info(of: b) else { return nil }
        return "Pairs well with \(b.name). This one: \(infoA.focus). \(b.name): \(infoB.focus)."
    }

    /// The first earlier exercise that pairs with `exercise` this way, and how they differ.
    static func pairing(_ exercise: ExerciseDef, among others: [ExerciseDef]) -> (other: ExerciseDef, text: String)? {
        for other in others {
            if let text = difference(exercise, other) { return (other, text) }
        }
        return nil
    }

    // MARK: - Table

    /// Style of each exercise that is not its pattern's main style.
    static let styles: [String: String] = {
        var table: [String: String] = [:]
        func set(_ style: String, _ ids: [String]) { for id in ids { table[id] = style } }

        // Biceps curls. Main: standing or seated with arms at the sides.
        set("front", ["bb_preacher", "ez_preacher", "db_preacher", "cable_preacher", "preacher", "machine_curl",
                      "one_arm_machine_curl", "spider_curl", "ez_spider_curl", "concentration_curl"])
        set("behind", ["incline_db_curl", "bayesian_curl", "drag_curl"])
        set("overhead", ["high_cable_curl"])
        // Hammer and reverse curls. Main: neutral grip.
        set("reverse", ["reverse_curl", "ez_reverse_curl", "cable_reverse_curl"])
        set("front", ["preacher_hammer"])

        // Chest flys. Main: cables and machines, even pull all the way.
        set("free", ["db_fly"])
        set("upper", ["cable_fly_low", "incline_cable_fly", "incline_db_fly"])
        set("lower", ["cable_fly_high", "decline_db_fly"])

        // Triceps. Main pushdown / overhead.
        set("kickback", ["cable_kickback", "db_kickback"])
        set("lying", ["skullcrusher", "ez_skullcrusher", "db_skullcrusher", "cable_skullcrusher", "incline_skullcrusher", "tate_press"])

        // Shoulders. Main lateral raise: free weights, hardest at the top.
        set("cable", ["cable_lateral", "cable_lateral_two", "cable_y_raise", "lean_lateral", "incline_lateral", "machine_lateral"])
        set("partials", ["partial_lateral"])
        // Rear delts. Main: fly or raise with straight-ish arms.
        set("pull", ["face_pull", "rope_face_pull_high", "rear_delt_row", "cable_rear_delt_row"])

        // Rows. Main: bent over with nothing under the chest, so the lower back holds you.
        set("supported", ["cable_row", "chest_supported_row", "machine_row"])
        set("high", ["high_cable_row", "machine_row_high"])

        // Legs. Main squat: free weights or body weight.
        set("press", ["leg_press", "narrow_leg_press", "one_leg_press", "wide_leg_press"])
        set("machine", ["hack_squat", "pendulum_squat", "smith_squat", "smith_front_squat", "belt_squat", "reverse_hack"])
        set("side", ["lateral_lunge"])
        set("bodyweight", ["sissy_squat", "reverse_nordic", "spanish_squat"])
        set("seated", ["seated_leg_curl"])
        set("bodyweight", ["nordic_curl", "ghd_curl", "ball_leg_curl", "slider_leg_curl"])
        set("seated", ["seated_calf"])
        set("shin", ["tib_raise"])

        // Glutes and lower back.
        set("power", ["kb_swing", "hang_clean", "power_clean"])
        set("cable", ["cable_pull_through"])
        set("reverse", ["reverse_hyper"])
        set("hold", ["bird_dog", "superman"])

        // Abs.
        set("brace", ["ab_wheel", "dead_bug", "hollow_rock", "stir_pot"])
        set("side", ["db_side_bend", "oblique_crunch_cable", "side_crunch", "side_plank_dip"])
        set("anti", ["pallof_press"])
        return table
    }()

    /// Keyed "pattern/style". Patterns with only one style have no entry.
    static let infos: [String: Info] = [
        "curl/main": Info(name: "standing curls", focus: "arms at your sides, heaviest weight, hardest mid-range; works both biceps heads evenly"),
        "curl/front": Info(name: "preacher-style curls", focus: "arm braced in front, no swinging, hardest near the bottom; more short head and brachialis"),
        "curl/behind": Info(name: "arms-back curls", focus: "arm behind the body for a deep stretch; more long head"),
        "curl/overhead": Info(name: "high cable curls", focus: "arms up high, hardest at the squeeze; more short head"),
        "hammer/main": Info(name: "hammer curls", focus: "thumbs up; brachialis and forearm"),
        "hammer/reverse": Info(name: "reverse curls", focus: "palms down; mostly forearm (brachioradialis) and brachialis"),
        "hammer/front": Info(name: "preacher hammer curls", focus: "arm braced in front, thumbs up; brachialis, hardest near the bottom"),

        "fly/main": Info(name: "cable or machine flys", focus: "even pull all the way, hardest when the hands meet; middle chest"),
        "fly/free": Info(name: "dumbbell flys", focus: "hardest at the bottom stretch, easy at the top; middle chest"),
        "fly/upper": Info(name: "low-to-high flys", focus: "arms sweep upward; upper chest"),
        "fly/lower": Info(name: "high-to-low flys", focus: "arms sweep downward; lower chest"),

        "tri_ext/main": Info(name: "pushdowns", focus: "elbows at your sides, heavy; outer heads"),
        "tri_ext/kickback": Info(name: "kickbacks", focus: "arm behind you, hardest at full lockout; light weight, all three heads at the squeeze"),
        "tri_oh/main": Info(name: "overhead extensions", focus: "arms fully overhead for the deepest stretch; most long head"),
        "tri_oh/lying": Info(name: "skull crushers", focus: "lying, arms over your face, heavier; long head and outer heads"),

        "lateral/main": Info(name: "lateral raises", focus: "free weight, hardest at the top; side delts"),
        "lateral/cable": Info(name: "cable or machine lateral raises", focus: "pulls hardest at the bottom where dumbbells are easy; side delts"),
        "lateral/partials": Info(name: "lateral raise partials", focus: "short reps at the bottom, often after full raises; side delts"),
        "rear/main": Info(name: "rear delt flys", focus: "arms nearly straight, out to the sides; rear delts"),
        "rear/pull": Info(name: "face pulls and rear delt rows", focus: "elbows bent and pulling back; rear delts plus upper back and rotator cuff"),

        "row/main": Info(name: "bent-over rows", focus: "free, bent over, heavy; lower back holds you still"),
        "row/supported": Info(name: "supported rows", focus: "chest or seat takes the lower back out; all the effort goes to the back"),
        "row/high": Info(name: "high rows", focus: "pulling from up high, elbows wide; upper back and rear delts more than lats"),

        "squat/main": Info(name: "free squats", focus: "free weight; you balance the load, more core and hips"),
        "squat/press": Info(name: "leg presses", focus: "back supported, no balance needed; easy to push quads hard"),
        "squat/machine": Info(name: "machine squats", focus: "guided path, back supported, upright; quads"),
        "lunge/main": Info(name: "lunges and split squats", focus: "one leg forward; quads and glutes"),
        "lunge/side": Info(name: "side lunges", focus: "stepping out to the side; inner thighs and glutes"),
        "knee_ext/main": Info(name: "leg extensions", focus: "machine, hardest at the top; quads, rectus femoris"),
        "knee_ext/bodyweight": Info(name: "bodyweight knee extensions", focus: "body weight, hardest deep in the bend; quads at a stretch"),
        "knee_flex/main": Info(name: "lying or standing leg curls", focus: "hip straight; hamstrings at a shorter length"),
        "knee_flex/seated": Info(name: "seated leg curls", focus: "hip bent so the hamstrings work stretched"),
        "knee_flex/bodyweight": Info(name: "bodyweight leg curls", focus: "body weight, hard on the way down; hamstrings and knee health"),
        "calf/main": Info(name: "standing calf raises", focus: "knee straight; gastrocnemius, the visible upper calf"),
        "calf/seated": Info(name: "seated calf raises", focus: "knee bent; soleus, the lower calf underneath"),
        "calf/shin": Info(name: "tibialis raises", focus: "toes up; the front of the shin, not the calf"),

        "hinge/main": Info(name: "hip hinges", focus: "heavy, slow hinge at the hips; glutes, hamstrings and back"),
        "hinge/power": Info(name: "explosive hip drives", focus: "fast and explosive; power more than size"),
        "hinge/cable": Info(name: "pull-throughs", focus: "cable from behind, light; glutes at the lockout"),
        "back_ext/main": Info(name: "back extensions", focus: "upper body moves; lower back or glutes"),
        "back_ext/reverse": Info(name: "reverse hypers", focus: "legs move, upper body still; glutes and lower back, easy on the spine"),
        "back_ext/hold": Info(name: "back holds", focus: "body weight hold; lower back endurance and balance"),

        "abs_flex/main": Info(name: "crunches", focus: "curling the trunk; upper abs"),
        "abs_flex/brace": Info(name: "bracing moves", focus: "keeping the trunk still while limbs move; deep abs and core strength"),
        "abs_rot/main": Info(name: "twists", focus: "rotating the trunk; obliques"),
        "abs_rot/side": Info(name: "side bends", focus: "bending sideways; obliques and side of the waist"),
        "abs_rot/anti": Info(name: "anti-rotation presses", focus: "resisting a twist; obliques and deep core"),
    ]
}
