import Foundation

/// Everything the app can count, and nothing else can be sent. Each is something you did in the app, with rough
/// numbers. Weights, reps, exercise names, notes, gyms and anything from Apple Health have no place here.
enum UsageEvent: Equatable {
    /// At most once a day.
    case opened
    case setupFinished(routine: String, daysPerWeek: Int)
    case workoutStarted(quick: Bool)
    case workoutFinished(sets: Int, minutes: Int)
    case workoutDiscarded
    case exerciseSwapped
    case machineMissing
    case cardioLogged

    var name: String {
        switch self {
        case .opened: "App.opened"
        case .setupFinished: "Setup.finished"
        case .workoutStarted: "Workout.started"
        case .workoutFinished: "Workout.finished"
        case .workoutDiscarded: "Workout.discarded"
        case .exerciseSwapped: "Workout.exerciseSwapped"
        case .machineMissing: "Workout.machineMissing"
        case .cardioLogged: "Cardio.logged"
        }
    }

    var details: [String: String] {
        switch self {
        case .setupFinished(let routine, let days):
            // Only the built-in routines have a name worth counting.
            ["Setup.routine": Presets.all.contains { $0.id == routine } ? routine : "other", "Setup.daysPerWeek": "\(days)"]
        case .workoutStarted(let quick):
            ["Workout.length": quick ? "20 minutes" : "full"]
        case .workoutFinished(let sets, let minutes):
            ["Workout.sets": Self.range(sets, [5, 10, 15, 20, 30]), "Workout.minutes": Self.range(minutes, [15, 30, 45, 60, 90])]
        case .opened, .workoutDiscarded, .exerciseSwapped, .machineMissing, .cardioLogged:
            [:]
        }
    }

    /// "10-14" rather than 12: enough to see how long workouts are, not enough to recognise one.
    static func range(_ value: Int, _ steps: [Int]) -> String {
        guard let next = steps.firstIndex(where: { value < $0 }) else { return "\(steps[steps.count - 1])+" }
        return "\(next == 0 ? 0 : steps[next - 1])-\(steps[next] - 1)"
    }
}

/// One count on its way to TelemetryDeck, in the shape its ingest API v2 reads.
struct UsageSignal: Codable, Equatable {
    var appID: String
    var clientUser: String
    var type: String
    var receivedAt: String
    var payload: [String: String]

    init(_ event: UsageEvent, appID: String, user: String, date: Date, app: String, system: String) {
        self.appID = appID
        clientUser = user
        type = event.name
        receivedAt = ISO8601DateFormatter().string(from: date)
        payload = event.details.merging(["App.version": app, "App.system": system]) { own, _ in own }
    }
}
