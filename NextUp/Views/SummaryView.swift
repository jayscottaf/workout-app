import SwiftUI
import SwiftData

/// Post-workout summary (and the detail view when opening a past workout from the calendar).
struct SummaryView: View {
    /// Redraws every weight when pounds or kilograms is changed in Settings.
    @AppStorage(Units.key) private var weightUnit = WeightUnit.lb.rawValue
    let workout: Workout
    var isFresh = false
    let onDone: () -> Void

    @Environment(\.modelContext) private var context
    @Query(sort: \Workout.startedAt, order: .reverse) private var workouts: [Workout]
    @Query private var exercisePrefs: [ExercisePrefs]
    @AppStorage("weeklyGoal") private var weeklyGoal = 3
    @AppStorage(CardioSetting.key) private var cardioCounts = true
    @EnvironmentObject private var health: HealthService
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var confirmDelete = false
    @State private var appeared = false
    @State private var editing = false
    @State private var previewShare = false
    @State private var includePrevious = false
    /// "Muscles worked" and "What you did" open with a tap. A past workout opens with its sets showing: they are what you came for.
    @State private var showMuscles = false
    @State private var showSets: Bool?
    private var setsOpen: Bool { showSets ?? !isFresh }
    /// The muscle row that is open to show its parts.
    @State private var openMuscle: Muscle?
    @Query(sort: \Gym.createdAt) private var gyms: [Gym]
    @ObservedObject private var routine = RoutineStore.shared
    /// The on-device coach's verdict, on phones with Apple Intelligence.
    @AppStorage(AICoach.settingKey) private var coachOn = true
    @AppStorage(CoachGapSnooze.key) private var gapSnoozed = ""
    @State private var brief: CoachBrief.Brief?
    @State private var thinking = false
    /// The balance gap, worked out once when the screen opens so it doesn't change under your thumb.
    @State private var gap: CoachBrief.Gap?
    /// The gap you just added to your routine, for Undo.
    @State private var added: CoachBrief.Gap?

    var body: some View {
        let records = workout.prSets
        let gym = gyms.first { $0.id == workout.gymID }
        let status = Streak.status(dates: Store.finished(workouts).map(\.startedAt),
                                   cardioDates: cardioCounts ? health.cardio.map(\.date) : [], goal: weeklyGoal)

        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    CapsLabel(isFresh ? "Workout done" : "Workout", color: Theme.volt)
                    Text(workout.title)
                        .scaledTitle(dynamicTypeSize.isAccessibilitySize ? 34 : 38)
                        .tracking(-0.8)
                        .minimumScaleFactor(0.7)
                        .lineLimit(dynamicTypeSize.isAccessibilitySize ? 3 : 1)
                        .accessibilityAddTraits(.isHeader)
                    Text(subtitle)
                        .scaledFont(15)
                        .foregroundStyle(Theme.muted)
                }
                .padding(.bottom, 8)

                if !records.isEmpty {
                    recordsCard(records)
                        .scaleEffect(appeared || !isFresh ? 1 : 0.9)
                        .opacity(appeared || !isFresh ? 1 : 0)
                }

                if showsCoach {
                    coachCard
                } else {
                    VStack(alignment: .leading, spacing: 10) {
                        CapsLabel("What it means")
                        AmountText(Store.summaryText(workout, workouts: workouts, gym: gym?.info,
                                                     rangeOverrides: Store.rangeOverrides(exercisePrefs)))
                            .scaledFont(15)
                            .lineSpacing(3)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .card()
                }

                // At the largest text three across cut the numbers off, so they go one under another.
                let stats = dynamicTypeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 12))
                stats {
                    stat(durationText, "time")
                    stat("\(workout.completedSets.count)", workout.completedSets.count == 1 ? "set" : "sets")
                    stat(Int(Units.shown(workout.totalVolume)).formatted(), "\(Units.symbol) moved")
                }

                if isFresh { weekCard(status) }

                musclesCard

                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 12) {
                        foldHeader("What you did", detail: exerciseCount, open: setsOpen, id: "whatYouDid") { showSets = !setsOpen }
                        Button("Edit") { editing = true }
                            .scaledFont(14, weight: .semibold)
                            .foregroundStyle(Theme.volt)
                            .frame(minWidth: 44, minHeight: 44, alignment: .trailing)
                            .contentShape(Rectangle())
                            .buttonStyle(.plain)
                            .accessibilityLabel("Edit this workout")
                            .accessibilityIdentifier("editWorkout")
                    }
                    if setsOpen {
                        ForEach(workout.sortedEntries) { entry in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(entry.name).scaledFont(15, weight: .bold)
                                AmountText(setsLine(entry))
                                    .scaledFont(14)
                                    .monospacedDigit()
                                    .foregroundStyle(Theme.muted)
                            }
                        }
                    }
                }
                .card()

                shareButton

                if Store.canReopen(workout) {
                    Button {
                        keepGoing()
                    } label: {
                        Label("Keep going: add exercises or sets", systemImage: "plus")
                            .scaledFont(15, weight: .semibold)
                            .padding(.horizontal, 12).padding(.vertical, 6)
                            .frame(maxWidth: .infinity, minHeight: 48)
                            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Theme.line, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("keepGoing")
                }

                if !isFresh {
                    Button("Delete this workout", role: .destructive) { confirmDelete = true }
                        .scaledFont(15, weight: .semibold)
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 28)
            .padding(.bottom, 16)
        }
        .screen()
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 10) {
                if workout.savedToHealth {
                    Label("Saved to Apple Health", systemImage: "checkmark")
                        .scaledFont(13)
                        .foregroundStyle(Theme.muted)
                } else if isFresh, health.connected, let end = workout.endedAt {
                    if WatchLink.shared.watchSavesToHealth(workout.id) {
                        Text("Waiting for Apple Watch to confirm Health save").scaledFont(13)
                    } else if !health.savingAllowed {
                        Text("Workout saved in Next Up. Health saving is off.").scaledFont(13)
                    } else if health.lastError != nil {
                        Button("Saved in Next Up · Retry Apple Health") {
                            Task {
                                if await health.saveLifting(id: workout.id, start: workout.startedAt, end: end) {
                                    workout.savedToHealth = true
                                    context.saveOrReport()
                                }
                            }
                        }.scaledFont(14)
                    }
                }
                Button("Done", action: onDone)
                    .buttonStyle(PrimaryButtonStyle(fill: Theme.text, foreground: Theme.onVolt))
                    .accessibilityIdentifier("summaryDone")
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 10)
            .background(Theme.bg)
        }
        .task(id: editing) {
            if !editing { await loadCoach() }
        }
        .onAppear {
            guard isFresh else { return }
            withAnimation(.spring(duration: 0.6, bounce: 0.4).delay(0.15)) { appeared = true }
            if !records.isEmpty { Haptics.success() }
        }
        .sheet(isPresented: $editing) { EditWorkoutSheet(workout: workout) }
        .confirmationDialog("Delete this workout? Its sets will no longer count toward suggestions or records.",
                            isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete workout", role: .destructive) {
                onDone()
                let store = context
                let removed = workout
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                    store.delete(removed)
                    store.saveOrReport()
                }
            }
            Button("Keep it", role: .cancel) {}
        }
    }

    /// Sets per muscle: as the main target, and as a helper (for example biceps on a row).
    @ViewBuilder
    private var musclesCard: some View {
        let items = workout.sortedEntries.map { (exerciseID: $0.exerciseID, sets: $0.completedSets.count) }
        let work = MuscleMap.work(items)
        let main = work.filter { $0.mainSets > 0 }
        let helpersOnly = work.filter { $0.mainSets == 0 }
        if !work.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                foldHeader("Muscles worked", detail: main.map(\.muscle.title).joined(separator: ", "),
                           open: showMuscles, id: "musclesToggle") { showMuscles.toggle() }
                if showMuscles {
                ForEach(main, id: \.muscle) { item in
                    let split = MuscleParts.hasParts(item.muscle)
                    let open = openMuscle == item.muscle
                    Button {
                        withAnimation(.easeInOut(duration: 0.2)) { openMuscle = open ? nil : item.muscle }
                    } label: {
                    // At the largest text the numbers go under the muscle, so no word splits.
                    let row = dynamicTypeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
                                                                 : AnyLayout(HStackLayout(alignment: .firstTextBaseline))
                    row {
                        HStack(alignment: .firstTextBaseline) {
                            Text(item.muscle.title).scaledFont(15, weight: .semibold)
                            if split {
                                Image(systemName: "chevron.down")
                                    .scaledFont(10, weight: .heavy)
                                    .foregroundStyle(Theme.muted)
                                    .rotationEffect(.degrees(open ? 180 : 0))
                            }
                        }
                        if !dynamicTypeSize.isAccessibilitySize { Spacer(minLength: 8) }
                        Text(Self.setsText(item.mainSets))
                            .scaledFont(15, weight: .bold)
                            .monospacedDigit()
                        if item.helperSets > 0 {
                            Text("+ \(item.helperSets) helping")
                                .scaledFont(13)
                                .monospacedDigit()
                                .foregroundStyle(Theme.muted)
                        }
                    }
                    .frame(maxWidth: .infinity, minHeight: 28, alignment: .leading)
                    .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .allowsHitTesting(split)
                    .accessibilityRemoveTraits(split ? [] : .isButton)
                    .accessibilityElement(children: .combine)
                    .accessibilityHint(split ? (open ? "Hides its parts" : "Shows sets for each part") : "")
                    .accessibilityIdentifier("worked-\(item.muscle.rawValue)")
                    if open {
                        Text(MuscleParts.sets(items, muscle: item.muscle)
                            .map { "\($0.part) \($0.sets)" }.joined(separator: " · "))
                            .scaledFont(13)
                            .monospacedDigit()
                            .foregroundStyle(Theme.muted)
                            .padding(.leading, 12)
                            .accessibilityIdentifier("workedParts")
                    }
                }
                if !helpersOnly.isEmpty {
                    Text("Also helped: " + helpersOnly.map { "\($0.muscle.title) \($0.helperSets)" }.joined(separator: " · "))
                        .scaledFont(13)
                        .monospacedDigit()
                        .foregroundStyle(Theme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                }
            }
            .card()
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("musclesWorked")
        }
    }

    private var exerciseCount: String {
        let count = workout.sortedEntries.count
        return "\(count) exercise\(count == 1 ? "" : "s")"
    }

    /// The title of a section that opens with a tap, with a short line about what is inside while it is closed.
    private func foldHeader(_ title: String, detail: String, open: Bool, id: String, toggle: @escaping () -> Void) -> some View {
        Button {
            withAnimation(.easeInOut(duration: 0.2)) { toggle() }
        } label: {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 3) {
                    CapsLabel(title)
                    if !open {
                        Text(detail)
                            .scaledFont(14)
                            .foregroundStyle(Theme.muted)
                            .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 1)
                            .multilineTextAlignment(.leading)
                    }
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.down")
                    .scaledFont(12, weight: .heavy)
                    .foregroundStyle(Theme.muted)
                    .rotationEffect(.degrees(open ? 180 : 0))
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityValue(open ? "Open" : detail)
        .accessibilityHint(open ? "Hides the details" : "Shows the details")
        .accessibilityIdentifier(id)
    }

    // MARK: coach

    /// The coach card shows only where the on-device AI can run, when it is switched on, and when it has something to say.
    private var showsCoach: Bool {
        AICoach.isAvailable && coachOn && (brief != nil || thinking)
    }

    private var coachCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: "sparkles")
                    .scaledFont(12, weight: .bold)
                    .foregroundStyle(Theme.volt)
                    .accessibilityHidden(true)
                CapsLabel("Coach")
            }
            if let brief {
                AmountText(brief.verdict)
                    .scaledFont(16, weight: .semibold)
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("coachVerdict")
                if !brief.tip.isEmpty {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Next time")
                            .scaledFont(13, weight: .bold)
                            .foregroundStyle(Theme.muted)
                        AmountText(brief.tip)
                            .scaledFont(15)
                            .lineSpacing(2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("coachTip")
                }
            } else {
                HStack(spacing: 8) {
                    ProgressView()
                    Text("Looking over your workout…")
                        .scaledFont(15)
                        .foregroundStyle(Theme.muted)
                }
                .frame(minHeight: 44)
            }
            if isFresh, let gap = added ?? gap {
                Divider().overlay(Theme.line)
                gapRow(gap)
            }
        }
        .card()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("coachCard")
    }

    @ViewBuilder
    private func gapRow(_ gap: CoachBrief.Gap) -> some View {
        if added != nil {
            HStack(alignment: .firstTextBaseline) {
                Text("Added \(gap.exercise.name) to \(gap.dayTitle).")
                    .scaledFont(15)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                Button("Undo") { undoGap(gap) }
                    .scaledFont(15, weight: .semibold)
                    .foregroundStyle(Theme.volt)
                    .frame(minWidth: 44, minHeight: 36)
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("coachGapUndo")
            }
        } else {
            VStack(alignment: .leading, spacing: 8) {
                Text(gap.text)
                    .scaledFont(15, weight: .semibold)
                    .fixedSize(horizontal: false, vertical: true)
                let actions = dynamicTypeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                                                                 : AnyLayout(HStackLayout(spacing: 10))
                actions {
                    Button {
                        addGap(gap)
                    } label: {
                        Label(gap.addText, systemImage: "plus")
                            .scaledFont(14, weight: .semibold)
                            .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 2)
                            .multilineTextAlignment(.leading)
                            .padding(.horizontal, 12)
                            .frame(minHeight: 40)
                            .background(Theme.volt.opacity(0.15), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("coachGapAdd")
                    Button("Not now") {
                        gapSnoozed = CoachGapSnooze.adding(gap.muscle, to: gapSnoozed)
                        withAnimation(.easeInOut(duration: 0.2)) { self.gap = nil }
                    }
                    .scaledFont(14, weight: .semibold)
                    .foregroundStyle(Theme.muted)
                    .frame(minHeight: 40)
                    .buttonStyle(.plain)
                }
            }
            .accessibilityIdentifier("coachGap")
        }
    }

    private func addGap(_ gap: CoachBrief.Gap) {
        guard routine.days.indices.contains(gap.dayIndex) else { return }
        routine.days[gap.dayIndex].add(gap.exercise.id)
        Haptics.tap()
        withAnimation(.easeInOut(duration: 0.2)) { added = gap }
    }

    private func undoGap(_ gap: CoachBrief.Gap) {
        if routine.days.indices.contains(gap.dayIndex),
           let index = routine.days[gap.dayIndex].slots.lastIndex(of: gap.exercise.id) {
            routine.days[gap.dayIndex].remove(at: index)
        }
        withAnimation(.easeInOut(duration: 0.2)) { added = nil }
    }

    private func loadCoach() async {
        guard isFresh, AICoach.isAvailable, coachOn else { return }
        // Never reuse a verdict from before an edit or a reopened workout.
        brief = nil
        thinking = true
        let made = await AICoach.brief(for: coachInput)
        guard !Task.isCancelled else { return }
        withAnimation(.easeInOut(duration: 0.25)) {
            brief = made
            thinking = false
        }
        if isFresh, gap == nil, added == nil {
            let gym = gyms.first { $0.id == workout.gymID }?.info
            gap = CoachBrief.gap(history: Store.history(workouts), days: routine.days, gym: gym,
                                 dismissed: CoachGapSnooze.snoozed(gapSnoozed))
        }
    }

    // MARK: send to ChatGPT

    private var coachInput: CoachBrief.Input {
        CoachBrief.input(for: workout, workouts: workouts, gyms: gyms,
                         rangeOverrides: Store.rangeOverrides(exercisePrefs))
    }

    private var shareButton: some View {
        Button {
            includePrevious = false
            previewShare = true
        } label: {
            Label("Share workout summary", systemImage: "bubble.left.and.text.bubble.right")
                .scaledFont(15, weight: .semibold)
                .padding(.horizontal, 12).padding(.vertical, 6)
                .frame(maxWidth: .infinity, minHeight: 48)
                .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Theme.line, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .sheet(isPresented: $previewShare) {
            let text = WorkoutShareText.make(workout, input: coachInput, includePrevious: includePrevious)
            NavigationStack {
                Form {
                    Section {
                        Toggle("Include previous sets and next plan", isOn: $includePrevious)
                    } footer: {
                        Text("Review your workout title and exercise names. Gym names and machine notes are omitted.")
                    }
                    Section("What you'll share") {
                        Text(text).textSelection(.enabled)
                    }
                    ShareLink(item: text) { Label("Share this text", systemImage: "square.and.arrow.up") }
                }
                .navigationTitle("Preview summary")
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { previewShare = false } }
                }
            }
        }
        .accessibilityHint("Review the text and choose whether to include previous sets.")
        .accessibilityIdentifier("sendToChatGPT")
    }

    private static func setsText(_ count: Int) -> String { count == 1 ? "1 set" : "\(count) sets" }

    private func keepGoing() {
        if isFresh {
            // Still inside the workout screen: it switches back to logging by itself.
            Store.reopen(workout, context: context)
        } else {
            // Opened from the calendar: close this sheet first, then the workout screen opens.
            onDone()
            let store = context
            let reopened = workout
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                Store.reopen(reopened, context: store)
            }
        }
    }

    private var subtitle: String {
        var parts = [workout.startedAt.longDay]
        if !workout.gymName.isEmpty { parts.append(workout.gymName) }
        if workout.isQuick { parts.append("20 minute version") }
        return parts.joined(separator: " · ")
    }

    private var durationText: String {
        let seconds = Int((workout.endedAt ?? Date()).timeIntervalSince(workout.startedAt))
        return String(format: "%d:%02d", seconds / 60, seconds % 60)
    }

    private func setsLine(_ entry: ExerciseEntry) -> String {
        entry.completedSets.map { set in
            if entry.exercise?.isAssisted == true { return "\(Fmt.weight(set.weight)) help × \(set.reps)" }
            return entry.isTimed ? (set.weight > 0 ? "\(Fmt.weight(set.weight)) · \(set.reps) sec" : "\(set.reps) sec")
                : set.weight > 0 ? "\(Fmt.weight(set.weight)) × \(set.reps)" : "\(set.reps) reps"
        }.joined(separator: ",  ")
    }

    private func stat(_ value: String, _ label: String) -> some View {
        let layout = dynamicTypeSize.isAccessibilitySize ? AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 10))
                                                        : AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
        return layout {
            Text(value)
                .scaledTitle(24)
                .monospacedDigit()
                .minimumScaleFactor(0.6)
                .lineLimit(1)
            Text(label)
                .scaledFont(12)
                .foregroundStyle(Theme.muted)
        }
        .card(padding: 14, radius: 20)
        .accessibilityElement(children: .combine)
    }

    private func recordsCard(_ records: [SetEntry]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Image(systemName: "trophy.fill").scaledFont(22, weight: .bold)
                Text("\(records.count) personal record\(records.count == 1 ? "" : "s")")
                    .scaledTitle(22)
            }
            VStack(spacing: 8) {
                ForEach(records) { set in
                    // At the largest text the weight goes under the name, so neither splits.
                    let row = dynamicTypeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                                                                 : AnyLayout(HStackLayout(spacing: 8))
                    row {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(set.entry?.name ?? "Exercise").scaledFont(15, weight: .heavy)
                            Text(set.prKind?.text(weight: set.weight, reps: set.reps) ?? "Personal record")
                                .scaledFont(13)
                                .foregroundStyle(Theme.onVoltSoft)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        Text(set.weight > 0 ? "\(Fmt.weight(set.weight)) × \(set.reps)" : "\(set.reps) reps")
                            .scaledFont(18, weight: .heavy, design: .rounded)
                            .monospacedDigit()
                            .fixedSize()
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)
                    .background(Theme.onVolt.opacity(0.1), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
            }
        }
        .foregroundStyle(Theme.onVolt)
        .card(padding: 20, radius: 28, color: Theme.volt)
    }

    private func weekCard(_ status: WeekStatus) -> some View {
        let layout = dynamicTypeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
                                                        : AnyLayout(HStackLayout(spacing: 14))
        return layout {
            VStack(alignment: .leading, spacing: 3) {
                Text(status.goalReached
                     ? "Week goal reached: \(status.thisWeek) of \(status.goal)"
                     : "\(status.thisWeek) of \(status.goal) this week")
                    .scaledFont(16, weight: .bold)
                Text(weekDetail(status))
                    .scaledFont(13)
                    .foregroundStyle(Theme.muted)
            }
            if !dynamicTypeSize.isAccessibilitySize { Spacer(minLength: 0) }
            HStack(spacing: 4) {
                ForEach(0..<status.goal, id: \.self) { i in
                    Capsule()
                        .fill(i < status.thisWeek ? Theme.volt : Theme.line)
                        .frame(width: 12, height: 28)
                }
            }
            .accessibilityHidden(true)
        }
        .card()
        .accessibilityElement(children: .combine)
    }

    private func weekDetail(_ status: WeekStatus) -> String {
        let mix = status.cardio > 0 ? "\(WeekText.breakdown(lifts: status.lifts, cardio: status.cardio)). " : ""
        return mix + streakDetail(status)
    }

    private func streakDetail(_ status: WeekStatus) -> String {
        if status.goalReached {
            return status.streak > 1 ? "That makes \(status.streak) weeks in a row" : "First week of a new streak"
        }
        return "\(status.remaining) more to reach your weekly goal"
    }
}
