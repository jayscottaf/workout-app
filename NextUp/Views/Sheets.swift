import SwiftUI
import SwiftData

/// One-tap swap to an equivalent exercise when a machine is taken or missing.
struct SwapSheet: View {
    let entry: ExerciseEntry
    let gym: Gym?
    let history: History
    let choose: (ExerciseDef, Bool) -> Void
    @State private var remember = false

    private func onPick(_ exercise: ExerciseDef) { choose(exercise, remember) }

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var showAll = false

    var body: some View {
        let current = entry.exercise
        let alternative = current?.equipmentAlternative
        let excluded = Set([current?.id, alternative?.id].compactMap { $0 })
        let options = current.map { Planner.swapOptions(for: $0, gym: gym?.info, history: history, excluding: excluded) } ?? []
        let missing = current.map { Planner.unavailableSwaps(for: $0, gym: gym?.info, history: history) }?.filter { $0.id != alternative?.id } ?? []

        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Swap \(entry.name.lowercased())")
                        .scaledTitle(26)
                        .accessibilityAddTraits(.isHeader)
                    Text("Choose another exercise for the same muscles.")
                        .scaledFont(14)
                        .foregroundStyle(Theme.muted)
                }

                if entry.slotID != nil || entry.isExtra {
                    Picker("Use this change", selection: $remember) {
                        Text("Just today").tag(false)
                        Text("Always here").tag(true)
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("swapDuration")
                }

                if let alternative {
                    let available = Planner.isAvailable(alternative, gym: gym?.info)
                    Button {
                        if !available, let gym {
                            Store.setHas(alternative.equipmentType, true, gym: gym, context: context)
                        }
                        onPick(alternative)
                    } label: {
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(alternative.equipmentType.name).scaledFont(18, weight: .bold)
                                Text(alternative.equipmentType.loading).scaledFont(14).foregroundStyle(Theme.muted)
                                if !available {
                                    Text("Add to \(gym?.name ?? "this gym") and switch").scaledFont(13).foregroundStyle(Theme.volt)
                                }
                            }
                            .multilineTextAlignment(.leading)
                            Spacer()
                            Image(systemName: "arrow.left.arrow.right").foregroundStyle(Theme.volt)
                        }
                        .padding(16)
                        .background(Theme.surface2, in: RoundedRectangle(cornerRadius: 18))
                        .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(Theme.volt, lineWidth: 2))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("swap-\(alternative.id)")
                }

                if let current {
                    let recent = Planner.recentlyUsed(history: history, gym: gym?.info, group: current.muscle.group,
                                                      excluding: excluded, limit: 4)
                    if !recent.isEmpty {
                        RecentlyUsedSection(recent: recent, gym: gym, current: [], onPick: onPick, history: history)
                    }
                }

                if options.isEmpty && alternative == nil {
                    Text(missing.isEmpty ? "No matching swaps. Use Add an exercise to choose another move." : "Try one of the options below.")
                        .scaledFont(15)
                        .foregroundStyle(Theme.muted)
                        .card(color: Theme.surface2)
                }

                VStack(spacing: 8) {
                    // The closest eight; the rest of the library on request.
                    ForEach(showAll ? options : Array(options.prefix(8)), id: \.exercise.id) { option in
                        Button { onPick(option.exercise) } label: {
                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 3) {
                                    // At the largest text the badge goes under the name, so no word splits.
                                    let heading = dynamicTypeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 3))
                                                                                     : AnyLayout(HStackLayout(spacing: 8))
                                    heading {
                                        Text(option.exercise.name).scaledFont(17, weight: .bold)
                                            .multilineTextAlignment(.leading)
                                        if option.isBestMatch && alternative == nil {
                                            Text("BEST MATCH")
                                                .scaledFont(11, weight: .heavy)
                                                .foregroundStyle(Theme.onVolt)
                                                .padding(.horizontal, 6)
                                                .padding(.vertical, 2)
                                                .background(Theme.volt, in: RoundedRectangle(cornerRadius: 6))
                                        }
                                    }
                                    Text(option.detail)
                                        .scaledFont(13)
                                        .foregroundStyle(Theme.muted)
                                        .multilineTextAlignment(.leading)
                                }
                                Spacer(minLength: 0)
                                Image(systemName: "chevron.right")
                                    .scaledFont(14, weight: .heavy)
                                    .foregroundStyle(option.isBestMatch ? Theme.volt : Theme.muted)
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 14)
                            .frame(maxWidth: .infinity, minHeight: 60, alignment: .leading)
                            .background(Theme.surface2, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 20, style: .continuous)
                                    .strokeBorder(option.isBestMatch && alternative == nil ? Theme.volt : Color.clear, lineWidth: 2)
                            )
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("swap-\(option.exercise.id)")
                    }
                    if !showAll, options.count > 8 {
                        Button("Show \(options.count - 8) more") { showAll = true }
                            .scaledFont(14, weight: .semibold)
                            .foregroundStyle(Theme.volt)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .accessibilityIdentifier("moreSwaps")
                    }
                }

                if !missing.isEmpty {
                    CapsLabel("More options")
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(missing) { exercise in
                            Button {
                                // Using it here means the gym has it: tick it and swap in one go.
                                if let gym { Store.setHas(exercise.equipmentType, true, gym: gym, context: context) }
                                onPick(exercise)
                            } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(exercise.name).scaledFont(15, weight: .semibold).foregroundStyle(Theme.text)
                                        Text(exercise.equipmentType.name)
                                            .scaledFont(13)
                                            .foregroundStyle(Theme.muted)
                                            .multilineTextAlignment(.leading)
                                    }
                                    Spacer(minLength: 0)
                                    Image(systemName: "plus.circle").foregroundStyle(Theme.volt)
                                }
                                .frame(minHeight: 48)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("swapNew-\(exercise.id)")
                        }
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Theme.line, lineWidth: 1))
                }

                Text(remember ? "This will be your usual exercise at this gym." : "This change is for today’s workout.")
                    .scaledFont(13)
                    .foregroundStyle(Theme.muted)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .multilineTextAlignment(.center)
            }
            .padding(20)
            .padding(.top, 8)
        }
        .foregroundStyle(Theme.text)
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .presentationBackground(Theme.surface)
    }
}


/// Weekly goal, abs frequency, Apple Health and rep ranges.
struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @EnvironmentObject private var health: HealthService
    @Query private var prefs: [ExercisePrefs]
    @AppStorage("weeklyGoal") private var weeklyGoal = 3
    @AppStorage(CardioSetting.key) private var cardioCounts = true
    @AppStorage("absEveryDays") private var absEveryDays = 3
    @AppStorage(RestSetting.key) private var restSeconds = 0
    @AppStorage(Units.key) private var unitRaw = WeightUnit.lb.rawValue

    @AppStorage("keptPairs") private var keptPairs = ""
    @AppStorage(CoachSetting.enabledKey) private var coachEnabled = false
    @AppStorage(CoachSetting.timeKey) private var coachMinute = CoachSetting.defaultTime
    @AppStorage(AICoach.settingKey) private var coachVerdict = true
    @State private var coachBlocked = false
    @Query(sort: \Workout.startedAt, order: .reverse) private var workouts: [Workout]

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Stepper("Weekly goal: \(weeklyGoal) workout\(weeklyGoal == 1 ? "" : "s")", value: $weeklyGoal, in: 1...7)
                    Toggle("Cardio counts toward the goal", isOn: $cardioCounts)
                        .accessibilityIdentifier("cardioCounts")
                    Stepper("Offer abs every \(absEveryDays) day\(absEveryDays == 1 ? "" : "s")", value: $absEveryDays, in: 1...14)
                    NavigationLink("Days and exercises") { RoutineEditor() }
                        .accessibilityIdentifier("routine")
                } header: {
                    Text("Routine")
                } footer: {
                    Text("Days and exercises is where you rename days, add or remove them, change what each one starts with, or switch to a ready-made routine. Your streak counts weeks where you reach the weekly goal, not individual days. With cardio counting, each day with cardio logged here or imported from Apple Health counts as one workout.")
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
                         + " To give one exercise its own rest, tap Set rest on the timer during a workout. That exercise keeps its time from then on.")
                }

                coachSection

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
                    .accessibilityIdentifier("weightUnit")
                } header: {
                    Text("Units")
                } footer: {
                    Text("Changes how weights are shown and typed, the plates you load (20 kg bar and kilogram plates) and the weight steps (5 lb becomes 2.5 kg). Your logged workouts are not changed.")
                }

                Section {
                    StartingLoadPicker()
                } header: {
                    Text("Starting weights")
                } footer: {
                    Text("Only used for your first set on an unfamiliar exercise or machine. Your own history takes over after that.")
                }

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
                } header: {
                    Text("Apple Health")
                } footer: {
                    Text("Reads your cardio workouts (runs, walks, rides, elliptical, stairs, hikes and more) and body weight. Saves lifting sessions and any cardio you choose to share.")
                }

                Section {
                    ForEach(MuscleGroup.allCases, id: \.self) { group in
                        NavigationLink(group.title) { RepRangeList(group: group) }
                    }
                    NavigationLink("Your exercises and machines") { CustomList() }
                        .accessibilityIdentifier("customList")
                } header: {
                    Text("Rep ranges")
                } footer: {
                    Text("Each exercise has a rep range. Reach the top number on every set and the app suggests the next weight up. Exercises and machines that are not on the built-in list can be added under Your exercises and machines.")
                }

                if !keptPairs.isEmpty {
                    Section {
                        Button("Show hidden warnings again") { keptPairs = "" }
                            .accessibilityIdentifier("resetKeptPairs")
                    } footer: {
                        let count = Overlap.keptPairs(keptPairs).count
                        Text("You chose Keep both for \(count) \(count == 1 ? "pair" : "pairs") of exercises that do the same job, so the app stopped pointing them out.")
                    }
                }

                ExportSection()

                Section {
                    LabeledContent("Version", value: Self.versionText)
                        .accessibilityIdentifier("appVersion")
                    Link("Privacy policy", destination: Self.privacyPolicyURL)
                        .accessibilityIdentifier("privacyPolicy")
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
    }
}

extension SettingsView {
    @ViewBuilder
    var coachSection: some View {
        Section {
            if AICoach.isAvailable {
                Toggle("Verdict after each workout", isOn: $coachVerdict)
                    .accessibilityIdentifier("coachVerdictSetting")
            }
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
                        refreshCoach()
                    }
                }))
                .accessibilityIdentifier("coachNudges")
            if coachEnabled {
                DatePicker("Time", selection: Binding(
                    get: { Calendar.current.date(bySettingHour: coachMinute / 60, minute: coachMinute % 60, second: 0, of: Date()) ?? Date() },
                    set: { date in
                        let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
                        coachMinute = (parts.hour ?? 17) * 60 + (parts.minute ?? 30)
                        refreshCoach()
                    }), displayedComponents: .hourAndMinute)
                Button("Send a sample now") {
                    CoachNotifications.shared.sendSample(workouts: workouts, cardioDates: health.cardio.map(\.date))
                }
                .accessibilityIdentifier("coachSample")
            }
            if coachBlocked {
                Text("Notifications are turned off for Next Up. Turn them on in the iPhone Settings app under Notifications, then try again.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        } header: {
            Text("Coach")
        } footer: {
            Text((AICoach.isAvailable ? "The verdict is a two-line take on each workout, one tip for next time, and a heads-up when your split misses a muscle. Apple Intelligence writes it on this iPhone from the app's own numbers; nothing is sent anywhere.\n\nNudges: a" : "A") + " short, encouraging note when you've gone a day or so longer than usual without training: a record to beat, how last time went, your streak, or a quick pep talk. At most one a day, at the time you pick. If a few go by without a workout, they space out and then stop until you train again. Everything stays on this iPhone.")
        }
    }

    private func refreshCoach() {
        CoachNotifications.shared.refresh(workouts: workouts, cardioDates: health.cardio.map(\.date))
    }

    /// The published privacy policy (a Google Site; the text is in docs/privacy.md). Also goes in App Store Connect.
    static let privacyPolicyURL = URL(string: "https://sites.google.com/view/next-up-privacy-policy")!

    /// "1.0 (build 12)", matching the version and build TestFlight shows.
    static var versionText: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "\(version) (build \(build))"
    }
}

struct RepRangeList: View {
    let group: MuscleGroup
    @Environment(\.modelContext) private var context
    @Query private var prefs: [ExercisePrefs]

    var body: some View {
        List {
            ForEach(ExerciseCatalog.all.filter { $0.muscle.group == group }) { exercise in
                let range = current(exercise)
                VStack(alignment: .leading, spacing: 6) {
                    Text(exercise.name).font(.headline)
                    Stepper("At least \(range.lowerBound) reps", value: Binding(
                        get: { range.lowerBound },
                        set: { save(exercise, low: $0, high: max(range.upperBound, $0 + 1)) }), in: 1...29)
                    Stepper("Up to \(range.upperBound) reps", value: Binding(
                        get: { range.upperBound },
                        set: { save(exercise, low: min(range.lowerBound, $0 - 1), high: $0) }), in: 2...30)
                }
                .padding(.vertical, 4)
            }
        }
        .navigationTitle(group.title)
        .navigationBarTitleDisplayMode(.inline)
    }

    private func current(_ exercise: ExerciseDef) -> ClosedRange<Int> {
        Store.rangeOverrides(prefs)[exercise.id] ?? exercise.range
    }

    private func save(_ exercise: ExerciseDef, low: Int, high: Int) {
        let low = max(1, low)
        let high = max(low + 1, high)
        if let existing = prefs.first(where: { $0.exerciseID == exercise.id }) {
            existing.repLow = low
            existing.repHigh = high
        } else {
            context.insert(ExercisePrefs(exerciseID: exercise.id, repLow: low, repHigh: high))
        }
        context.saveOrReport()
    }
}


/// Short steps to the Health app switches for Next Up, with a button that opens Health.
/// iOS shows its permission sheet only once, so after that this is the only way to change them.
struct HealthFixSteps: View {
    @EnvironmentObject private var health: HealthService
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("1. Open the Health app")
            Text("2. Tap your picture at the top right")
            Text("3. Tap Apps, then Next Up")
            Text("4. Tap Turn On All, or Change Access to pick")
        }
        .font(.subheadline)
        .accessibilityElement(children: .combine)
        Text("Next Up not in the list? Try iPhone Settings > Privacy & Security > Health > Next Up.")
            .font(.footnote)
            .foregroundStyle(.secondary)
        Button("Open the Health app") { openURL(HealthService.healthAppURL) }
            .accessibilityIdentifier("openHealth")
        Button("Check again") { Task { await health.refresh() } }
    }
}

/// Opened from the Today card when nothing is switched on, so the steps are one tap away.
struct HealthFixSheet: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var health: HealthService

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text("Workout saving is off. We found no cardio or body weight. If you expected data, check access in Health.")
                        .font(.subheadline)
                    HealthFixSteps()
                }
            }
            .navigationTitle("Apple Health access")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            // Close by itself once something is switched on and the person comes back.
            .onChange(of: health.access) { _, access in if access != .nothingOn { dismiss() } }
        }
    }
}
