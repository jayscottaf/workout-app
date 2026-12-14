import Foundation
import UIKit
import UserNotifications

/// The rest length chosen in Settings. 0 means automatic (each exercise's own rest).
enum RestSetting {
    static let key = "restSeconds"
    static let choices = [0, 30, 45, 60, 75, 90, 105, 120, 150, 180, 240, 300]

    static var current: Int { UserDefaults.standard.integer(forKey: key) }

    /// The countdown to use after a set, given the exercise's own rest.
    static func seconds(default exerciseRest: Int) -> Int {
        current > 0 ? current : exerciseRest
    }

    /// The lengths offered by Set rest on the timer.
    static let timerChoices = [30, 45, 60, 90, 120, 180, 240, 300]

    /// The rest you chose for this exercise with Set rest, if any.
    static func custom(_ exerciseID: String, in prefs: [ExercisePrefs]) -> Int? {
        prefs.first { $0.exerciseID == exerciseID && $0.restSeconds > 0 }?.restSeconds
    }

    /// The countdown after a set of `entry`: its own rest from Set rest, else the Settings length, else the automatic one.
    static func seconds(for entry: ExerciseEntry, prefs: [ExercisePrefs]) -> Int {
        custom(entry.exerciseID, in: prefs) ?? seconds(default: entry.restSeconds)
    }

    static func step(_ value: Int, by offset: Int) -> Int {
        let index = choices.firstIndex(of: value) ?? 0
        return choices[min(max(index + offset, 0), choices.count - 1)]
    }

    static func label(_ seconds: Int) -> String {
        seconds == 0 ? "Automatic" : String(format: "%d:%02d", seconds / 60, seconds % 60)
    }
}

/// The seconds left in a rest, updated four times a second. Only the countdown text and its bar watch this,
/// so the rest of the workout screen (and an open Set rest menu) isn't redrawn on every tick.
@MainActor
final class RestClock: ObservableObject {
    @Published var remaining: TimeInterval = 0
    /// Seconds since the countdown reached zero, while the bar stays up counting "+0:01", "+0:02"…
    @Published var overtime: TimeInterval = 0
}

/// The automatic rest countdown that starts when a set is logged.
@MainActor
final class RestTimer: ObservableObject {
    /// One countdown for the whole app, shared with the Apple Watch.
    static let shared = RestTimer()

    /// Not published: views showing the seconds watch `clock` instead.
    private(set) var remaining: TimeInterval = 0 {
        didSet { if clock.remaining != remaining { clock.remaining = remaining } }
    }
    /// Seconds since the countdown reached zero (0 while it is still counting down).
    private(set) var overtime: TimeInterval = 0 {
        didSet { if clock.overtime != overtime { clock.overtime = overtime } }
    }
    /// After rest ends the bar keeps counting up for this long, then goes away by itself.
    static let overtimeLimit: TimeInterval = 10 * 60
    let clock = RestClock()
    /// Goes up each time a new rest starts, so the workout screen can scroll the next set into view
    /// even when the bar was already up (counting past the end of the last rest).
    @Published private(set) var startCount = 0
    @Published private(set) var total: TimeInterval = 0
    /// The exercises this rest follows (two for a superset), so Set rest knows which one to remember the time for.
    /// Empty when the rest was started on the Watch.
    @Published private(set) var exerciseIDs: [String] = []

    /// Published so the screen updates when a rest starts, ends or changes length.
    @Published private var endDate: Date?
    private var timer: Timer?
    private let notificationID = "rest-timer"
    /// UI tests and screenshots skip the notification permission prompt.
    private let notificationsEnabled = !ProcessInfo.processInfo.arguments.contains("-demoData")
    /// The Lock Screen countdown. Off for UI tests and screenshots unless `-restActivity` asks for it.
    private let liveActivityEnabled = !ProcessInfo.processInfo.arguments.contains("-demoData")
        || ProcessInfo.processInfo.arguments.contains("-restActivity")
    private var title = ""
    private var next = ""
    /// When the countdown was last started, lengthened or skipped here or on the Watch. The newest change wins.
    private(set) var changedAt: Date?
    /// Called after a change made on this phone, so the Watch can follow.
    var onChange: (() -> Void)?

    /// What the Watch should show.
    var shared: WatchRest? {
        changedAt.map { WatchRest(endsAt: endDate, total: total, changedAt: $0) }
    }

    /// A workout is open: the Lock Screen card stays up between rests.
    private var inWorkout = false
    /// When the open workout started, so the Lock Screen can count up the workout time between sets.
    private var workoutStart: Date?

    init() {}

    /// At launch: keep the Lock Screen card if a workout is still in progress, else clear any left over.
    func resume(workoutTitle: String?, started: Date? = nil) {
        guard liveActivityEnabled else { return }
        if let workoutTitle {
            inWorkout = true
            title = workoutTitle
            workoutStart = started
            RestLiveActivity.adopt()
        } else {
            RestLiveActivity.end()
        }
    }

    /// The workout screen is open (the app is in front, so iOS lets it put up the Lock Screen card).
    func beginWorkout(title: String, next: String, started: Date? = nil) {
        inWorkout = true
        self.title = title
        workoutStart = started
        self.next = next
        if !isRunning { showBetweenSets() }
    }

    /// The workout was finished or discarded.
    func endWorkout() {
        inWorkout = false
        workoutStart = nil
        stop()
        if liveActivityEnabled { RestLiveActivity.end() }
    }

    var isRunning: Bool { endDate != nil }
    /// The countdown reached zero and the bar is counting up past it.
    var isOver: Bool { isRunning && remaining <= 0 }
    var progress: Double { isOver ? 1 : total > 0 ? min(1, max(0, 1 - remaining / total)) : 0 }

    /// "1:27" while counting down, then "+0:01", "+0:02"… once rest is over.
    var text: String { Self.text(remaining: remaining, overtime: overtime, isOver: isOver) }

    nonisolated static func text(remaining: TimeInterval, overtime: TimeInterval, isOver: Bool) -> String {
        if isOver {
            let seconds = max(0, Int(overtime.rounded(.down)))
            return String(format: "+%d:%02d", seconds / 60, seconds % 60)
        }
        let seconds = Int(remaining.rounded(.up))
        return String(format: "%d:%02d", seconds / 60, seconds % 60)
    }

    /// `title` is the workout's name and `next` says what comes after the rest; both are shown on the Lock Screen.
    func start(seconds: Int, title: String = "", next: String = "", exercises: [String] = []) {
        guard seconds > 0 else { return }
        exerciseIDs = exercises
        total = TimeInterval(seconds)
        remaining = total
        overtime = 0
        endDate = Date().addingTimeInterval(total)
        startCount += 1
        self.title = title
        self.next = next
        startTicking()
        scheduleNotification()
        showLiveActivity()
        changed()
    }

    /// +15 s. Once rest is over it starts a fresh 15 s countdown from now.
    func add(seconds: Int) {
        guard let endDate else { return }
        if endDate <= Date() {
            self.endDate = Date().addingTimeInterval(TimeInterval(seconds))
            total = TimeInterval(seconds)
            overtime = 0
        } else {
            self.endDate = endDate.addingTimeInterval(TimeInterval(seconds))
            total += TimeInterval(seconds)
        }
        tick()
        scheduleNotification()
        showLiveActivity()
        changed()
    }

    /// Set rest on the timer: the countdown becomes `seconds` long, still counted from when this rest began.
    func setLength(seconds: Int) {
        guard let endDate, seconds > 0 else { return }
        let began = endDate.addingTimeInterval(-total)
        let newEnd = began.addingTimeInterval(TimeInterval(seconds))
        guard newEnd > Date().addingTimeInterval(-Self.overtimeLimit) else {
            // Already rested that long, and then some.
            stop()
            return
        }
        // Already rested that long: the bar counts up from when the new length ran out.
        self.endDate = newEnd
        total = TimeInterval(seconds)
        tick()
        scheduleNotification()
        showLiveActivity()
        changed()
    }

    func stop() {
        let wasRunning = isRunning
        clear()
        if wasRunning { changed() }
    }

    /// Follow a countdown started, lengthened or skipped on the Watch, if it is newer than this one.
    func follow(_ rest: WatchRest, title: String, next: String = "") {
        if let changedAt, rest.changedAt <= changedAt { return }
        changedAt = rest.changedAt
        guard let end = rest.endsAt, end > Date().addingTimeInterval(-Self.overtimeLimit) else {
            clear()
            return
        }
        // +15 s on the Watch keeps the same rest going (it began at the same moment), so it still follows the same exercises.
        // A rest the Watch started itself follows the exercise on screen instead.
        let began = end.addingTimeInterval(-rest.total)
        let sameRest = endDate.map { abs($0.addingTimeInterval(-total).timeIntervalSince(began)) < 2 } ?? false
        if !sameRest { exerciseIDs = [] }
        endDate = end
        total = max(rest.total, end.timeIntervalSinceNow)
        remaining = max(0, end.timeIntervalSinceNow)
        overtime = max(0, -end.timeIntervalSinceNow)
        if !title.isEmpty { self.title = title }
        if !next.isEmpty { self.next = next }
        startTicking()
        scheduleNotification()
        showLiveActivity()
    }

    private func changed() {
        changedAt = Date()
        onChange?()
    }

    private func clear() {
        timer?.invalidate()
        timer = nil
        endDate = nil
        remaining = 0
        overtime = 0
        if inWorkout { showBetweenSets() } else if liveActivityEnabled { RestLiveActivity.end() }
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [notificationID])
    }

    private func startTicking() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
    }

    private func tick() {
        guard let endDate else { return }
        let wasOver = remaining <= 0
        remaining = max(0, endDate.timeIntervalSinceNow)
        overtime = max(0, -endDate.timeIntervalSinceNow)
        guard remaining <= 0 else { return }
        // Rest is over: one buzz, then the bar quietly counts up until the next set (or for 10 minutes).
        if !wasOver { UINotificationFeedbackGenerator().notificationOccurred(.success) }
        if overtime >= Self.overtimeLimit { stop() }
    }

    private func showBetweenSets() {
        guard liveActivityEnabled else { return }
        let now = Date()
        RestLiveActivity.show(start: now, end: now, title: title, next: next, resting: false, workoutStart: workoutStart)
    }

    private func showLiveActivity() {
        guard liveActivityEnabled, let endDate else { return }
        RestLiveActivity.show(start: endDate.addingTimeInterval(-total), end: endDate, title: title, next: next, workoutStart: workoutStart)
    }

    /// So the phone still buzzes if the app is in the background when rest ends.
    private func scheduleNotification() {
        let center = UNUserNotificationCenter.current()
        guard notificationsEnabled, let endDate, endDate > Date() else {
            center.removePendingNotificationRequests(withIdentifiers: [notificationID])
            return
        }
        let id = notificationID
        Task { @MainActor [weak self] in
            guard (try? await center.requestAuthorization(options: [.alert, .sound])) == true,
                  self?.endDate == endDate, endDate > Date() else { return }
            let delay = max(1, endDate.timeIntervalSinceNow)
            center.removePendingNotificationRequests(withIdentifiers: [id])
            let content = UNMutableNotificationContent()
            content.title = "Rest is over"
            content.body = "Time for your next set."
            content.sound = .default
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: delay, repeats: false)
            try? await center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
        }
    }
}
