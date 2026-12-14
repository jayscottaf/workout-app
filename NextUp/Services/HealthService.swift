import Foundation
import HealthKit

/// A cardio workout read from Apple Health: a run, walk, ride, elliptical, stairs, hike and so on.
struct CardioItem: Identifiable {
    let id: UUID
    let date: Date
    let kind: CardioKind
    let minutes: Double
    let miles: Double?

    var isRun: Bool { kind == .run }

    var title: String {
        if let miles, miles > 0 { return "\(kind.title) · \(String(format: "%.1f", miles)) mi" }
        return kind.title
    }

    var durationText: String {
        let total = Int(minutes * 60)
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}

/// Apple Health: reads cardio workouts and body weight; writes lifting sessions back.
@MainActor
final class HealthService: ObservableObject {
    @Published var cardio: [CardioItem] = []
    @Published var bodyWeight: Double?
    @Published var bodyWeightDate: Date?
    @Published var connected: Bool
    @Published var lastError: String?
    /// True when the person allowed Next Up to save workouts. Apple tells apps this, but never
    /// whether reading was allowed (a turned-off read just looks like no data).
    @Published var savingAllowed = false

    /// What the Apple Health rows should say.
    enum Access { case notConnected, nothingOn, on }

    var access: Access {
        guard connected else { return .notConnected }
        if !savingAllowed && cardio.isEmpty && bodyWeight == nil { return .nothingOn }
        return .on
    }

    /// Opens the Health app, where Health > your picture > Apps > Next Up has the switches.
    /// iOS shows its permission sheet only once, so this is the only way to change them later.
    static let healthAppURL = URL(string: "x-apple-health://")!

    // Keep screenshot and walkthrough data separate from the device's Health store.
    private let demo = ProcessInfo.processInfo.arguments.contains("-demoData")
    private let store = HKHealthStore()
    private static let connectedKey = "healthConnected"

    init() {
        connected = UserDefaults.standard.bool(forKey: Self.connectedKey)
        if !demo { checkSaving() }
    }

    private func checkSaving() {
        guard isAvailable else { savingAllowed = false; return }
        savingAllowed = store.authorizationStatus(for: HKObjectType.workoutType()) == .sharingAuthorized
    }

    var isAvailable: Bool { HKHealthStore.isHealthDataAvailable() }

    /// Everything the phone app reads, each with a use: workouts for cardio, body weight for
    /// Progress and Settings, and the distances for miles on runs, walks, rides and swims.
    /// (Heart rate and active energy are asked for by the Watch app, for its live workout screen.)
    static let readTypes: Set<HKObjectType> = [
        HKObjectType.workoutType(),
        HKQuantityType(.bodyMass),
        HKQuantityType(.distanceWalkingRunning),
        HKQuantityType(.distanceCycling),
        HKQuantityType(.distanceSwimming),
    ]
    static let shareTypes: Set<HKSampleType> = [HKObjectType.workoutType()]

    private var askedForNewTypes = false

    /// When an update adds a data type the person hasn't been asked about yet, Apple's sheet
    /// shows just the new ones. Ask once per launch, only for someone who already connected.
    private func askForNewTypesIfNeeded() async {
        guard !askedForNewTypes else { return }
        askedForNewTypes = true
        let status = try? await store.statusForAuthorizationRequest(toShare: Self.shareTypes, read: Self.readTypes)
        if status == .shouldRequest {
            try? await store.requestAuthorization(toShare: Self.shareTypes, read: Self.readTypes)
        }
    }

    /// Shows Apple's permission sheet (only the first time), then loads data.
    func connect() async {
        guard !demo else { return }
        guard isAvailable else {
            lastError = "Apple Health is not available on this device."
            return
        }
        do {
            try await store.requestAuthorization(toShare: Self.shareTypes, read: Self.readTypes)
            connected = true
            UserDefaults.standard.set(true, forKey: Self.connectedKey)
            lastError = nil
            await refresh()
        } catch {
            lastError = error.localizedDescription
        }
    }

    func refresh() async {
        guard !demo, connected, isAvailable else { return }
        await askForNewTypesIfNeeded()
        checkSaving()
        if let items = try? await fetchCardio() { cardio = items }
        // Reading turned off in Health returns nothing rather than an error, so clear what was shown.
        if let sample = try? await fetchLatestWeight() {
            bodyWeight = sample.quantity.doubleValue(for: .pound())
            bodyWeightDate = sample.endDate
        } else {
            bodyWeight = nil
            bodyWeightDate = nil
        }
    }

    /// Save a finished lifting session to Apple Health as a strength training workout.
    /// A session this app already saved with the same start time (finished, then reopened) is replaced.
    func saveLifting(start: Date, end: Date) async -> Bool {
        guard !demo else { return false }
        checkSaving()
        guard connected, isAvailable, savingAllowed, end > start else { return false }
        await removeSavedLifting(startingAt: start)
        let configuration = HKWorkoutConfiguration()
        configuration.activityType = .traditionalStrengthTraining
        let builder = HKWorkoutBuilder(healthStore: store, configuration: configuration, device: .local())
        do {
            try await builder.beginCollection(at: start)
            try await builder.endCollection(at: end)
            _ = try await builder.finishWorkout()
            return true
        } catch {
            lastError = error.localizedDescription
            return false
        }
    }

    private func removeSavedLifting(startingAt start: Date) async {
        let predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [
            HKQuery.predicateForWorkouts(with: .traditionalStrengthTraining),
            HKQuery.predicateForObjects(from: HKSource.default()),
            HKQuery.predicateForSamples(withStart: start.addingTimeInterval(-1), end: start.addingTimeInterval(1),
                                        options: .strictStartDate),
        ])
        guard let earlier = try? await run(type: HKObjectType.workoutType(), predicate: predicate, limit: 10),
              !earlier.isEmpty else { return }
        try? await store.delete(earlier)
    }

    // MARK: queries

    /// Apple Health workout types shown as cardio. Indoor and outdoor runs are both `.running`.
    static let cardioTypes: [HKWorkoutActivityType: CardioKind] = [
        .running: .run, .walking: .walk, .cycling: .cycle, .handCycling: .cycle,
        .elliptical: .elliptical, .stairClimbing: .stairs, .stairs: .stairs, .stepTraining: .stairs,
        .hiking: .hike, .rowing: .row, .swimming: .swim,
        .highIntensityIntervalTraining: .hiit, .mixedCardio: .other, .crossCountrySkiing: .other,
        .jumpRope: .other, .cardioDance: .other,
    ]

    private func fetchCardio() async throws -> [CardioItem] {
        // Two years back, so a streak kept going by cardio isn't cut short by a short window.
        let start = Calendar.current.date(byAdding: .year, value: -2, to: Date())
        let kinds = NSCompoundPredicate(orPredicateWithSubpredicates:
            Self.cardioTypes.keys.map { HKQuery.predicateForWorkouts(with: $0) })
        let dates = HKQuery.predicateForSamples(withStart: start, end: nil, options: [])
        let predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [kinds, dates])
        let samples = try await run(type: HKObjectType.workoutType(), predicate: predicate, limit: 2_000)
        let distances = [HKQuantityType(.distanceWalkingRunning), HKQuantityType(.distanceCycling), HKQuantityType(.distanceSwimming)]
        return samples.compactMap { $0 as? HKWorkout }.map { workout in
            let miles = distances.lazy
                .compactMap { workout.statistics(for: $0)?.sumQuantity()?.doubleValue(for: .mile()) }
                .first { $0 > 0 }
            return CardioItem(id: workout.uuid,
                              date: workout.startDate,
                              kind: Self.cardioTypes[workout.workoutActivityType] ?? .other,
                              minutes: workout.duration / 60,
                              miles: miles)
        }
    }

    private func fetchLatestWeight() async throws -> HKQuantitySample? {
        let samples = try await run(type: HKQuantityType(.bodyMass), predicate: nil, limit: 1)
        return samples.first as? HKQuantitySample
    }

    private func run(type: HKSampleType, predicate: NSPredicate?, limit: Int) async throws -> [HKSample] {
        let sort = NSSortDescriptor(key: HKSampleSortIdentifierEndDate, ascending: false)
        let store = self.store
        return try await withCheckedThrowingContinuation { continuation in
            let query = HKSampleQuery(sampleType: type, predicate: predicate, limit: limit, sortDescriptors: [sort]) { _, samples, error in
                if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume(returning: samples ?? [])
                }
            }
            store.execute(query)
        }
    }
}
