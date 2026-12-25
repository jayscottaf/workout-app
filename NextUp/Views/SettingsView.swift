import SwiftUI
import SwiftData

/// Settings: one short list, each row opening its own page.
struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var health: HealthService
    @AppStorage("weeklyGoal") private var weeklyGoal = 3
    @AppStorage(RestSetting.key) private var restSeconds = 0
    @AppStorage(Units.key) private var unitRaw = WeightUnit.lb.rawValue
    @AppStorage(CoachSetting.enabledKey) private var coachEnabled = false
    @ScaledMetric private var iconWidth: CGFloat = 28

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    row("Routine", "\(weeklyGoal) workout\(weeklyGoal == 1 ? "" : "s") a week", "calendar", id: "routine") { RoutineEditor() }
                    row("Workout", "\(unitRaw == WeightUnit.kg.rawValue ? "Kilograms" : "Pounds"), rest \(restSeconds == 0 ? "automatic" : RestSetting.label(restSeconds))",
                        "dumbbell", id: "workoutSettings") { WorkoutSettings() }
                    row("Coach", coachEnabled ? "Nudges on" : "Nudges off", "bubble.left", id: "coachSettings") { CoachSettings() }
                    row("Apple Health", health.access == .nothingOn ? "Needs a look" : health.connected ? "Connected" : "Not connected",
                        "heart", id: "healthSettings") { HealthSettings() }
                    row("Your data", "Backup, export and import", "externaldrive", id: "dataSettings") {
                        Form {
                            ExportSection()
                            UsageSection()
                        }
                            .navigationTitle("Your data")
                            .navigationBarTitleDisplayMode(.inline)
                    }
                }

                Section {
                    if let feedbackURL = Self.feedbackURL {
                        Link("Send feedback", destination: feedbackURL)
                            .accessibilityIdentifier("sendFeedback")
                    }
                    Link("Privacy policy", destination: Self.privacyPolicyURL)
                        .accessibilityIdentifier("privacyPolicy")
                    LabeledContent("Version", value: Self.versionText)
                        .accessibilityIdentifier("appVersion")
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
    }

    private func row<Page: View>(_ title: String, _ detail: String, _ icon: String, id: String,
                                 @ViewBuilder page: @escaping () -> Page) -> some View {
        NavigationLink {
            page()
        } label: {
            // Not a Label: at larger text a list wraps its second line under the icon.
            HStack(spacing: 14) {
                Image(systemName: icon)
                    .foregroundStyle(Theme.volt)
                    .frame(width: iconWidth)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                    Text(detail).font(.footnote).foregroundStyle(.secondary)
                }
            }
        }
        .accessibilityIdentifier(id)
    }

    /// The published privacy policy (a Google Site; the text is in docs/privacy.md). Also goes in App Store Connect.
    static let privacyPolicyURL = URL(string: "https://sites.google.com/view/next-up-privacy-policy")!

    /// Opens a new email with the app version filled in. The address is the contact in docs/privacy.md: change both together.
    static var feedbackURL: URL? {
        var link = URLComponents()
        link.scheme = "mailto"
        link.path = "jayscottaf@gmail.com"
        link.queryItems = [URLQueryItem(name: "subject", value: "Next Up feedback"),
                           URLQueryItem(name: "body", value: "\n\nNext Up \(versionText), iOS \(UIDevice.current.systemVersion)")]
        return link.url
    }

    /// "1.0 (build 12)", matching the version and build TestFlight shows.
    static var versionText: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "\(version) (build \(build))"
    }
}

/// The switch for anonymous counts, saying exactly what they are. Keep it matching UsageEvent and docs/privacy.md.
struct UsageSection: View {
    @AppStorage(Usage.enabledKey) private var on = false

    var body: some View {
        Section {
            Toggle("Share anonymous usage", isOn: Binding(get: { on }, set: { Usage.setOn($0) }))
                .accessibilityIdentifier("shareUsage")
        } header: {
            Text("Usage")
        } footer: {
            Text("Counts of opening the app (once a day), finishing setup with the routine and days per week picked, workouts started (full or 20 minutes), finished (rough sets and minutes) or discarded, swaps, missing machines and cardio logged, with the app and iOS version. They go to TelemetryDeck under a random ID.\n\nNever your exercises, weights, notes, gyms, name or anything from Apple Health.")
        }
    }
}

/// Units, rest, starting weights, rep ranges and your own exercises.
struct WorkoutSettings: View {
    @Environment(\.modelContext) private var context
    @AppStorage(RestSetting.key) private var restSeconds = 0
    @AppStorage(Units.key) private var unitRaw = WeightUnit.lb.rawValue
    @AppStorage("keptPairs") private var keptPairs = ""

    var body: some View {
        Form {
            Section {
                Picker("Weights in", selection: Binding(
                    get: { WeightUnit(rawValue: unitRaw) ?? .lb },
                    set: { unit in
                        Store.switchUnit(to: unit, context: context)
                        unitRaw = unit.rawValue
                        WatchLink.shared.push()
                    })) {
                    Text("Pounds (lb)").tag(WeightUnit.lb)
                    Text("Kilograms (kg)").tag(WeightUnit.kg)
                }
                // Both choices in full, as on the first screen. A menu cut the unit short at larger text.
                .pickerStyle(.segmented)
                .accessibilityIdentifier("weightUnit")
            } header: {
                Text("Units")
            } footer: {
                Text("Kilograms also switches the plates, the weight steps and cardio distance (km). Your logged workouts are not changed.")
            }

            Section {
                Stepper {
                    Text("Rest between sets: \(RestSetting.label(restSeconds))")
                } onIncrement: {
                    restSeconds = RestSetting.step(restSeconds, by: 1)
                } onDecrement: {
                    restSeconds = RestSetting.step(restSeconds, by: -1)
                }
                .accessibilityIdentifier("restSetting")
            } header: {
                Text("Rest timer")
            } footer: {
                Text((restSeconds == 0
                     ? "Automatic: 2:00 after big lifts like presses and squats, 1:15 after smaller ones, 1:00 in the 20 minute version."
                     : "Every rest countdown starts at \(RestSetting.label(restSeconds)).")
                     + " To give one exercise its own rest, tap Set rest on the timer during a workout.")
            }

            Section {
                StartingLoadPicker()
            } header: {
                Text("Starting weights")
            } footer: {
                Text("Only used the first time you do an exercise. Your own history takes over after that.")
            }

            Section {
                ForEach(MuscleGroup.allCases, id: \.self) { group in
                    NavigationLink(group.title) { RepRangeList(group: group) }
                }
            } header: {
                Text("Rep ranges")
            } footer: {
                Text("Reach the top number on every set and the app suggests the next weight up.")
            }

            Section {
                NavigationLink("Your exercises and machines") { CustomList() }
                    .accessibilityIdentifier("customList")
                if !keptPairs.isEmpty {
                    Button("Show hidden warnings again") { keptPairs = "" }
                        .accessibilityIdentifier("resetKeptPairs")
                }
            } footer: {
                if !keptPairs.isEmpty {
                    let count = Overlap.keptPairs(keptPairs).count
                    Text("You chose Keep both for \(count) \(count == 1 ? "pair" : "pairs") of exercises that do the same job, so the app stopped pointing them out.")
                }
            }
        }
        .navigationTitle("Workout")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct CoachSettings: View {
    @EnvironmentObject private var health: HealthService
    @Query(sort: \Workout.startedAt, order: .reverse) private var workouts: [Workout]
    @AppStorage(CoachSetting.enabledKey) private var coachEnabled = false
    @AppStorage(CoachSetting.timeKey) private var coachMinute = CoachSetting.defaultTime
    @AppStorage(AICoach.settingKey) private var coachVerdict = true
    @State private var coachBlocked = false

    var body: some View {
        Form {
            if AICoach.isAvailable {
                Section {
                    Toggle("Verdict after each workout", isOn: $coachVerdict)
                        .accessibilityIdentifier("coachVerdictSetting")
                } footer: {
                    Text("A two-line take on each workout, one tip for next time, and a heads-up when your split misses a muscle. Apple Intelligence writes it on this iPhone from the app's own numbers; nothing is sent anywhere.")
                }
            }
            Section {
                Toggle("Coach nudges", isOn: Binding(
                    get: { coachEnabled },
                    set: { on in
                        guard on else {
                            CoachNotifications.shared.setEnabled(false)
                            return
                        }
                        Task {
                            let allowed = await CoachNotifications.shared.requestPermission()
                            coachBlocked = !allowed
                            CoachNotifications.shared.setEnabled(allowed)
                            refresh()
                        }
                    }))
                    .accessibilityIdentifier("coachNudges")
                if coachEnabled {
                    DatePicker("Time", selection: Binding(
                        get: { Calendar.current.date(bySettingHour: coachMinute / 60, minute: coachMinute % 60, second: 0, of: Date()) ?? Date() },
                        set: { date in
                            let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
                            coachMinute = (parts.hour ?? 17) * 60 + (parts.minute ?? 30)
                            refresh()
                        }), displayedComponents: .hourAndMinute)
                }
                if coachBlocked {
                    Text("Notifications are turned off for Next Up. Turn them on in the iPhone Settings app under Notifications, then try again.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            } footer: {
                Text("A short, encouraging note when you've gone a day or so longer than usual without training. At most one a day, at the time you pick. If a few go by without a workout, they space out and then stop until you train again. Everything stays on this iPhone.")
            }
        }
        .navigationTitle("Coach")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func refresh() {
        CoachNotifications.shared.refresh(workouts: workouts, cardioDates: health.cardio.map(\.date))
    }
}

struct HealthSettings: View {
    @EnvironmentObject private var health: HealthService

    var body: some View {
        Form {
            Section {
                if health.access == .nothingOn {
                    Label("No Health data found", systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(Theme.amber)
                        .accessibilityIdentifier("healthNothingOn")
                    Text("Workout saving is off. We found no cardio or body weight. If you expected data, check access in Health.")
                        .font(.subheadline)
                    HealthFixSteps()
                } else if health.connected {
                    Label("Connected", systemImage: "checkmark.circle.fill").foregroundStyle(Theme.volt)
                    LabeledContent("Body weight", value: health.bodyWeight.map { Fmt.lb($0) } ?? "None found")
                    LabeledContent("Cardio workouts",
                                   value: health.imported.isEmpty ? "None found" : "\(health.imported.count) found")
                    LabeledContent("Saves your lifting", value: health.savingAllowed ? "On" : "Off")
                    NavigationLink("Change what Next Up can use") {
                        Form { Section { HealthFixSteps() } footer: {
                            Text("Apple doesn't tell apps which reading switches are on. If body weight or cardio says None found but you have some in Health, switch that type on for Next Up.")
                        } }
                        .navigationTitle("Apple Health")
                    }
                    .accessibilityIdentifier("healthChange")
                } else if health.isAvailable {
                    Button("Connect Apple Health") { Task { await health.connect() } }
                } else {
                    Text("Apple Health is not available on this device.")
                }
                if let error = health.lastError {
                    Text(error).font(.footnote).foregroundStyle(.secondary)
                }
            } footer: {
                Text("Reads your cardio workouts (runs, walks, rides, elliptical, stairs, hikes and more) and body weight. Saves lifting sessions and any cardio you choose to share.")
            }
        }
        .navigationTitle("Apple Health")
        .navigationBarTitleDisplayMode(.inline)
    }
}
