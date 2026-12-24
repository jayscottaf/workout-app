import Foundation
import HealthKit
import SwiftData

/// Apple Health: reads cardio workouts and body weight; writes lifting sessions back.
@MainActor
final class HealthService: ObservableObject {
    @Published private(set) var imported: [CardioItem] = []
    @Published private(set) var journal = CardioJournal()
    private var file: URL? { demo ? nil : URL.applicationSupportDirectory.appending(path: "cardio.json") }
    private let container: ModelContainer
    private(set) var loadFailed = false
    @Published private(set) var cardio: [CardioItem] = []

    func receiveCardio(_ rows: [CardioItem]) {
        journal.entries = CardioItem.distinct(rows)
        cardio = journal.merged(with: imported)
    }

    func setTimer(_ timer: CardioTimer?) throws {
        guard !loadFailed else { throw CocoaError(.fileReadCorruptFile) }
        try CardioJournal(timer: timer).save(to: file)
        journal.timer = timer
    }

    func logCardio(_ entry: CardioItem) throws {
        guard !loadFailed else { throw CocoaError(.fileReadCorruptFile) }
        let context = ModelContext(container)
        guard try CardioRecord.stage([entry], in: context) == 1 else { throw WorkoutBackup.Problem.existing }
        let rows = try CardioRecord.entries(in: context)
        try context.save()
        Usage.count(.cardioLogged)
        receiveCardio(rows)
        if journal.timer != nil {
            // The workout is already durable. A failed timer cleanup must not prompt a second save.
            do { try setTimer(nil) }
            catch { journal.timer = nil; lastError = "Cardio saved. Discard the old timer if it reappears." }
        }
    }

    func removeCardio(_ entry: CardioItem) throws {
        guard entry.local, !loadFailed else { throw WorkoutBackup.Problem.invalid }
        let context = ModelContext(container)
        for row in try context.fetch(FetchDescriptor<CardioRecord>()) {
            if let item = row.item, entry.matches(item) { context.delete(row) }
        }
        let rows = try CardioRecord.entries(in: context)
        try context.save()
        receiveCardio(rows)
    }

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
        if !savingAllowed && imported.isEmpty && bodyWeight == nil { return .nothingOn }
        return .on
    }

    /// Opens the Health app, where Health > your picture > Apps > Next Up has the switches.
    /// iOS shows its permission sheet only once, so this is the only way to change them later.
    static let healthAppURL = URL(string: "x-apple-health://")!

    // Keep screenshot and walkthrough data separate from the device's Health store.
    private let demo = ProcessInfo.processInfo.arguments.contains("-demoData")
    private let store = HKHealthStore()
    private static let connectedKey = "healthConnected"

    init(container: ModelContainer, available: Bool) {
        self.container = container
        connected = UserDefaults.standard.bool(forKey: Self.connectedKey)
        if !demo {
            checkSaving()
            if available, let file {
                do {
                    journal = try CardioRecord.migrate(file: file, container: container)
                    cardio = journal.merged(with: [])
                }
                catch { loadFailed = true }
            }
        }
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
        if let items = try? await fetchCardio() {
            imported = items
            cardio = journal.merged(with: imported)
        }
        // Reading turned off in Health returns nothing rather than an error, so clear what was shown.
        if let sample = try? await fetchLatestWeight() {
            bodyWeight = sample.quantity.doubleValue(for: .pound())
            bodyWeightDate = sample.endDate
        } else {
            bodyWeight = nil
            bodyWeightDate = nil
        }
    }

    private var saving = Set<UUID>()

    /// Phone and Watch use one stable sync identifier. Only a newer finish supersedes a saved workout.
    func saveLifting(id: UUID, start: Date, end: Date) async -> Bool {
        guard !demo, saving.insert(id).inserted else { return false }
        defer { saving.remove(id) }
        checkSaving()
        guard connected, isAvailable, savingAllowed, end > start else { return false }
        let configuration = HKWorkoutConfiguration()
        configuration.activityType = .traditionalStrengthTraining
        let builder = HKWorkoutBuilder(healthStore: store, configuration: configuration, device: .local())
        do {
            try await builder.beginCollection(at: start)
            try await builder.addMetadata([
                HKMetadataKeySyncIdentifier: "NextUp." + id.uuidString,
                HKMetadataKeySyncVersion: NSNumber(value: Int64(end.timeIntervalSince1970 * 1000))
            ])
            try await builder.endCollection(at: end)
            guard try await builder.finishWorkout() != nil else { return false }
            lastError = nil
            return true
        } catch {
            builder.discardWorkout()
            lastError = error.localizedDescription
            return false
        }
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
            let sync = workout.metadata?[HKMetadataKeySyncIdentifier] as? String
            let localID = sync.flatMap { $0.hasPrefix("NextUp.Cardio.") ? UUID(uuidString: String($0.dropFirst("NextUp.Cardio.".count))) : nil }
            return CardioItem(id: localID ?? workout.uuid,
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

extension HealthService {
    /// Explicit opt-in per session. The local record is durable before Health prompts appear.
    func shareCardio(_ item: CardioItem) async -> Bool {
        guard !demo, connected, savingAllowed, isAvailable, saving.insert(item.id).inserted else { return false }
        defer { saving.remove(item.id) }
        let config = HKWorkoutConfiguration()
        switch item.kind {
        case .run: config.activityType = .running
        case .walk: config.activityType = .walking
        case .cycle: config.activityType = .cycling
        case .elliptical: config.activityType = .elliptical
        case .stairs: config.activityType = .stairClimbing
        case .hike: config.activityType = .hiking
        case .row: config.activityType = .rowing
        case .swim: config.activityType = .swimming
        case .hiit: config.activityType = .highIntensityIntervalTraining
        case .other: config.activityType = .mixedCardio
        }
        let end = item.date.addingTimeInterval(item.minutes * 60)
        var samples: [HKQuantitySample] = []
        func add(_ identifier: HKQuantityTypeIdentifier, _ unit: HKUnit, _ value: Double) {
            samples.append(HKQuantitySample(type: HKQuantityType(identifier),
                quantity: HKQuantity(unit: unit, doubleValue: value), start: item.date, end: end))
        }
        if let calories = item.calories { add(.activeEnergyBurned, .kilocalorie(), Double(calories)) }
        if let miles = item.miles {
            switch item.kind {
            case .walk, .run, .hike: add(.distanceWalkingRunning, .mile(), miles)
            case .cycle: add(.distanceCycling, .mile(), miles)
            case .swim: add(.distanceSwimming, .mile(), miles)
            default: break
            }
        }
        let builder = HKWorkoutBuilder(healthStore: store, configuration: config, device: .local())
        do {
            if !samples.isEmpty {
                try await store.requestAuthorization(toShare: Set(samples.map { $0.sampleType }), read: [])
            }
            guard store.authorizationStatus(for: HKObjectType.workoutType()) == .sharingAuthorized,
                  let current = try? await fetchCardio(),
                  !current.contains(where: { $0.matches(item) }) else { return false }
            try await builder.beginCollection(at: item.date)
            try await builder.addMetadata([HKMetadataKeySyncIdentifier: "NextUp.Cardio." + item.id.uuidString,
                                           HKMetadataKeySyncVersion: NSNumber(value: 1),
                                           HKMetadataKeyWasUserEntered: true])
            let allowed = samples.filter { store.authorizationStatus(for: $0.sampleType) == .sharingAuthorized }
            if !allowed.isEmpty { try await builder.addSamples(allowed) }
            try await builder.endCollection(at: end)
            return try await builder.finishWorkout() != nil
        } catch {
            builder.discardWorkout()
            return false
        }
    }
}
