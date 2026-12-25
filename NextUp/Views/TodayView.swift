import SwiftUI
import SwiftData

/// Home screen: offers whichever day is next, plus add-ons, weekly goal and cardio.
struct TodayView: View {
    /// Redraws every weight when pounds or kilograms is changed in Settings.
    @AppStorage(Units.key) private var weightUnit = WeightUnit.lb.rawValue
    let onStart: (Workout) -> Void

    @Environment(\.modelContext) private var context
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @EnvironmentObject private var health: HealthService
    @Query(sort: \Workout.startedAt, order: .reverse) private var workouts: [Workout]
    @Query(sort: \Gym.createdAt) private var gyms: [Gym]
    @Query private var prefs: [ExercisePrefs]
    @AppStorage("currentGymID") private var currentGymID = ""
    @AppStorage("weeklyGoal") private var weeklyGoal = 3
    @AppStorage(CardioSetting.key) private var cardioCounts = true
    @AppStorage("absEveryDays") private var absEveryDays = 3
    /// "Not now" on Connect Apple Health. It stays in Settings.
    @AppStorage("hideHealthOffer") private var hideHealthOffer = false
    /// The month whose recap was opened from here, so the row goes once it has been read.
    @AppStorage("recapSeen") private var recapSeen = ""

    @State private var includeAbs = false
    @State private var extras: [String] = []
    /// Whether the optional exercises are open under their button.
    @State private var showAddOns = false
    @State private var dayOverride: DayType?
    @State private var showSettings = false
    @State private var showHealthFix = false
    @State private var showRoutine = false
    @State private var equipmentGym: Gym?
    @ObservedObject private var routine = RoutineStore.shared
    /// A coach nudge you tapped, shown here in full.
    @ObservedObject private var coach = CoachNotifications.shared
    @State private var showRecap = false
    /// Today's exercises after "Edit today" (swaps, removals, additions, order). nil = the routine as planned.
    @State private var customPlan: [PlannedExercise]?
    @State private var editingToday = false
    /// Whether the day's muscles are open as tags. One line by default.
    @State private var showMuscles = false
    /// The muscle tag that is open to show its parts (upper, middle, lower chest...).
    @State private var openTag: Muscle?
    /// A muscle part with nothing today that you tapped, to pick an exercise for it.
    @State private var focusPart: MusclePart?

    private var currentGym: Gym? {
        gyms.first { $0.id.uuidString == currentGymID } ?? gyms.first
    }

    var body: some View {
        let history = Store.history(workouts)
        let gym = currentGym
        // A day picked by hand is looked up again, so edits to the routine show straight away.
        let day = dayOverride.flatMap { picked in routine.days.first { $0.id == picked.id } } ?? Rotation.nextDay(history: history)
        let overrides = Store.rangeOverrides(prefs)
        let plan = customPlan ?? Planner.plan(day: day, includeAbs: includeAbs, quick: false, gym: gym?.info, history: history,
                                               rangeOverrides: overrides)
        let status = Streak.status(dates: Store.finished(workouts).map(\.startedAt),
                                   cardioDates: cardioCounts ? health.cardio.map(\.date) : [], goal: weeklyGoal)
        let active = workouts.first { $0.endedAt == nil }

        ScrollView {
            VStack(spacing: 12) {
                header(gym: gym)
                if let card = coach.opened, active == nil {
                    coachCard(card, day: day, history: history, gym: gym, overrides: overrides)
                }
                if let active {
                    resumeCard(active)
                } else {
                    hero(day: day, plan: plan, history: history, gym: gym, overrides: overrides)
                }
                weekCard(status)
                let offer = active == nil ? addOns(plan: plan, history: history, gym: gym) : nil
                CardioActions {
                    if offer != nil { addOnsButton }
                }
                if let offer, showAddOns {
                    addOnList(offer, history: history, gym: gym)
                }
                if showsRecapRow { recapRow }
                cardioCard
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 24)
        }
        .screen()
        .onChange(of: currentGymID) { _, _ in
            customPlan = nil
            extras = []
            openTag = nil
        }
        .sheet(isPresented: $showSettings) { SettingsView() }
        .sheet(isPresented: $showHealthFix) { HealthFixSheet() }
        .sheet(isPresented: $showRoutine) { RoutineSheet() }
        .sheet(item: $equipmentGym) { item in GymEquipmentSheet(gym: item) }
        .sheet(isPresented: $showRecap, onDismiss: { recapSeen = recapKey }) { RecapSheet(month: previousMonth) }
        .sheet(isPresented: $editingToday) {
            TodayEditSheet(day: day, plan: plan, gym: gym, history: history, overrides: overrides) { edited, saveToRoutine in
                editingToday = false
                if saveToRoutine {
                    save(edited, to: day)
                    customPlan = nil
                } else {
                    customPlan = edited
                }
            }
        }
        .sheet(item: $focusPart) { part in
            AddExerciseSheet(gym: gym, excluded: Set(plan.map(\.exercise.id)), current: plan.map(\.exercise.id),
                             focus: part) { exercise in
                // Added for today only, as an extra: done here, it comes back next time on this day.
                var added = Planner.planExercise(exercise, slotID: nil, gym: gym?.info, history: history,
                                                 rangeOverrides: overrides, quick: false)
                added.isExtra = true
                customPlan = plan + [added]
                focusPart = nil
                Haptics.tap()
            }
        }
        // Today's edits belong to this day at this gym.
        .onChange(of: dayOverride?.id) { customPlan = nil; openTag = nil }
        .onChange(of: currentGymID) { customPlan = nil }
        // A nudge tapped while Settings was open: close it so the card shows.
        .onChange(of: coach.opened) { _, card in if card != nil { showSettings = false } }
    }

    // MARK: header

    private func header(gym: Gym?) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            titleRow(gym: gym)
            // The largest text leaves no room beside the title for the gym's name.
            if dynamicTypeSize.isAccessibilitySize { gymMenu(gym) }
        }
    }

    private func gymMenu(_ gym: Gym?) -> some View {
        Menu {
            ForEach(gyms) { item in
                Button {
                    currentGymID = item.id.uuidString
                } label: {
                    if item.id == gym?.id {
                        Label(item.name, systemImage: "checkmark")
                    } else {
                        Text(item.name)
                    }
                }
            }
            if let gym {
                Divider()
                Button { equipmentGym = gym } label: {
                    Label("Equipment at \(gym.name)", systemImage: "checklist")
                }
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "mappin.circle.fill").foregroundStyle(Theme.volt)
                Text(gym?.name ?? "No gym")
                    .scaledFont(14, weight: .semibold)
                    .lineLimit(1)
                Image(systemName: "chevron.down").scaledFont(10, weight: .heavy).foregroundStyle(Theme.muted)
            }
            .padding(.horizontal, 14)
            .frame(minHeight: 44)
            .background(Theme.surface, in: Capsule())
        }
        .accessibilityLabel("Current gym: \(gym?.name ?? "none"). Change gym")
    }

    private func titleRow(gym: Gym?) -> some View {
        HStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: 2) {
                CapsLabel(Date().longDay)
                Text("Today")
                    .scaledTitle(34)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .accessibilityAddTraits(.isHeader)
            }
            Spacer()
            if !dynamicTypeSize.isAccessibilitySize { gymMenu(gym) }
            CircleIconButton(systemName: "gearshape.fill", label: "Settings", fill: Theme.surface, foreground: Theme.muted) {
                showSettings = true
            }
        }
    }

    // MARK: hero

    private func hero(day: DayType, plan: [PlannedExercise], history: History, gym: Gym?,
                      overrides: [String: ClosedRange<Int>]) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            // At the largest text these go one under another, so no word splits.
            let heading = dynamicTypeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                                                             : AnyLayout(HStackLayout())
            heading {
                CapsLabel("Next up · day \(day.number) of \(routine.days.count)", color: Theme.onVolt)
                if !dynamicTypeSize.isAccessibilitySize { Spacer() }
                Menu {
                    Section {
                        if customPlan == nil {
                            Button("Start the 20 minute version", systemImage: "timer") {
                                start(day: day, quick: true, history: history, gym: gym, overrides: overrides)
                            }
                            .disabled(plan.isEmpty)
                        }
                        Button("Edit today's exercises", systemImage: "list.bullet") { editingToday = true }
                    }
                    Section("Do another day") {
                        ForEach(DayType.allCases, id: \.self) { option in
                            Button(option.title) { dayOverride = option }
                        }
                    }
                    Section {
                        Button("Edit my routine", systemImage: "slider.horizontal.3") { showRoutine = true }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text("Change")
                        Image(systemName: "chevron.down")
                    }
                    .scaledFont(13, weight: .bold)
                    .foregroundStyle(Theme.onVolt)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
                }
                .menuOrder(.fixed)
                .accessibilityLabel("Change: 20 minute version, today's exercises, another day or your routine")
                .accessibilityIdentifier("changeMenu")
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(day.title)
                    // A little smaller at the largest text, so "Shoulders" fits on a line.
                    .scaledTitle(dynamicTypeSize.isAccessibilitySize ? 30 : 36)
                    .tracking(-0.8)
                    .minimumScaleFactor(0.7)
                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? 3 : 1)
                Text("\(plan.count) exercises · about \(Planner.estimateMinutes(plan)) min · \(lastDone(day))")
                    .scaledFont(15, weight: .medium)
                    .foregroundStyle(Theme.onVoltSoft)
                muscleTags(plan.map(\.exercise.id))
                if customPlan != nil {
                    HStack(spacing: 14) {
                        Text("Changed for today")
                        Button("Undo") { customPlan = nil }
                            .underline()
                            .buttonStyle(.plain)
                            .frame(minWidth: 44, minHeight: 44)
                            .contentShape(Rectangle())
                            .accessibilityLabel("Undo today's changes")
                            .accessibilityIdentifier("undoToday")
                    }
                    .scaledFont(13, weight: .bold)
                }
            }
            Button("Start workout") {
                start(day: day, quick: false, history: history, gym: gym, overrides: overrides)
            }
            .buttonStyle(PrimaryButtonStyle(fill: Theme.onVolt, foreground: Theme.text, height: 52))
            .accessibilityIdentifier("startWorkout")
            .disabled(plan.isEmpty)
        }
        .foregroundStyle(Theme.onVolt)
        .card(padding: 22, radius: 28, color: Theme.volt)
    }

    private func resumeCard(_ active: Workout) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            CapsLabel("Workout in progress", color: Theme.onVolt)
            Text(active.title)
                .scaledTitle(dynamicTypeSize.isAccessibilitySize ? 30 : 36)
                .minimumScaleFactor(0.7)
                .lineLimit(dynamicTypeSize.isAccessibilitySize ? 3 : 1)
            Text("\(active.completedSets.count) sets logged so far")
                .scaledFont(15, weight: .medium)
                .foregroundStyle(Theme.onVoltSoft)
            Button("Pick up where you left off") { onStart(active) }
                .buttonStyle(PrimaryButtonStyle(fill: Theme.onVolt, foreground: Theme.text, height: 52))
        }
        .foregroundStyle(Theme.onVolt)
        .card(padding: 22, radius: 28, color: Theme.volt)
    }

    /// Main muscles on one line; tap to open them as tags. Muscles split into parts (chest, triceps, biceps, shoulders) open to show
    /// which exercise works which part, for example "Upper: Incline dumbbell press".
    @ViewBuilder
    private func muscleTags(_ ids: [String]) -> some View {
        let muscles = MuscleMap.targets(ids)
        if !muscles.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                // At the largest text Edit goes underneath, so the muscles keep their width.
                let row = dynamicTypeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
                                                             : AnyLayout(HStackLayout(spacing: 8))
                row {
                    Button {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            showMuscles.toggle()
                            if !showMuscles { openTag = nil }
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Text(muscles.map(\.title).joined(separator: ", "))
                                .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 1)
                                .multilineTextAlignment(.leading)
                            Image(systemName: "chevron.down")
                                .scaledFont(9, weight: .heavy)
                                .rotationEffect(.degrees(showMuscles ? 180 : 0))
                        }
                        .scaledFont(13, weight: .semibold)
                        .foregroundStyle(Theme.onVoltSoft)
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Works " + muscles.map(\.title).joined(separator: ", "))
                    .accessibilityHint(showMuscles ? "Hides the details" : "Shows which exercise works what")
                    .accessibilityIdentifier("showMuscles")
                    if !dynamicTypeSize.isAccessibilitySize { Spacer(minLength: 0) }
                    Button { editingToday = true } label: {
                        Text("Edit")
                            .scaledFont(13, weight: .bold)
                            .fixedSize()
                            .frame(minWidth: 44, minHeight: 44, alignment: dynamicTypeSize.isAccessibilitySize ? .leading : .trailing)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Edit the exercises for today")
                    .accessibilityIdentifier("editToday")
                }
                if showMuscles {
                FlowLayout(spacing: 6) {
                    ForEach(muscles, id: \.self) { muscle in
                        let split = MuscleParts.hasParts(muscle)
                        let open = openTag == muscle
                        Button {
                            withAnimation(.easeInOut(duration: 0.2)) { openTag = open ? nil : muscle }
                        } label: {
                            HStack(spacing: 4) {
                                Text(muscle.title)
                                if split {
                                    Image(systemName: "chevron.down")
                                        .scaledFont(9, weight: .heavy)
                                        .rotationEffect(.degrees(open ? 180 : 0))
                                }
                            }
                            .scaledFont(13, weight: .semibold)
                            .foregroundStyle(open ? Theme.volt : Theme.onVolt)
                            .padding(.horizontal, 10)
                            .frame(minHeight: 28)
                            .background(open ? Theme.onVolt : Theme.onVolt.opacity(0.1), in: Capsule())
                            .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .allowsHitTesting(split)
                        .accessibilityRemoveTraits(split ? [] : .isButton)
                        .accessibilityLabel(muscle.title)
                        .accessibilityHint(split ? (open ? "Hides its parts" : "Shows which exercise works which part") : "")
                        .accessibilityIdentifier("tag-\(muscle.rawValue)")
                    }
                }
                if let muscle = openTag, muscles.contains(muscle) {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(MuscleParts.breakdown(ids, muscle: muscle), id: \.part) { row in
                            if row.exercises.isEmpty {
                                // A part nothing works today: tap to pick something for it. No warning, just an offer.
                                Button {
                                    focusPart = MusclePart(muscle: muscle, name: row.part)
                                } label: {
                                    (Text("\(row.part): ").bold().foregroundStyle(Theme.onVolt)
                                     + Text("nothing today · ")
                                     + Text(Image(systemName: "plus")).bold().foregroundStyle(Theme.onVolt)
                                     + Text(" Add one").bold().underline().foregroundStyle(Theme.onVolt))
                                        .scaledFont(13)
                                        .foregroundStyle(Theme.onVoltSoft)
                                        .fixedSize(horizontal: false, vertical: true)
                                        .frame(minHeight: 32, alignment: .leading)
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("\(MuscleParts.label(row.part, of: muscle)): nothing today. Add one")
                                .accessibilityHint("Shows exercises for it that this gym has")
                                .accessibilityIdentifier("addPart-\(row.part)")
                            } else {
                                (Text("\(row.part): ").bold() + Text(row.exercises.joined(separator: ", ")))
                                    .scaledFont(13)
                                    .foregroundStyle(Theme.onVolt)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("tagParts")
                }
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("muscleTags")
        }
    }

    /// "Also change my routine": today's list becomes the day's list. A swapped exercise gets a new
    /// position key so the planner does not bring back what was last done in that spot.
    private func save(_ plan: [PlannedExercise], to day: DayType) {
        guard let index = routine.days.firstIndex(where: { $0.id == day.id }) else { return }
        var updated = routine.days[index]
        let prefix = updated.id + "."
        let old = Dictionary(uniqueKeysWithValues: updated.items.map { ($0.key, $0.exercise) })
        updated.items = plan.filter { !($0.slotID?.hasPrefix("abs.") ?? false) }.map { planned in
            if let slotID = planned.slotID, slotID.hasPrefix(prefix) {
                let key = String(slotID.dropFirst(prefix.count))
                if old[key] == planned.exercise.id { return DaySlot(key: key, exercise: planned.exercise.id) }
            }
            return DaySlot(key: String(UUID().uuidString.prefix(8)), exercise: planned.exercise.id)
        }
        updated.quick = nil
        routine.days[index] = updated
    }

    private func lastDone(_ day: DayType) -> String {
        guard let last = Store.finished(workouts).first(where: { $0.dayRaw == day.id }) else { return "first time" }
        return "last done \(last.startedAt.formatted(.dateTime.month(.abbreviated).day()))"
    }

    private func start(day: DayType, quick: Bool, history: History, gym: Gym?, overrides: [String: ClosedRange<Int>]) {
        var plan: [PlannedExercise]
        if let customPlan, !quick {
            plan = customPlan
            if includeAbs {
                plan += Planner.absPlan(quick: false, gym: gym?.info, history: history, rangeOverrides: overrides,
                                        excluding: Set(plan.map(\.exercise.id)))
            }
        } else {
            plan = Planner.plan(day: day, includeAbs: includeAbs, quick: quick, gym: gym?.info, history: history,
                                rangeOverrides: overrides)
        }
        for id in extras {
            guard let exercise = ExerciseCatalog.exercise(id), !plan.contains(where: { $0.exercise.id == id }) else { continue }
            var extra = Planner.planExercise(exercise, slotID: nil, gym: gym?.info, history: history,
                                             rangeOverrides: overrides, quick: quick)
            extra.isExtra = true
            plan.append(extra)
        }
        // A day with no exercises yet: nothing to start.
        guard !plan.isEmpty else { return }
        let workout = Store.start(plan: plan, day: day, quick: quick, gym: gym, context: context)
        includeAbs = false
        extras = []
        showAddOns = false
        dayOverride = nil
        customPlan = nil
        openTag = nil
        Haptics.tap()
        onStart(workout)
    }

    // MARK: coach

    /// The whole nudge you tapped (a banner can cut it off), with a way to start straight away.
    private func coachCard(_ card: CoachCard, day: DayType, history: History, gym: Gym?,
                           overrides: [String: ClosedRange<Int>]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                CapsLabel("Coach")
                Spacer()
                Button {
                    coach.opened = nil
                } label: {
                    Image(systemName: "xmark")
                        .scaledFont(14, weight: .bold)
                        .foregroundStyle(Theme.muted)
                        .frame(width: 32, height: 32)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close")
            }
            Text(card.title)
                .scaledFont(20, weight: .heavy)
                .fixedSize(horizontal: false, vertical: true)
            Text(card.body)
                .scaledFont(16)
                .fixedSize(horizontal: false, vertical: true)
            Button(card.quick ? "Start the 20-minute \(day.title)" : "Start \(day.title)") {
                coach.opened = nil
                start(day: day, quick: card.quick, history: history, gym: gym, overrides: overrides)
            }
            .buttonStyle(PrimaryButtonStyle(height: 52))
            .accessibilityIdentifier("coachStart")
            Button("Not now") { coach.opened = nil }
                .scaledFont(15, weight: .semibold)
                .foregroundStyle(Theme.muted)
                .frame(maxWidth: .infinity, minHeight: 36)
                .buttonStyle(.plain)
        }
        .card()
        .accessibilityIdentifier("coachCard")
    }

    // MARK: week and streak

    private func weekCard(_ status: WeekStatus) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            ViewThatFits(in: .horizontal) {
                HStack {
                    Text("This week · \(status.thisWeek) of \(status.goal)").fixedSize()
                    Spacer()
                    Text("\(status.streak)-week streak").foregroundStyle(Theme.volt).fixedSize()
                }
                VStack(alignment: .leading) {
                    Text("This week · \(status.thisWeek) of \(status.goal)")
                    Text("\(status.streak)-week streak").foregroundStyle(Theme.volt)
                }
            }.scaledFont(16, weight: .bold)
            SegmentBar(filled: status.thisWeek, total: status.goal)
            if status.cardio > 0 {
                Text(WeekText.breakdown(lifts: status.lifts, cardio: status.cardio))
                    .scaledFont(13)
                    .foregroundStyle(Theme.muted)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .accessibilityIdentifier("weekBreakdown")
            }
            Text(streakHint(status)).scaledFont(13).foregroundStyle(Theme.muted)
            if status.best > status.streak {
                Text("Best: \(status.best) weeks")
                    .scaledFont(13, weight: .semibold)
                    .foregroundStyle(Theme.muted)
                    .accessibilityIdentifier("bestStreak")
            }
        }
        .card()
        .accessibilityElement(children: .combine)
    }

    private func streakHint(_ status: WeekStatus) -> String {
        if status.goalReached { return "Goal reached this week" }
        let more = "\(status.remaining) more this week"
        return status.streak > 0 ? "\(more) keeps it going" : "\(more) starts a streak"
    }

    // MARK: add-ons

    /// What can be added to today: abs when they are due, and ideas for muscles that have been left out. nil when there is nothing to offer.
    private func addOns(plan: [PlannedExercise], history: History, gym: Gym?) -> (abs: Bool, ideas: [ExerciseIdea])? {
        let absOffered = includeAbs || Rotation.absDue(history: history, everyDays: absEveryDays)
        let basePlanIDs = Set(plan.filter { $0.exercise.muscle != .abs }.map(\.exercise.id))
        let ideas = Planner.ideas(history: history, gym: gym?.info, plannedExerciseIDs: basePlanIDs)
        return absOffered || !ideas.isEmpty ? (abs: absOffered, ideas: ideas) : nil
    }

    /// Sits beside Log cardio and fills the rest of its line.
    private var addOnsButton: some View {
        let count = extras.count + (includeAbs ? 1 : 0)
        return Button {
            withAnimation(.easeInOut(duration: 0.2)) { showAddOns.toggle() }
        } label: {
            HStack(spacing: 4) {
                Text(count == 0 ? "Optional exercises" : "Optional · \(count) added")
                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 1)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Image(systemName: "chevron.down")
                    .scaledFont(11, weight: .heavy)
                    .foregroundStyle(Theme.volt)
                    .rotationEffect(.degrees(showAddOns ? 180 : 0))
            }
            .scaledFont(15, weight: .semibold)
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
            .frame(minHeight: 44)
            // Looks like a capsule on one line, and keeps two lines of large text off the curve.
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(count == 0 ? "Optional exercises" : "Optional exercises, \(count) added")
        .accessibilityValue(showAddOns ? "Open" : "Closed")
        .accessibilityHint(showAddOns ? "Hides them" : "Shows what you could add today")
        .accessibilityIdentifier("optionalExercises")
    }

    private func addOnList(_ offer: (abs: Bool, ideas: [ExerciseIdea]), history: History, gym: Gym?) -> some View {
        VStack(spacing: 0) {
            if offer.abs {
                addOnRow(title: "Add abs today", detail: absDetail(history: history, gym: gym), isOn: includeAbs,
                         label: "abs") {
                    includeAbs.toggle()
                }
            }
            ForEach(Array(offer.ideas.enumerated()), id: \.element.exercise.id) { index, idea in
                if offer.abs || index > 0 {
                    Rectangle().fill(Theme.line).frame(height: 1)
                }
                addOnRow(title: idea.title, detail: idea.detail, isOn: extras.contains(idea.exercise.id),
                         label: idea.exercise.name) {
                    if let position = extras.firstIndex(of: idea.exercise.id) {
                        extras.remove(at: position)
                    } else {
                        extras.append(idea.exercise.id)
                    }
                }
            }
        }
        .card(padding: 4)
    }

    private func absDetail(history: History, gym: Gym?) -> String {
        let moves = Planner.absPlan(quick: false, gym: gym?.info, history: history)
        let minutes = Planner.estimateMinutes(moves)
        let last: String
        if let date = history.lastAbsDate {
            let days = Progression.daysBetween(date, Date())
            last = days == 0 ? "Done today" : "Last done \(days) day\(days == 1 ? "" : "s") ago"
        } else {
            last = "Not done yet"
        }
        return "\(last) · \(moves.count) moves, about \(minutes) min"
    }

    private func addOnRow(title: String, detail: String, isOn: Bool, label: String, action: @escaping () -> Void) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).scaledFont(16, weight: .bold)
                Text(detail)
                    .scaledFont(13)
                    .foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            CircleIconButton(systemName: isOn ? "checkmark" : "plus",
                             label: isOn ? "Remove \(label) from today's workout" : "Add \(label) to today's workout",
                             fill: isOn ? Theme.volt : Theme.surface2,
                             foreground: isOn ? Theme.onVolt : Theme.volt,
                             action: action)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .frame(minHeight: 64)
    }

    // MARK: recap and cardio

    private var previousMonth: Date {
        Calendar.current.date(byAdding: .month, value: -1, to: Date()) ?? Date()
    }

    /// The recap for last month is surfaced during the first week of a new month.
    private var showsRecapRow: Bool {
        guard Calendar.current.component(.day, from: Date()) <= 7,
              let interval = Calendar.current.dateInterval(of: .month, for: previousMonth) else { return false }
        return recapSeen != recapKey && Store.finished(workouts).contains { interval.contains($0.startedAt) }
    }

    private var recapKey: String { previousMonth.formatted(.dateTime.year().month(.twoDigits)) }

    private var recapRow: some View {
        Button {
            showRecap = true
        } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Your \(previousMonth.formatted(.dateTime.month(.wide))) recap is ready")
                        .scaledFont(16, weight: .bold)
                    Text("See what you got done last month")
                        .scaledFont(13)
                        .foregroundStyle(Theme.muted)
                }
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(Theme.volt)
            }
            .frame(minHeight: 44)
            .card()
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var cardioCard: some View {
        if health.access == .nothingOn {
            // An empty Health store and denied reads look the same.
            Button { showHealthFix = true } label: {
                HStack(spacing: 12) {
                    Image(systemName: "heart.slash.fill")
                        .scaledFont(16, weight: .bold)
                        .foregroundStyle(Theme.amber)
                        .frame(width: 40, height: 40)
                        .background(Theme.amberDim, in: Circle())
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Check Apple Health access").scaledFont(15, weight: .bold)
                        Text("No data found. Workout saving is off.")
                            .scaledFont(13)
                            .foregroundStyle(Theme.muted)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right").foregroundStyle(Theme.muted)
                }
                .card(padding: 14)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("healthOffCard")
        } else if !health.connected && health.isAvailable && !hideHealthOffer {
            // At the largest text "Not now" goes underneath, so the title keeps its width.
            let row = dynamicTypeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                                                         : AnyLayout(HStackLayout(spacing: 4))
            row {
            Button {
                Task { await health.connect() }
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: "heart.fill")
                        .scaledFont(16, weight: .bold)
                        .foregroundStyle(Theme.blue)
                        .frame(width: 40, height: 40)
                        .background(Theme.blueDim, in: Circle())
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Connect Apple Health").scaledFont(15, weight: .bold)
                        Text("Import workouts and share cardio")
                            .scaledFont(13)
                            .foregroundStyle(Theme.muted)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("connectHealth")
            Button("Not now") {
                withAnimation(.easeInOut(duration: 0.2)) { hideHealthOffer = true }
            }
            .scaledFont(14, weight: .semibold)
            .foregroundStyle(Theme.muted)
            .frame(minWidth: 44, minHeight: 44)
            .buttonStyle(.plain)
            .accessibilityHint("You can connect later in Settings")
            .accessibilityIdentifier("hideHealthOffer")
            }
            .card(padding: 14)
        }
    }
}
