import Foundation
import UserNotifications

/// Settings for coach nudges. Off until you turn them on.
enum CoachSetting {
    static let enabledKey = "coachEnabled"
    /// The time nudges arrive, in minutes after midnight. 5:30 PM unless changed.
    static let timeKey = "coachMinuteOfDay"
    static let defaultTime = 17 * 60 + 30

    // Bookkeeping, not shown in Settings.
    static let enabledAtKey = "coachEnabledAt"
    static let anchorKey = "coachLastTrained"
    static let gapKey = "coachUsualGap"
    static let quietKey = "coachQuietLevel"
    static let tappedKey = "coachTapped"
    static let rotationKey = "coachRotation"
    /// When the last nudge went out, so moving the time later never sends a second one that day.
    static let lastSentKey = "coachLastSent"

    static let idPrefix = "coach-"
    static let previewID = "coach-preview"

    static var minuteOfDay: Int {
        UserDefaults.standard.object(forKey: timeKey) as? Int ?? defaultTime
    }
}

/// A nudge you tapped, shown in full on the Today screen (a banner can cut a long one off).
struct CoachCard: Identifiable, Equatable {
    let id = UUID()
    var title: String
    var body: String
    var quick: Bool
}

/// Schedules coach nudges on this iPhone. Nothing leaves the phone.
///
/// Each time the app opens, goes to the background or a workout ends, the nudges for the current break
/// are worked out again from your history and the pending ones replaced, so a workout always cancels them.
@MainActor
final class CoachNotifications: NSObject, ObservableObject, UNUserNotificationCenterDelegate {
    static let shared = CoachNotifications()

    /// The nudge you last tapped, until you start a workout or close the card.
    @Published var opened: CoachCard?

    private let defaults = UserDefaults.standard
    /// UI tests and screenshots never schedule anything.
    private let isDemo = ProcessInfo.processInfo.arguments.contains("-demoData")
    private var pendingIDs: [String] { Coach.ladder.indices.map { "\(CoachSetting.idPrefix)\($0)" } }
    /// Goes up on every refresh and when nudges are turned off, so scheduling that is still waiting
    /// on the system from an earlier call gives up instead of adding stale nudges.
    private var generation = 0

    var enabled: Bool { defaults.bool(forKey: CoachSetting.enabledKey) }

    /// Shows Apple's permission prompt the first time. Returns whether notifications are allowed.
    func requestPermission() async -> Bool {
        let center = UNUserNotificationCenter.current()
        let status = await center.notificationSettings().authorizationStatus
        if status == .notDetermined {
            return (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
        }
        return status == .authorized || status == .provisional
    }

    func setEnabled(_ on: Bool) {
        generation += 1
        defaults.set(on, forKey: CoachSetting.enabledKey)
        if on {
            defaults.set(Date().timeIntervalSince1970, forKey: CoachSetting.enabledAtKey)
        } else {
            UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: pendingIDs)
        }
    }

    /// Works out this break's nudges again and replaces the pending ones.
    /// `workouts` includes one in progress (it counts as training today); `cardioDates` include phone entries and Apple Health workouts.
    func refresh(workouts: [Workout], cardioDates: [Date], now: Date = Date()) {
        generation += 1
        let current = generation
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: pendingIDs)
        guard enabled, !isDemo else { return }

        let trainingDates = workouts.map(\.startedAt) + cardioDates.filter { $0 <= now }
        guard let lastTrained = trainingDates.max() else { return }
        let minute = CoachSetting.minuteOfDay
        var quiet = defaults.integer(forKey: CoachSetting.quietKey)

        // You trained since the last check: the previous break is over. Learn from how its nudges went.
        let anchor = defaults.double(forKey: CoachSetting.anchorKey)
        if lastTrained.timeIntervalSince1970 > anchor + 1 {
            if anchor > 0 {
                let enabledAt = Date(timeIntervalSince1970: defaults.double(forKey: CoachSetting.enabledAtKey))
                let sent = Coach.nudges(lastTrained: Date(timeIntervalSince1970: anchor),
                                        usualGap: defaults.integer(forKey: CoachSetting.gapKey),
                                        quietLevel: quiet, minuteOfDay: minute)
                    .map(\.date).filter { $0 > enabledAt && $0 <= lastTrained }
                quiet = Coach.quietLevel(current: quiet, sent: sent, tapped: defaults.bool(forKey: CoachSetting.tappedKey),
                                         returnedAt: lastTrained)
                defaults.set(quiet, forKey: CoachSetting.quietKey)
                if !sent.isEmpty { defaults.set(defaults.integer(forKey: CoachSetting.rotationKey) + 1, forKey: CoachSetting.rotationKey) }
            }
            defaults.set(false, forKey: CoachSetting.tappedKey)
            defaults.set(lastTrained.timeIntervalSince1970, forKey: CoachSetting.anchorKey)
            defaults.set(Coach.usualGap(trainingDays: trainingDates), forKey: CoachSetting.gapKey)
        }

        let gap = defaults.integer(forKey: CoachSetting.gapKey)
        let lapse = Coach.nudges(lastTrained: lastTrained, usualGap: gap, quietLevel: quiet, minuteOfDay: minute)
        let calendar = Calendar.current
        // Nudges whose time has passed went out. Remember the latest, and never send another on that day.
        let enabledAt = Date(timeIntervalSince1970: defaults.double(forKey: CoachSetting.enabledAtKey))
        if let sent = lapse.map(\.date).filter({ $0 > enabledAt && $0 <= now }).max(),
           sent.timeIntervalSince1970 > defaults.double(forKey: CoachSetting.lastSentKey) {
            defaults.set(sent.timeIntervalSince1970, forKey: CoachSetting.lastSentKey)
        }
        let lastSent = defaults.double(forKey: CoachSetting.lastSentKey)
        let sentDay = lastSent > 0 ? calendar.startOfDay(for: Date(timeIntervalSince1970: lastSent)) : nil
        let upcoming = lapse.filter { $0.date > now && calendar.startOfDay(for: $0.date) != sentDay }
        guard !upcoming.isEmpty else { return }

        let history = Store.history(workouts)
        let nextDay = Rotation.nextDay(history: history)
        let rotation = defaults.integer(forKey: CoachSetting.rotationKey)
        let goalCardio = Self.goalCardio(cardioDates)
        let goal = Self.weeklyGoal
        Task {
            let status = await center.notificationSettings().authorizationStatus
            guard status == .authorized || status == .provisional else { return }
            for nudge in upcoming {
                // A newer refresh, or turning nudges off, replaced this schedule while it waited.
                guard current == generation, enabled else { return }
                let context = Coach.context(history: history, nextDay: nextDay, lastTrained: lastTrained, at: nudge.date,
                                           cardioDates: goalCardio, weeklyGoal: goal)
                let message = Coach.message(step: nudge.step, rotation: rotation, context: context)
                let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: nudge.date)
                let trigger = UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)
                try? await center.add(UNNotificationRequest(identifier: "\(CoachSetting.idPrefix)\(nudge.step)",
                                                            content: Self.content(message), trigger: trigger))
            }
        }
    }

    /// Sends one nudge in a few seconds so you can see what they look like. Each tap shows a different one.
    func sendSample(workouts: [Workout], cardioDates: [Date]) {
        let history = Store.history(workouts)
        let nextDay = Rotation.nextDay(history: history)
        let now = Date()
        let lastTrained = (workouts.map(\.startedAt) + cardioDates).max() ?? now.addingTimeInterval(-3 * 86_400)
        let context = Coach.context(history: history, nextDay: nextDay, lastTrained: lastTrained, at: now,
                                   cardioDates: Self.goalCardio(cardioDates), weeklyGoal: Self.weeklyGoal)
        let count = defaults.integer(forKey: "coachSampleCount")
        defaults.set(count + 1, forKey: "coachSampleCount")
        let message = Coach.message(step: count % 2 == 0 ? 0 : 1, rotation: count / 2, context: context)
        let center = UNUserNotificationCenter.current()
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 2, repeats: false)
        Task {
            try? await center.add(UNNotificationRequest(identifier: CoachSetting.previewID, content: Self.content(message), trigger: trigger))
        }
    }

    /// The weekly goal and which cardio counts toward it, the same as the streak on the Today screen.
    private static var weeklyGoal: Int { UserDefaults.standard.object(forKey: "weeklyGoal") as? Int ?? 3 }
    private static func goalCardio(_ dates: [Date]) -> [Date] {
        (UserDefaults.standard.object(forKey: CardioSetting.key) as? Bool ?? true) ? dates : []
    }

    private static func content(_ message: Coach.Message) -> UNMutableNotificationContent {
        let content = UNMutableNotificationContent()
        content.title = message.title
        content.body = message.body
        content.sound = .default
        content.threadIdentifier = "coach"
        content.userInfo = ["quick": message.quick]
        return content
    }

    // MARK: UNUserNotificationCenterDelegate

    // These use the completion-handler versions on purpose. With the `async` versions, iOS calls its own
    // completion handler off the main thread, and UIKit crashes when a notification is opened (Build 15:
    // press and hold a nudge, then tap it). Here the work and the completion both happen on the main thread.

    /// Opening a nudge counts as a reply, so the next ones don't back off, and shows it in full on Today.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            didReceive response: UNNotificationResponse,
                                            withCompletionHandler completionHandler: @escaping () -> Void) {
        let request = response.notification.request
        let isCoach = request.identifier.hasPrefix(CoachSetting.idPrefix)
        let title = request.content.title
        let body = request.content.body
        let quick = request.content.userInfo["quick"] as? Bool ?? false
        let isPreview = request.identifier == CoachSetting.previewID
        DispatchQueue.main.async {
            if isCoach {
                if !isPreview { UserDefaults.standard.set(true, forKey: CoachSetting.tappedKey) }
                MainActor.assumeIsolated {
                    CoachNotifications.shared.opened = CoachCard(title: title, body: body, quick: quick)
                }
            }
            completionHandler()
        }
    }

    /// While the app is open nothing pops up (as before), except the sample you asked for in Settings.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            willPresent notification: UNNotification,
                                            withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        let options: UNNotificationPresentationOptions = notification.request.identifier == CoachSetting.previewID ? [.banner, .sound] : []
        DispatchQueue.main.async { completionHandler(options) }
    }
}
