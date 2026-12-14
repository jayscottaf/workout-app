import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

// The on-device coach on the finish screen. The rules in Core/CoachBrief.swift decide what is true and what
// comes next; Apple's on-device model (iPhone 15 Pro and newer with Apple Intelligence on) only rewords it.
// Nothing leaves the phone. On phones without Apple Intelligence there is no coach card at all.
// Launch with "-coachPreview" to see the card in the simulator, using the rule-based words.

enum AICoach {
    static let settingKey = "coachVerdict"
    static let preview = ProcessInfo.processInfo.arguments.contains("-coachPreview")

    /// Apple Intelligence is on and ready on this phone (or the preview is on).
    static var isAvailable: Bool {
        if preview { return true }
        // Demo screenshots and baseline UI tests use the standard summary on every device.
        if ProcessInfo.processInfo.arguments.contains("-demoData") { return false }
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            return SystemLanguageModel.default.isAvailable
        }
        #endif
        return false
    }

    /// The model can reword the verdict. The next target always comes from the planner.
    /// Falls back to the rules' own words for any part the model gets wrong; nil when there is nothing to say.
    static func brief(for input: CoachBrief.Input) async -> CoachBrief.Brief? {
        guard let rules = CoachBrief.brief(input) else { return nil }
        if preview { return rules }
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *), SystemLanguageModel.default.isAvailable {
            let facts = CoachBrief.facts(input, brief: rules)
            if let reply = await reword(facts: facts) {
                return CoachBrief.checked(reply, rules: rules)
            }
        }
        #endif
        return rules
    }

    #if canImport(FoundationModels)
    @available(iOS 26.0, *)
    @Generable
    struct Reply {
        @Guide(description: "Two short sentences on how this workout went, under 40 words, using only the facts given.")
        var verdict: String
    }

    static let instructions = """
        You are the coach inside Next Up, a workout log app. After each workout you write a very short verdict.
        Sound like a calm friend who lifts: warm, plain words, specific. Encourage, never nag or guilt. \
        No exclamation marks, no emojis, no medical, injury or diet advice.
        Use only the facts you are given. Never invent, round or change a number. \
        Describe only the completed workout. Do not suggest targets or advice.
        """

    @available(iOS 26.0, *)
    private static func reword(facts: String) async -> String? {
        let session = LanguageModelSession(instructions: instructions)
        let prompt = """
            \(facts)

            Write the verdict in two short sentences for this lifter.
            """
        do {
            let response = try await session.respond(to: prompt, generating: Reply.self,
                                                     options: GenerationOptions(temperature: 0.4))
            return response.content.verdict
        } catch {
            return nil
        }
    }
    #endif
}

/// "Not now" on a balance gap: that muscle stays quiet for 30 days.
enum CoachGapSnooze {
    static let key = "coachGapSnoozed"
    static let days = 30.0

    /// Muscles snoozed until a date still ahead of `now`, from the saved "muscle:time;muscle:time" text.
    static func snoozed(_ raw: String, now: Date = Date()) -> Set<String> {
        Set(raw.split(separator: ";").compactMap { item in
            let parts = item.split(separator: ":")
            guard parts.count == 2, let until = Double(parts[1]), until > now.timeIntervalSince1970 else { return nil }
            return String(parts[0])
        })
    }

    static func adding(_ muscle: Muscle, to raw: String, now: Date = Date()) -> String {
        let kept = raw.split(separator: ";").filter { !$0.hasPrefix(muscle.rawValue + ":") }.map(String.init)
        let until = Int(now.timeIntervalSince1970 + days * 86_400)
        return (kept + ["\(muscle.rawValue):\(until)"]).joined(separator: ";")
    }
}

// MARK: - from saved workouts

extension CoachBrief {
    /// The coach's input for a saved workout. `workouts` is every workout (for last time); `gyms` gives machine settings.
    static func input(for workout: Workout, workouts: [Workout], gyms: [Gym],
                      rangeOverrides: [String: ClosedRange<Int>]) -> Input {
        let gym = gyms.first { $0.id == workout.gymID }
        let plans = Store.summaryPlans(workout, workouts: workouts, gym: gym?.info, rangeOverrides: rangeOverrides)
        let earlier = History(Store.finished(workouts).filter { $0.id != workout.id && $0.startedAt < workout.startedAt }.map(\.record))
        let equipment = Dictionary(gyms.flatMap(\.items).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let exercises = workout.sortedEntries.map { entry -> Exercise in
            let def = entry.exercise
            let plan = plans.first { $0.historyKey == entry.historyKey }
            let machine = entry.equipmentID.flatMap { equipment[$0] }
            let isMachine = machine?.type?.category == .machine
            let smith = def?.equipment == "smith" ? (entry.barWeight ?? machine?.barWeight ?? Plates.smithBarWeight) : nil
            return Exercise(exerciseID: entry.exerciseID, name: entry.name, sets: entry.record.sets,
                            earlier: earlier.sessions(for: entry.historyKey), range: plan?.range ?? entry.range,
                            start: plan?.start ?? entry.start, timed: entry.isTimed,
                            assisted: def?.isAssisted ?? false,
                            machine: isMachine ? (machine?.name ?? entry.equipmentName) : "",
                            settings: machine?.notes ?? "", smithBar: smith, next: plan?.suggestion)
        }
        return Input(title: workout.title, gymName: workout.gymName, date: workout.endedAt ?? workout.startedAt,
                     minutes: workout.durationMinutes, exercises: exercises)
    }
}

extension WorkoutShareText {
    static func make(_ workout: Workout, input: CoachBrief.Input, includePrevious: Bool = false) -> String {
        let exercises = input.exercises.map {
            Exercise(name: $0.name, sets: $0.sets, timed: $0.timed, range: $0.range, lastTime: includePrevious ? $0.last?.sets : nil, settings: "", assisted: $0.assisted)
        }
        // Keep private machine notes and the gym name out of the share sheet.
        let shareable = input.exercises.map { exercise in
            var copy = exercise
            copy.settings = ""
            copy.machine = ""
            return copy
        }
        return make(title: input.title, date: workout.startedAt, gymName: "", minutes: input.minutes,
                    exercises: exercises, nextTime: includePrevious ? CoachBrief.tip(shareable) : "")
    }
}
