import Foundation
import HealthKit
import WatchKit

/// Records the workout on the Watch: live heart rate and calories, saved to Apple Health at the end.
/// While it runs, watchOS keeps the app on screen when you raise your wrist.
@MainActor
final class WorkoutTracker: NSObject, ObservableObject {
    @Published private(set) var isRunning = false
    @Published var heartRate: Double?
    @Published var averageHeartRate: Double?
    @Published var calories: Double?

    /// The phone's workout this recording belongs to, once known.
    var workoutID: UUID?

    private let store = HKHealthStore()
    private var session: HKWorkoutSession?
    private var builder: HKLiveWorkoutBuilder?
    private var isStarting = false
    /// When the running recording began.
    private(set) var startedAt: Date?

    @discardableResult
    func authorize() async -> Bool {
        guard HKHealthStore.isHealthDataAvailable() else { return false }
        let share: Set<HKSampleType> = [HKObjectType.workoutType()]
        let read: Set<HKObjectType> = [
            HKObjectType.workoutType(),
            HKQuantityType(.heartRate),
            HKQuantityType(.activeEnergyBurned),
        ]
        do {
            try await store.requestAuthorization(toShare: share, read: read)
            return store.authorizationStatus(for: HKObjectType.workoutType()) == .sharingAuthorized
        } catch {
            return false
        }
    }

    /// Returns true when recording is running.
    @discardableResult
    func start(at date: Date) async -> Bool {
        guard !isRunning, !isStarting else { return isRunning }
        isStarting = true
        defer { isStarting = false }
        guard await authorize() else { return false }

        let configuration = HKWorkoutConfiguration()
        configuration.activityType = .traditionalStrengthTraining
        configuration.locationType = .indoor
        do {
            let session = try HKWorkoutSession(healthStore: store, configuration: configuration)
            let builder = session.associatedWorkoutBuilder()
            builder.dataSource = HKLiveWorkoutDataSource(healthStore: store, workoutConfiguration: configuration)
            builder.delegate = self
            session.startActivity(with: date)
            try await builder.beginCollection(at: date)
            self.session = session
            self.builder = builder
            startedAt = date
            workoutID = nil
            heartRate = nil
            averageHeartRate = nil
            calories = nil
            isRunning = true
            return true
        } catch {
            return false
        }
    }

    /// Stop recording. Returns true when the workout was saved to Apple Health.
    @discardableResult
    func end(at date: Date, save: Bool) async -> Bool {
        guard let session, let builder else { return false }
        self.session = nil
        self.builder = nil
        isRunning = false
        let identifier = workoutID
        workoutID = nil
        session.end()
        do {
            if save, let identifier {
                try await builder.addMetadata([
                    HKMetadataKeySyncIdentifier: "NextUp." + identifier.uuidString,
                    HKMetadataKeySyncVersion: NSNumber(value: Int64(date.timeIntervalSince1970 * 1000) + 1)
                ])
            }
            try await builder.endCollection(at: max(date, builder.startDate ?? date))
            if save {
                return try await builder.finishWorkout() != nil
            }
            builder.discardWorkout()
            return false
        } catch {
            builder.discardWorkout()
            return false
        }
    }
}

extension WorkoutTracker: HKLiveWorkoutBuilderDelegate {
    nonisolated func workoutBuilderDidCollectEvent(_ workoutBuilder: HKLiveWorkoutBuilder) {}

    nonisolated func workoutBuilder(_ workoutBuilder: HKLiveWorkoutBuilder,
                                    didCollectDataOf collectedTypes: Set<HKSampleType>) {
        let beats = HKUnit.count().unitDivided(by: .minute())
        let heart = workoutBuilder.statistics(for: HKQuantityType(.heartRate))
        let energy = workoutBuilder.statistics(for: HKQuantityType(.activeEnergyBurned))
        let latest = heart?.mostRecentQuantity()?.doubleValue(for: beats)
        let average = heart?.averageQuantity()?.doubleValue(for: beats)
        let burned = energy?.sumQuantity()?.doubleValue(for: .kilocalorie())
        Task { @MainActor in
            guard self.isRunning else { return }
            if let latest { self.heartRate = latest }
            if let average { self.averageHeartRate = average }
            if let burned { self.calories = burned }
        }
    }
}

/// The rest countdown between sets. It taps your wrist when rest is over.
@MainActor
final class RestClock: ObservableObject {
    @Published private(set) var endDate: Date?
    @Published private(set) var total: TimeInterval = 0
    private var timer: Timer?
    /// When the countdown was last started, lengthened or skipped here or on the phone. The newest change wins.
    private(set) var changedAt: Date?
    /// Called after a change made on this Watch, so the phone can follow.
    var onChange: ((WatchRest) -> Void)?

    var isRunning: Bool { endDate != nil }
    /// After rest ends the countdown keeps counting up ("+0:01"…) for this long, then goes away by itself.
    static let overtimeLimit: TimeInterval = 10 * 60

    func remaining(at date: Date = Date()) -> TimeInterval {
        max(0, endDate?.timeIntervalSince(date) ?? 0)
    }

    /// Seconds since rest ended (0 while still counting down).
    func overtime(at date: Date = Date()) -> TimeInterval {
        max(0, endDate.map { date.timeIntervalSince($0) } ?? 0)
    }

    func start(seconds: Int) {
        guard seconds > 0 else { return }
        total = TimeInterval(seconds)
        endDate = Date().addingTimeInterval(total)
        schedule()
        changed()
    }

    /// +15 s. Once rest is over it starts a fresh 15 s countdown from now.
    func add(seconds: Int) {
        guard let endDate else { return }
        if endDate <= Date() {
            self.endDate = Date().addingTimeInterval(TimeInterval(seconds))
            total = TimeInterval(seconds)
        } else {
            self.endDate = endDate.addingTimeInterval(TimeInterval(seconds))
            total += TimeInterval(seconds)
        }
        schedule()
        changed()
    }

    func stop() {
        let wasRunning = isRunning
        clear()
        if wasRunning { changed() }
    }

    /// Follow a countdown started, lengthened or skipped on the phone, if it is newer than this one.
    func follow(_ rest: WatchRest) {
        if let changedAt, rest.changedAt <= changedAt { return }
        changedAt = rest.changedAt
        guard let end = rest.endsAt, end > Date().addingTimeInterval(-Self.overtimeLimit) else {
            clear()
            return
        }
        endDate = end
        total = max(rest.total, end.timeIntervalSinceNow)
        schedule()
    }

    private func changed() {
        let now = Date()
        changedAt = now
        onChange?(WatchRest(endsAt: endDate, total: total, changedAt: now))
    }

    private func clear() {
        timer?.invalidate()
        timer = nil
        endDate = nil
    }

    /// A tap on the wrist when rest ends (unless it already has), then the count-up goes away after `overtimeLimit`.
    private func schedule() {
        timer?.invalidate()
        guard let endDate else { return }
        let left = endDate.timeIntervalSinceNow
        guard left > 0 else {
            scheduleOvertimeEnd()
            return
        }
        timer = Timer.scheduledTimer(withTimeInterval: max(0.1, left), repeats: false) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.isRunning else { return }
                WKInterfaceDevice.current().play(.notification)
                self.scheduleOvertimeEnd()
            }
        }
    }

    private func scheduleOvertimeEnd() {
        timer?.invalidate()
        guard let endDate else { return }
        let left = endDate.addingTimeInterval(Self.overtimeLimit).timeIntervalSinceNow
        timer = Timer.scheduledTimer(withTimeInterval: max(0.1, left), repeats: false) { [weak self] _ in
            Task { @MainActor in self?.clear() }
        }
    }
}
