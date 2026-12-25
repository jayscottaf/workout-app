import Combine
import Foundation
import SwiftData

/// Keeps the routine and training settings in your private iCloud with the workouts.
/// The app still reads them from this iPhone; this copies changes both ways.
@MainActor
enum SettingsSync {
    /// What this iPhone and iCloud last agreed on, and in which row.
    private struct Agreed: Codable, Equatable {
        var row: UUID
        var settings: TrainingSettings
    }

    private static let agreedKey = "settingsAgreed"
    private static var defaults: UserDefaults { .standard }
    private static let demo = ProcessInfo.processInfo.arguments.contains("-demoData")

    /// This iPhone's own settings, kept while you choose between them and the ones that arrived.
    static let replacedKey = "settingsReplaced"
    private static let establishedKey = "settingsEstablished"

    /// True while a day of the routine is being edited.
    static var paused = false

    /// Settings are saved from many screens, so this listens for any change and waits for a quiet second.
    static let localChanges = NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification)
        .debounce(for: .seconds(1), scheduler: RunLoop.main)

    static var local: TrainingSettings {
        TrainingSettings(days: RoutineStore.shared.days,
                         weeklyGoal: defaults.object(forKey: "weeklyGoal") as? Int ?? 3,
                         cardioCounts: defaults.object(forKey: CardioSetting.key) as? Bool ?? true,
                         absEveryDays: defaults.object(forKey: "absEveryDays") as? Int ?? 3,
                         restSeconds: defaults.integer(forKey: RestSetting.key),
                         unit: Units.current,
                         firstWeights: StartingLoad.current,
                         keptPairs: defaults.string(forKey: "keptPairs") ?? "")
    }

    /// Whether this iPhone was already in use when it first got settings sync. Run at launch, before anything can arrive.
    static func noteFirstLaunch(_ context: ModelContext) {
        guard defaults.object(forKey: establishedKey) == nil else { return }
        let workouts = (try? context.fetchCount(FetchDescriptor<Workout>())) ?? 0
        defaults.set(workouts > 0, forKey: establishedKey)
    }

    /// Use the settings that arrived. This iPhone's own gyms still have its old unit's weight steps.
    static func forgetReplaced(_ context: ModelContext) {
        if let saved = takeReplaced() { Store.moveStraySteps(from: saved.unit, to: Units.current, context: context) }
    }

    /// Go back to this iPhone's settings. The other one may have moved the gyms' weight steps to its unit already.
    static func bringBackReplaced(_ context: ModelContext) {
        guard let saved = takeReplaced() else { return }
        let arrived = Units.current
        apply(saved, over: local)
        Store.moveStraySteps(from: arrived, to: saved.unit, context: context)
        run(context)
    }

    private static func takeReplaced() -> TrainingSettings? {
        let saved = defaults.data(forKey: replacedKey).flatMap { try? JSONDecoder().decode(TrainingSettings.self, from: $0) }
        defaults.removeObject(forKey: replacedKey)
        return saved
    }

    static func run(_ context: ModelContext) {
        // Sample data and the temporary database never touch your settings.
        guard !demo, !paused, NextUpApp.databaseProblem == nil,
              let rows = try? context.fetch(FetchDescriptor<SavedSettings>()) else { return }
        let mine = local
        guard let shared = rows.min(by: { ($0.createdAt, $0.id.uuidString) < ($1.createdAt, $1.id.uuidString) }) else {
            // Nothing in iCloud yet. A phone still on its defaults, or in the middle of first setup, has nothing to share.
            let settingUp = !defaults.bool(forKey: WelcomeView.seenKey)
                && ((try? context.fetchCount(FetchDescriptor<Workout>())) ?? 0) == 0
            guard mine != TrainingSettings(), !settingUp, let data = try? JSONEncoder().encode(mine) else { return }
            let row = SavedSettings(data: data)
            context.insert(row)
            context.saveOrReport()
            agree(row.id, mine)
            return
        }
        // A copy this version can't read (from a newer one) is left alone.
        guard let data = shared.data, let theirs = try? JSONDecoder().decode(TrainingSettings.self, from: data),
              !theirs.days.isEmpty else { return }
        let agreed = defaults.data(forKey: agreedKey).flatMap { try? JSONDecoder().decode(Agreed.self, from: $0) }
        let base = agreed?.row == shared.id ? agreed?.settings : nil
        let result = TrainingSettings.merged(base: base, local: mine, shared: theirs)
        if base == nil, mine != result {
            // A phone set up a moment ago has shared its own row only just now, if at all. One that did so
            // over a day ago (iCloud was off until now, say) has a setup of its own.
            let own = agreed.map { agreed in
                rows.first { $0.id == agreed.row }.map { $0.createdAt < Date().addingTimeInterval(-86_400) } ?? true
            } ?? false
            if defaults.bool(forKey: establishedKey) || own {
                // In use before these arrived: ask, rather than quietly replacing its setup.
                // If an earlier question is still open, that copy is the one that is this iPhone's own.
                if defaults.data(forKey: replacedKey) == nil, let data = try? JSONEncoder().encode(mine) {
                    defaults.set(data, forKey: replacedKey)
                }
            } else if mine.unit != result.unit {
                // The gym this new iPhone made for itself is still in the other unit's steps.
                Store.convertStarterGym(from: mine.unit, to: result.unit, context: context)
            }
        }
        if result != mine { apply(result, over: mine) }
        // Set up on another iPhone already: no need for the first-run questions here.
        if base == nil { defaults.set(true, forKey: WelcomeView.seenKey) }
        var changed = false
        if result != theirs, let data = try? JSONEncoder().encode(result) {
            shared.data = data
            shared.updatedAt = Date()
            changed = true
        }
        for extra in rows where extra.id != shared.id {
            context.delete(extra)
            changed = true
        }
        if changed { context.saveOrReport() }
        agree(shared.id, result)
    }

    private static func agree(_ row: UUID, _ settings: TrainingSettings) {
        let new = Agreed(row: row, settings: settings)
        let old = defaults.data(forKey: agreedKey).flatMap { try? JSONDecoder().decode(Agreed.self, from: $0) }
        // Saving posts another settings change, so only when something is different.
        if new != old, let data = try? JSONEncoder().encode(new) { defaults.set(data, forKey: agreedKey) }
    }

    private static func apply(_ new: TrainingSettings, over old: TrainingSettings) {
        if new.weeklyGoal != old.weeklyGoal { defaults.set(new.weeklyGoal, forKey: "weeklyGoal") }
        if new.cardioCounts != old.cardioCounts { defaults.set(new.cardioCounts, forKey: CardioSetting.key) }
        if new.absEveryDays != old.absEveryDays { defaults.set(new.absEveryDays, forKey: "absEveryDays") }
        if new.restSeconds != old.restSeconds { defaults.set(new.restSeconds, forKey: RestSetting.key) }
        if new.firstWeights != old.firstWeights { defaults.set(new.firstWeights.rawValue, forKey: StartingLoad.key) }
        if new.keptPairs != old.keptPairs { defaults.set(new.keptPairs, forKey: "keptPairs") }
        // The gyms' weight steps sync by themselves. When both phones had a setup, answering the question moves the rest.
        if new.unit != old.unit { Units.current = new.unit }
        if new.days != old.days { RoutineStore.shared.days = new.days }
        WatchLink.shared.push()
    }
}
