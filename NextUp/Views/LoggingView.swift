import SwiftUI
import SwiftData

/// Full-screen flow for one workout: logging while it is in progress, summary once finished.
struct WorkoutFlowView: View {
    let workout: Workout
    let onClose: () -> Void

    var body: some View {
        if workout.endedAt == nil {
            LoggingView(workout: workout, onDiscard: onClose)
        } else {
            SummaryView(workout: workout, isFresh: true, onDone: onClose)
        }
    }
}

private struct RecordBanner: Equatable {
    let id = UUID()
    let title: String
    let detail: String
}

/// A done set you just tapped open again, as it was, so one tap can put it back.
private struct UnloggedSet: Equatable {
    let id = UUID()
    let setID: UUID
    let number: Int
    let set: SetEntry
    let entry: ExerciseEntry
    let weight: Double
    let reps: Int
    let date: Date
    /// The sets after it, whose weights can move when it opens.
    let later: [(set: SetEntry, weight: Double)]

    static func == (a: UnloggedSet, b: UnloggedSet) -> Bool { a.id == b.id }
}

/// Fast set logging: sets are pre-filled, one tap confirms, +/- adjusts, rest starts by itself.
struct LoggingView: View {
    /// Redraws every weight when pounds or kilograms is changed in Settings.
    @AppStorage(Units.key) private var weightUnit = WeightUnit.lb.rawValue
    let workout: Workout
    let onDiscard: () -> Void

    @Environment(\.modelContext) private var context
    @Environment(\.openURL) private var openURL
    @AppStorage("keptPairs") private var keptPairs = ""
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @EnvironmentObject private var rest: RestTimer
    @EnvironmentObject private var health: HealthService
    @Query(sort: \Workout.startedAt, order: .reverse) private var workouts: [Workout]
    @Query(sort: \Gym.createdAt) private var gyms: [Gym]
    @AppStorage("lastWorkoutExercise") private var lastExercise = ""
    @Query private var prefs: [ExercisePrefs]

    @State private var index = 0
    @State private var swapping: ExerciseEntry?
    @State private var showAdd = false
    @State private var showEquipment = false
    @State private var confirmFinish = false
    /// The exercise waiting on "Remove from this workout?" (only asked when sets are logged on it).
    @State private var removing: ExerciseEntry?
    @State private var banner: RecordBanner?
    /// Shows "Undo" for a few seconds after a done set is tapped open.
    @State private var unlogged: UnloggedSet?
    /// Exercises whose warm-up list is open. Closed by default to keep the working set in view.
    @State private var openWarmUps: Set<PersistentIdentifier> = []
    /// Exercises whose full "why today's targets" text is open. Two lines by default.
    @State private var openExplanations: Set<PersistentIdentifier> = []
    /// Exercises whose form tips are open. Closed by default.
    @State private var openTips: Set<PersistentIdentifier> = []
    /// Exercises whose same-job warning is open. One line by default.
    @State private var openOverlaps: Set<PersistentIdentifier> = []
    /// The machine whose settings (seat, pads) are being edited, and the text so far.
    @State private var editingNotes: Equipment?
    @State private var notesDraft = ""
    @State private var notingExercise: ExerciseDef?
    /// The set whose weight is being typed in, after a tap on the weight number.
    @State private var typingWeight: SetEntry?

    private var gym: Gym? { gyms.first { $0.id == workout.gymID } }

    var body: some View {
        let entries = workout.sortedEntries
        let history = Store.history(workouts)
        let position = min(index, max(entries.count - 1, 0))

        VStack(spacing: 0) {
            topBar(entries: entries, position: position)
            ScrollViewReader { proxy in
            ScrollView {
                if entries.indices.contains(position) {
                    exerciseBody(entries[position], entries: entries, position: position, history: history)
                        .padding(.horizontal, 20)
                        .padding(.top, dynamicTypeSize.isAccessibilitySize ? 6 : 18)
                        .padding(.bottom, 24)
                        .id(entries[position].id)
                } else {
                    Text("No exercises in this workout yet.")
                        .foregroundStyle(Theme.muted)
                        .padding(40)
                }
            }
            // After logging a set, keep the next one (and its Log set button) above the rest timer.
            .onChange(of: rest.startCount) { _, _ in
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                    withAnimation(.easeInOut(duration: 0.25)) { proxy.scrollTo("activeSet", anchor: nil) }
                }
            }
            }
        }
        .screen()
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 0) {
                if let unlogged, isInWorkout(unlogged.setID) { undoBar(unlogged, history: history) }
                if rest.isRunning {
                    // The exercises this rest follows; for a rest started on the Watch, the one on screen.
                    let resting = entries.filter { rest.exerciseIDs.contains($0.exerciseID) }
                    RestBar(exercises: !resting.isEmpty ? resting : entries.indices.contains(position) ? [entries[position]] : [])
                }
            }
        }
        .overlay(alignment: .top) {
            if let banner {
                RecordBannerView(title: banner.title, detail: banner.detail)
                    .padding(.top, 6)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .onAppear {
            // The Lock Screen card stays up for the whole workout, so rests started on the Watch show there too.
            rest.beginWorkout(title: workout.title, next: workout.nextUpText(after: nil), started: workout.startedAt)
            // Reopened after Finish: start on the first exercise with sets left, else the last one.
            // Open on the exercise the Watch is showing, if any.
            if let shared = WatchLink.shared.currentEntryID ?? UUID(uuidString: lastExercise), let match = entries.firstIndex(where: { $0.id == shared }) {
                index = match
            } else {
                index = entries.firstIndex { !$0.isDone } ?? max(entries.count - 1, 0)
            }
            if entries.indices.contains(index) {
                lastExercise = entries[index].id.uuidString
                WatchLink.shared.focus(entries[index].id)
            }
        }
        // Keep the Watch on the same exercise as this screen, and follow it when it moves.
        .onChange(of: entries.indices.contains(position) ? entries[position].id : nil) { _, id in
            if let id { lastExercise = id.uuidString; WatchLink.shared.focus(id) }
        }
        .onReceive(WatchLink.shared.$currentEntryID) { id in
            if let id, let target = workout.sortedEntries.firstIndex(where: { $0.id == id }), target != index {
                index = target
            }
        }
        .modifier(TypeWeightAlert(typing: $typingWeight))
        .alert(editingNotes?.type?.settingsTitle ?? "Machine settings",
               isPresented: Binding(get: { editingNotes != nil }, set: { if !$0 { editingNotes = nil } }),
               presenting: editingNotes) { machine in
            TextField(machine.type?.settingsExample ?? "Seat 4, back pad 2", text: $notesDraft)
                .accessibilityIdentifier("machineNotesField")
            Button("Save") {
                machine.notes = notesDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                context.saveOrReport()
            }
            Button("Cancel", role: .cancel) {}
        } message: { machine in
            Text("Remembered for \(machine.name) at \(gym?.name ?? "this gym").")
        }
        .modifier(ExerciseNoteAlert(exercise: $notingExercise, draft: $notesDraft))
        .animation(.spring(duration: 0.35), value: banner)
        .animation(.easeOut(duration: 0.2), value: rest.isRunning)
        .animation(.easeOut(duration: 0.2), value: unlogged)
        .sheet(item: $swapping) { entry in
            SwapSheet(entry: entry, gym: gym, history: history, taken: Set(entries.map(\.exerciseID))) { exercise, remember in
                switchExercise(entry, to: exercise, remember: remember, history: history)
                swapping = nil
            }
        }
        .sheet(isPresented: $showAdd) {
            AddExerciseSheet(gym: gym, excluded: Set(entries.map(\.exerciseID)), current: entries.map(\.exerciseID)) { exercise in
                addExercise(exercise, history: history)
                showAdd = false
            }
        }
        .sheet(isPresented: $showEquipment) {
            if let gym {
                GymEquipmentSheet(gym: gym) { exercise in
                    if let existing = entries.firstIndex(where: { $0.exerciseID == exercise.id }) {
                        index = existing
                    } else if entries.indices.contains(position),
                              entries[position].exercise?.equipmentAlternative?.id == exercise.id {
                        switchExercise(entries[position], to: exercise, remember: false, history: history)
                    } else {
                        addExercise(exercise, history: history)
                    }
                    showEquipment = false
                }
            }
        }
        .confirmationDialog(removing.map { "Remove \($0.name)?" } ?? "",
                            isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
                            titleVisibility: .visible, presenting: removing) { entry in
            Button("Remove from this workout", role: .destructive) { remove(entry) }
            Button("Keep it", role: .cancel) {}
        } message: { entry in
            let logged = entry.completedSets.count
            Text("The \(logged) set\(logged == 1 ? "" : "s") you logged on it will be deleted. Your routine stays the same.")
        }
        .confirmationDialog(finishTitle, isPresented: $confirmFinish, titleVisibility: .visible) {
            if workout.completedSets.isEmpty {
                Button("Discard workout", role: .destructive) { discard() }
            } else {
                Button("Finish workout") { finish() }
            }
            Button("Keep going", role: .cancel) {}
        }
    }

    // MARK: top bar

    private func addExercise(_ exercise: ExerciseDef, history: History) {
        Store.add(exercise, to: workout, gym: gym, history: history,
                  overrides: Store.rangeOverrides(prefs), context: context)
        index = workout.allEntries.count - 1
    }

    private func switchExercise(_ entry: ExerciseEntry, to exercise: ExerciseDef, remember: Bool, history: History) {
        unlogged = nil
        let target = entry.order + (entry.completedSets.isEmpty ? 0 : 1)
        Store.swap(entry, to: exercise, in: workout, gym: gym, history: history,
                   overrides: Store.rangeOverrides(prefs), context: context, remember: remember)
        index = workout.sortedEntries.firstIndex(where: { $0.order == target }) ?? index
        Usage.count(.exerciseSwapped)
    }

    private func topBar(entries: [ExerciseEntry], position: Int) -> some View {
        VStack(spacing: dynamicTypeSize.isAccessibilitySize ? 2 : 12) {
            HStack {
                Button("Finish") { requestFinish() }
                    .buttonStyle(ChipButtonStyle())
                    .accessibilityIdentifier("finishWorkout")
                Spacer()
                if dynamicTypeSize.isAccessibilitySize {
                    ViewThatFits(in: .horizontal) {
                        clock(entries: entries, position: position)
                        clock()
                    }
                } else {
                    VStack(spacing: 1) {
                        Text(workout.title).scaledFont(15, weight: .bold)
                        clock(entries: entries, position: position)
                        gymButton
                    }
                }
                Spacer()
                addMenu(entries: entries, position: position)
            }
            // The largest text leaves no room between the buttons, so the names get lines of their own.
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 0) {
                    Text(workout.title).scaledFont(15, weight: .bold).lineLimit(1).minimumScaleFactor(0.6)
                    gymButton
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack(spacing: 4) {
                ForEach(Array(entries.enumerated()), id: \.element.id) { offset, entry in
                    Button { index = offset } label: {
                        Capsule()
                            .fill(entry.isDone ? Theme.volt : (offset == position ? Theme.volt.opacity(0.5) : Theme.line))
                            .frame(height: 4)
                            .frame(maxWidth: .infinity, minHeight: 28)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(entry.name), exercise \(offset + 1) of \(entries.count)\(entry.isDone ? ", done" : "")")
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 8)
    }

    /// "0:42 · 1 of 6", or only the time when there is no room for the rest.
    private func clock(entries: [ExerciseEntry] = [], position: Int = 0) -> some View {
        TimelineView(.periodic(from: .now, by: 1)) { timeline in
            Text(elapsed(at: timeline.date) + (entries.isEmpty ? "" : " · \(position + 1) of \(entries.count)"))
                .scaledFont(13)
                .monospacedDigit()
                .lineLimit(dynamicTypeSize.isAccessibilitySize ? 1 : nil)
                .minimumScaleFactor(dynamicTypeSize.isAccessibilitySize ? 0.6 : 1)
                .foregroundStyle(Theme.muted)
        }
    }

    @ViewBuilder
    private var gymButton: some View {
        // Tap the gym to find equipment without leaving the workout.
        if let gym {
            Button { showEquipment = true } label: {
                HStack(spacing: 3) {
                    Image(systemName: "mappin.circle.fill")
                    Text(gym.name).lineLimit(1).minimumScaleFactor(dynamicTypeSize.isAccessibilitySize ? 0.6 : 1)
                    Image(systemName: "chevron.down").scaledFont(9, weight: .heavy)
                }
                .scaledFont(13, weight: .semibold)
                .foregroundStyle(Theme.volt)
                .frame(minHeight: 24)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("At \(gym.name). Find equipment")
            .accessibilityIdentifier("gymButton")
        }
    }

    private func addMenu(entries: [ExerciseEntry], position: Int) -> some View {
        Menu {
            Section {
                Button { showAdd = true } label: { Label("Add an exercise", systemImage: "plus") }
                if gym != nil {
                    Button { showEquipment = true } label: {
                        Label("Equipment at \(gym?.name ?? "this gym")", systemImage: "dumbbell")
                    }
                }
            }
            if entries.indices.contains(position) {
                let current = entries[position]
                let others = entries.filter { $0.id != current.id && !$0.isDone }
                Section(current.name) {
                    stepMenu(current)
                    if let exercise = current.exercise {
                        Button { editNote(exercise) } label: {
                            Label(Store.note(for: exercise.id, in: prefs).isEmpty ? "Add a note" : "Edit note", systemImage: "note.text")
                        }
                    }
                    if current.supersetID != nil {
                        Button { Store.endSuperset(current, in: workout, context: context) } label: {
                            Label("Stop the superset", systemImage: "link.badge.plus")
                        }
                    } else if !current.isDone, !others.isEmpty {
                        Menu {
                            ForEach(others) { other in
                                Button(other.name) { Store.superset(current, with: other, in: workout, context: context) }
                            }
                        } label: {
                            Label("Superset with…", systemImage: "link")
                        }
                    }
                    Button(role: .destructive) { requestRemove(current) } label: {
                        Label("Remove from this workout", systemImage: "trash")
                    }
                    .accessibilityIdentifier("removeExercise")
                }
            }
        } label: {
            Image(systemName: "ellipsis")
                .scaledFont(16, weight: .heavy)
                .foregroundStyle(Theme.volt)
                .frame(width: 44, height: 44)
                .background(Theme.surface, in: Circle())
        }
        .menuOrder(.fixed)
        .accessibilityLabel("More: add an exercise, weight steps, note, superset or remove")
        .accessibilityIdentifier("addMenu")
    }

    private func editNote(_ exercise: ExerciseDef) {
        notesDraft = Store.note(for: exercise.id, in: prefs)
        notingExercise = exercise
    }

    private func elapsed(at date: Date) -> String {
        let seconds = max(0, Int(date.timeIntervalSince(workout.startedAt)))
        return String(format: "%d:%02d", seconds / 60, seconds % 60)
    }

    // MARK: exercise

    @ViewBuilder
    private func exerciseBody(_ entry: ExerciseEntry, entries: [ExerciseEntry], position: Int, history: History) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                Text(entry.name)
                    .scaledTitle(30)
                    // With larger text, two lines at most: shrink rather than split "Dumbbell" in half.
                    // At the normal size it wraps as it always did.
                    .lineLimit(dynamicTypeSize > .large ? 2 : nil)
                    .minimumScaleFactor(0.5)
                    .tracking(-0.5)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("currentExercise")
                // On large text the active set takes priority over the descriptive subtitle.
                if dynamicTypeSize > .large, let set = entry.nextSet {
                    activeCard(set, entry: entry, history: history)
                }
                Text(subtitle(entry))
                    .scaledFont(14)
                    .foregroundStyle(Theme.muted)
                stationMenu(entry, history: history)
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) {
                        machineNotes(entry)
                        Spacer(minLength: 0)
                        swapButton(entry)
                        laterButton(entry, entries: entries)
                    }
                    // A saved note such as "Seat 4, back pad 2" wraps beside the buttons, so Log set stays where it was.
                    // A longer one gets its own line below, where more of it shows.
                    if dynamicTypeSize <= .large, savedNote(entry).count <= 30 {
                        HStack(spacing: 8) {
                            machineNotes(entry)
                                .multilineTextAlignment(.leading)
                                .frame(idealWidth: 100, maxWidth: .infinity, alignment: .leading)
                            swapButton(entry)
                            laterButton(entry, entries: entries)
                        }
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 8) {
                            swapButton(entry)
                            laterButton(entry, entries: entries)
                        }
                        machineNotes(entry)
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        swapButton(entry)
                        laterButton(entry, entries: entries)
                        machineNotes(entry)
                    }
                }
                if let exercise = entry.exercise {
                    let note = Store.note(for: exercise.id, in: prefs)
                    if !note.isEmpty {
                        Button { editNote(exercise) } label: {
                            Label(note, systemImage: "note.text")
                                .scaledFont(14)
                                .foregroundStyle(Theme.text)
                                .multilineTextAlignment(.leading)
                                .fixedSize(horizontal: false, vertical: true)
                                .frame(minHeight: 32, alignment: .leading)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Your note: \(note). Edit")
                        .accessibilityIdentifier("exerciseNote")
                    }
                }
                if let partner = workout.partner(of: entry) {
                    Label("Superset with \(partner.name) · alternate sets", systemImage: "link")
                        .scaledFont(13, weight: .semibold)
                        .foregroundStyle(Theme.volt)
                        .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 1)
                        .accessibilityIdentifier("supersetLabel")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if let exercise = entry.exercise,
               let overlap = Overlap.find(exercise, among: entries.prefix(position).compactMap(\.exercise), kept: Overlap.keptPairs(keptPairs)) {
                overlapCard(overlap, entry: entry)
            }

            if let first = entry.nextSet, entry.completedSets.isEmpty, !entry.isBodyweight, position == 0 || entry.plateBar != nil {
                warmUpCard(target: first.weight, entry: entry)
            }

            VStack(spacing: 8) {
                ForEach(entry.sortedSets) { set in
                    if set.completedAt != nil {
                        completedRow(set, entry: entry)
                    } else if set.id == entry.nextSet?.id {
                        if dynamicTypeSize <= .large { activeCard(set, entry: entry, history: history) }
                    } else {
                        pendingRow(set, entry: entry)
                    }
                }
                // Why today's targets: one line at first, so the set you are doing stays in view. Tap for the rest.
                let explained = openExplanations.contains(entry.persistentModelID)
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        if explained { openExplanations.remove(entry.persistentModelID) } else { openExplanations.insert(entry.persistentModelID) }
                    }
                } label: {
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: icon(for: entry))
                            .scaledFont(15, weight: .heavy)
                            .foregroundStyle(Theme.volt)
                            .accessibilityHidden(true)
                        Text(explained ? entry.explanation : "Why this target?")
                            .scaledFont(14)
                            .foregroundStyle(Theme.muted)
                            .multilineTextAlignment(.leading)
                            .lineLimit(explained || dynamicTypeSize.isAccessibilitySize ? nil : 1)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .frame(minHeight: 44)
                .accessibilityLabel(entry.explanation)
                .accessibilityIdentifier("explanation")

                // At the largest text they go one under another, so no word splits.
                let setButtons = dynamicTypeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
                setButtons {
                    // Takes off the last set still to do. One already logged goes from its own menu.
                    if entry.allSets.count > 1, let last = entry.sortedSets.last(where: { $0.completedAt == nil }) {
                        Button { remove(last, from: entry) } label: { setButtonLabel("Remove a set") }
                            .accessibilityIdentifier("removeSet")
                    }
                    Button { Store.addSet(to: entry, context: context) } label: { setButtonLabel("Add a set") }
                        .accessibilityIdentifier("addSet")
                }
                .buttonStyle(.plain)
            }

            formCard(entry, pairing: entry.exercise.flatMap { ExerciseStyle.pairing($0, among: entries.compactMap(\.exercise)) }?.text)

            if entry.isDone {
                if let next = entries.indices.first(where: { !entries[$0].isDone }) {
                    Button("Next: \(entries[next].name)") { index = next }
                        .buttonStyle(PrimaryButtonStyle())
                        .lineLimit(dynamicTypeSize.isAccessibilitySize ? 3 : 1)
                        .minimumScaleFactor(0.6)
                        .accessibilityIdentifier("nextExercise")
                } else {
                    Button("Finish workout") { finish() }
                        .buttonStyle(PrimaryButtonStyle())
                }
            }
        }
    }

    private func swapButton(_ entry: ExerciseEntry) -> some View {
        Button { swapping = entry } label: {
            Label("Swap", systemImage: "arrow.left.arrow.right")
        }
        .buttonStyle(SmallChipStyle())
        .accessibilityLabel("Swap \(entry.name) for an equivalent exercise")
        .accessibilityIdentifier("swapExercise")
    }

    /// Only while there is something else to do first.
    @ViewBuilder
    private func laterButton(_ entry: ExerciseEntry, entries: [ExerciseEntry]) -> some View {
        if !entry.isDone, entries.contains(where: { $0.id != entry.id && !$0.isDone }) {
            Button { doLater(entry, entries: entries) } label: {
                Label("Later", systemImage: "clock.arrow.circlepath")
            }
            .buttonStyle(SmallChipStyle())
            .accessibilityLabel("Do \(entry.name) later")
            .accessibilityHint("Moves it to the end of the workout")
            .accessibilityInputLabels(["Later"])
            .accessibilityIdentifier("doLater")
        }
    }

    private func setButtonLabel(_ text: String) -> some View {
        Text(text)
            .scaledFont(14, weight: .semibold)
            .foregroundStyle(Theme.muted)
            .frame(maxWidth: .infinity, minHeight: 44)
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Theme.line, lineWidth: 1))
            .contentShape(Rectangle())
    }

    /// "Later": the machine is busy. The exercise goes to the end and the next unfinished one comes up.
    private func doLater(_ entry: ExerciseEntry, entries: [ExerciseEntry]) {
        // A freshly added exercise is already last. Move focus as well as the row,
        // skipping finished exercises and wrapping to earlier unfinished work.
        let start = entries.firstIndex { $0.id == entry.id } ?? 0
        withAnimation {
            Store.moveToEnd(entry, in: workout, context: context)
            let ordered = workout.sortedEntries
            let remaining = ordered.indices.dropLast()
            if let next = remaining.dropFirst(start).first(where: { !ordered[$0].isDone })
                ?? remaining.first(where: { !ordered[$0].isDone }) {
                index = next
            }
        }
    }

    @ViewBuilder
    private func stationMenu(_ entry: ExerciseEntry, history: History) -> some View {
        if let gym, let exercise = entry.exercise, exercise.equipmentType.category == .machine {
            let options = gym.sortedEquipment.filter { $0.info.matches(exercise.equipment) }
            if options.count > 1 && entry.completedSets.isEmpty {
                Menu {
                    ForEach(options) { machine in
                        let key = HistoryKey.make(exerciseID: exercise.id, equipment: machine.info)
                        let last = history.sessions(for: key).first?.sets.first
                        Button {
                            unlogged = nil
                            machine.confirmed = true
                            UserDefaults.standard.set(machine.id.uuidString, forKey: machine.preferenceKey)
                            Store.swap(entry, to: exercise, in: workout, gym: gym, history: history,
                                       overrides: Store.rangeOverrides(prefs), context: context,
                                       remember: true, station: machine.info)
                        } label: {
                            Text(machine.name)
                            Text(stationDetail(machine, last: last))
                            if entry.equipmentID == machine.id { Image(systemName: "checkmark") }
                        }
                    }
                } label: {
                    Label("Choose machine", systemImage: "arrow.triangle.2.circlepath")
                        .scaledFont(15, weight: .bold)
                        .foregroundStyle(Theme.volt)
                        .frame(minHeight: 44)
                }
                .accessibilityIdentifier("stationPicker")
            }
        }
    }

    private func stationDetail(_ machine: Equipment, last: SetRecord?) -> String {
        let amount = last.map { "Last \(Fmt.lb($0.weight)) × \($0.reps)" } ?? "First visit"
        return [amount, "\(Fmt.lb(machine.increment)) steps", machine.notes].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    private func savedNote(_ entry: ExerciseEntry) -> String {
        entry.equipmentID.flatMap { id in gym?.allEquipment.first { $0.id == id } }?.notes ?? ""
    }

    /// Your settings for this machine at this gym ("Seat 4, back pad 2"), or a bench's pad height ("Pad height 3").
    @ViewBuilder
    private func machineNotes(_ entry: ExerciseEntry) -> some View {
        if let id = entry.equipmentID, let machine = gym?.allEquipment.first(where: { $0.id == id }),
           let type = machine.type, type.hasSettings {
            Button {
                notesDraft = machine.notes
                editingNotes = machine
            } label: {
                Label(machine.notes.isEmpty ? (type.category == .machine ? "Add setup" : "Pad height") : machine.notes,
                      systemImage: machine.notes.isEmpty ? "plus.circle" : "slider.horizontal.3")
                    .scaledFont(13, weight: .semibold)
                    .foregroundStyle(machine.notes.isEmpty ? Theme.muted : Theme.text)
                    .lineLimit(2)
                    .frame(minHeight: 44, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(machine.notes.isEmpty ? "Add settings for this \(type.category == .machine ? "machine" : "bench")"
                                : "\(type.settingsTitle): \(machine.notes). Edit")
            .accessibilityIdentifier("machineNotes")
        }
    }

    /// Heads-up when this exercise repeats the job of one done earlier in the workout.
    /// One line at first; tap it for why, and to swap or keep both.
    private func overlapCard(_ overlap: Overlap, entry: ExerciseEntry) -> some View {
        let open = openOverlaps.contains(entry.persistentModelID)
        return VStack(alignment: .leading, spacing: 6) {
            Button {
                withAnimation(.easeInOut(duration: 0.2)) {
                    if open { openOverlaps.remove(entry.persistentModelID) } else { openOverlaps.insert(entry.persistentModelID) }
                }
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "exclamationmark.2")
                        .scaledFont(14, weight: .heavy)
                        .foregroundStyle(Theme.amber)
                        .accessibilityHidden(true)
                    Text(open ? overlap.message : "Same job as \(overlap.other.name)")
                        .scaledFont(14)
                        .foregroundStyle(Theme.text)
                        .multilineTextAlignment(.leading)
                        .lineLimit(open || dynamicTypeSize.isAccessibilitySize ? nil : 1)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.down")
                        .scaledFont(12, weight: .heavy)
                        .foregroundStyle(Theme.muted)
                        .rotationEffect(.degrees(open ? 180 : 0))
                }
                .frame(minHeight: 28)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(open ? overlap.message : "\(overlap.message) Show choices")
            .accessibilityIdentifier("overlapToggle")
            if open {
                HStack(spacing: 18) {
                    if !entry.isDone {
                        Button("Swap it") { swapping = entry }
                            .accessibilityIdentifier("overlapSwap")
                    }
                    Button("Keep both") {
                        withAnimation { keptPairs = Overlap.keeping(entry.exerciseID, overlap.other.id, in: keptPairs) }
                    }
                    .accessibilityIdentifier("overlapKeep")
                }
                .scaledFont(14, weight: .semibold)
                .foregroundStyle(Theme.amber)
                .buttonStyle(.plain)
                .frame(minHeight: 32)
                .padding(.leading, 24)
            }
        }
        .card(padding: 12, radius: 16, color: Theme.amberDim)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("overlapCard")
    }

    /// Short form cues, closed by default, and a YouTube search for the exercise.
    private func formCard(_ entry: ExerciseEntry, pairing: String? = nil) -> some View {
        let tips = FormTips.tips(for: entry.exerciseID)
        let open = openTips.contains(entry.persistentModelID)
        return VStack(alignment: .leading, spacing: 10) {
            Button {
                withAnimation(.easeInOut(duration: 0.2)) {
                    if open { openTips.remove(entry.persistentModelID) } else { openTips.insert(entry.persistentModelID) }
                }
            } label: {
                HStack(spacing: 8) {
                    CapsLabel("How to do it")
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.down")
                        .scaledFont(12, weight: .heavy)
                        .foregroundStyle(Theme.muted)
                        .rotationEffect(.degrees(open ? 180 : 0))
                }
                .frame(minHeight: 28)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(open ? "How to do it. Hide" : "How to do it. Show form tips")
            .accessibilityIdentifier("formToggle")
            if open {
                ForEach(tips, id: \.self) { tip in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Circle().fill(Theme.volt).frame(width: 5, height: 5).accessibilityHidden(true)
                        Text(tip)
                            .scaledFont(15)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                if let pairing {
                    Label(pairing, systemImage: "arrow.left.arrow.right")
                        .scaledFont(14)
                        .foregroundStyle(Theme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("formPairing")
                }
                Button {
                    let query = "\(entry.name) proper form".addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
                    if let url = URL(string: "https://www.youtube.com/results?search_query=\(query)") { openURL(url) }
                } label: {
                    Label("Watch on YouTube", systemImage: "play.rectangle")
                        .scaledFont(14, weight: .semibold)
                        .foregroundStyle(Theme.volt)
                        .frame(minHeight: 36)
                }
                .buttonStyle(.plain)
                .accessibilityHint("Opens a YouTube search for this exercise")
                .accessibilityIdentifier("watchYouTube")
            }
        }
        .card(padding: 14, radius: 18)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("formCard")
    }

    private func subtitle(_ entry: ExerciseEntry) -> String {
        let range = "\(entry.repLow) to \(entry.repHigh) \(entry.isTimed ? "seconds" : "reps")"
        // A machine named like its exercise is already the title above.
        return entry.equipmentName == entry.name ? range : "\(entry.equipmentName) · \(range)"
    }

    /// Smith machine bars vary from gym to gym. Tap to say what this one weighs (it is often on a sticker
    /// on the machine). The gym remembers it.
    private func smithBarMenu(_ entry: ExerciseEntry, bar: Double) -> some View {
        Menu {
            Section("What does this bar weigh?") {
                ForEach(Plates.smithBarChoices, id: \.self) { choice in
                    Button {
                        Store.setBarWeight(choice, for: entry, gym: gym, context: context)
                    } label: {
                        let name = choice == 0 ? "Counterbalanced (0)" : "\(Fmt.lb(choice)) bar"
                        if abs(choice - bar) < 0.01 {
                            Label(name, systemImage: "checkmark")
                        } else {
                            Text(name)
                        }
                    }
                }
            }
        } label: {
            HStack(spacing: 3) {
                Text(bar > 0 ? "\(Fmt.lb(bar)) bar" : "no bar weight")
                Image(systemName: "chevron.down").scaledFont(9, weight: .heavy)
            }
            .scaledFont(13, weight: .semibold)
            .foregroundStyle(Theme.volt)
            .frame(minHeight: 32)
            .contentShape(Rectangle())
        }
        .accessibilityLabel("Smith bar weighs \(bar > 0 ? "\(Fmt.weight(bar)) \(Units.spoken)" : "nothing, counterbalanced"). Change")
        .accessibilityIdentifier("smithBarMenu")
    }

    /// Choose how far + and − move the weight: 2.5, 5 or 10 lb (1.25, 2.5 or 5 kg).
    /// Stacks whose numbers don't start at 0 (2.5, 7.5, 12.5 …) pick where they start, so + and − land on real plates.
    private func stepMenu(_ entry: ExerciseEntry) -> some View {
        let smallest = Units.stepChoices().first ?? 0
        let starts = StackGrid.startChoices(step: entry.increment, smallest: smallest)
        let chosen = StackGrid.chosenStart(step: entry.increment, start: entry.start, smallest: smallest)
        return Menu {
            Section("Weight goes up by") {
                ForEach(Units.stepChoices(), id: \.self) { step in
                    Button {
                        Store.setIncrement(step, for: entry, gym: gym, context: context)
                    } label: {
                        if step == entry.increment {
                            Label("\(Fmt.lb(step)) steps", systemImage: "checkmark")
                        } else {
                            Text("\(Fmt.lb(step)) steps")
                        }
                    }
                }
            }
            if !entry.isBodyweight, entry.plateBar == nil, entry.exercise?.equipmentType.category == .machine, starts.count > 1 {
                Section("Numbers on the stack") {
                    ForEach(starts, id: \.self) { start in
                        let text = StackGrid.preview(step: entry.increment, start: start, format: Fmt.weight)
                        Button {
                            Store.setStackStart(start, for: entry, gym: gym, context: context)
                        } label: {
                            if start == chosen {
                                Label(text, systemImage: "checkmark")
                            } else {
                                Text(text)
                            }
                        }
                        .accessibilityLabel("Stack goes \(text.replacingOccurrences(of: " …", with: "")) and up")
                    }
                }
            }
        } label: {
            Label("Weight steps · \(Fmt.lb(entry.increment))", systemImage: "plus.forwardslash.minus")
        }
        .accessibilityIdentifier("stepMenu")
    }

    private func icon(for entry: ExerciseEntry) -> String {
        switch SuggestionKind(rawValue: entry.kindRaw) ?? .progress {
        case .increase: return "arrow.up.circle.fill"
        case .layoff, .backOff: return "arrow.down.circle.fill"
        case .hold: return "pause.circle.fill"
        case .firstTime: return "sparkles"
        case .progress: return "target"
        }
    }

    private func weightText(_ weight: Double, entry: ExerciseEntry?) -> String {
        if weight <= 0 { return "Body weight" }
        return Fmt.lb(weight)
    }

    /// A done set. Tap it to open it again; the … menu says how it felt or removes it.
    private func completedRow(_ set: SetEntry, entry: ExerciseEntry) -> some View {
        HStack(spacing: 0) {
            doneButton(set, entry: entry)
            doneMenu(set, entry: entry)
        }
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private func doneButton(_ set: SetEntry, entry: ExerciseEntry) -> some View {
        Button { reopen(set, entry: entry) } label: {
            HStack(spacing: 14) {
                Text("\(set.index + 1)")
                    .scaledFont(13, weight: .bold)
                    .foregroundStyle(Theme.muted)
                    .frame(width: 22, alignment: .leading)
                // At the largest text the badges go under the set, so its weight and reps are never cut off.
                let row = dynamicTypeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
                                                             : AnyLayout(HStackLayout(spacing: 14))
                row {
                    Text(setText(set))
                        .scaledFont(20, weight: .bold, design: .rounded)
                        .monospacedDigit()
                        .lineLimit(dynamicTypeSize.isAccessibilitySize ? largeTextLines(set) : 1)
                        .minimumScaleFactor(0.5)
                    if !dynamicTypeSize.isAccessibilitySize { Spacer(minLength: 0) }
                    if let effort = set.effort {
                        Text(effort.title.uppercased())
                            .scaledFont(10, weight: .heavy)
                            .foregroundStyle(effort == .easy ? Theme.volt : Theme.amber)
                            .lineLimit(1)
                    }
                    if set.prKindRaw != nil {
                        Text("RECORD")
                            .scaledFont(11, weight: .heavy)
                            .fixedSize()
                            .foregroundStyle(Theme.onVolt)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Theme.volt, in: RoundedRectangle(cornerRadius: 6))
                    } else if let delta = deltaText(set) {
                        Text(delta)
                            .scaledFont(13, weight: .bold)
                            .foregroundStyle(Theme.volt)
                    }
                }
                if dynamicTypeSize.isAccessibilitySize { Spacer(minLength: 0) }
                Image(systemName: "checkmark")
                    .scaledFont(16, weight: .heavy)
                    .foregroundStyle(Theme.volt)
            }
            .padding(.leading, 16)
            .padding(.vertical, dynamicTypeSize.isAccessibilitySize ? 6 : 0)
            .frame(height: dynamicTypeSize.isAccessibilitySize ? nil : 56)
            .frame(minHeight: 56)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Set \(set.index + 1) done: \(weightText(set.weight, entry: nil)) for \(set.reps) \(set.isTimed ? "seconds" : "reps")\(set.effort.map { ", \($0.title)" } ?? "")")
        .accessibilityHint("Double tap to open this set again")
    }

    private func doneMenu(_ set: SetEntry, entry: ExerciseEntry) -> some View {
        Menu {
            // The next suggestion holds after a failed rep and jumps two steps when every set was easy.
            Section("How did it feel?") {
                ForEach(Effort.allCases, id: \.self) { effort in
                    Button {
                        set.effort = set.effort == effort ? nil : effort
                        context.saveOrReport()
                        Haptics.tap()
                    } label: {
                        if set.effort == effort { Label(effort.title, systemImage: "checkmark") } else { Text(effort.title) }
                    }
                }
            }
            if entry.allSets.count > 1 {
                Section {
                    Button(role: .destructive) { remove(set, from: entry) } label: { Label("Remove this set", systemImage: "trash") }
                }
            }
        } label: {
            Image(systemName: "ellipsis")
                .scaledFont(15, weight: .heavy)
                .foregroundStyle(Theme.muted)
                .frame(width: 48)
                .frame(minHeight: 56)
                .contentShape(Rectangle())
        }
        .menuOrder(.fixed)
        .accessibilityLabel("Set \(set.index + 1): how it felt, or remove it")
        .accessibilityIdentifier("setMenu-\(set.index + 1)")
    }

    /// "Set 2 is no longer logged · Undo", for a few seconds.
    private func undoBar(_ item: UnloggedSet, history: History) -> some View {
        HStack(spacing: 12) {
            Text("Set \(item.number) is no longer logged")
                .scaledFont(15, weight: .semibold)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Button("Undo") { putBack(item, history: history) }
                .buttonStyle(SmallChipStyle(fill: Theme.line, foreground: Theme.volt))
                .accessibilityLabel("Log set \(item.number) again as it was")
                .accessibilityIdentifier("undoUnlog")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
        .background(Theme.surface2.ignoresSafeArea(edges: .bottom))
        .transition(.move(edge: .bottom).combined(with: .opacity))
        .task(id: item.id) {
            try? await Task.sleep(for: .seconds(8))
            if !Task.isCancelled, unlogged == item { unlogged = nil }
        }
    }

    private func deltaText(_ set: SetEntry) -> String? {
        guard let lastWeight = set.lastWeight, let lastReps = set.lastReps, set.beatLastTime else { return nil }
        if set.weight < lastWeight { return "\(Fmt.lb(lastWeight - set.weight)) less help" }
        if set.weight > lastWeight { return "+\(Fmt.lb(set.weight - lastWeight))" }
        let extra = set.reps - lastReps
        if set.isTimed { return "+\(extra) sec" }
        return "+\(extra) rep\(extra == 1 ? "" : "s")"
    }

    /// "140 × 11" (or "11 reps" for body weight): what this set was last time.
    private func lastTimeText(_ set: SetEntry) -> String? {
        guard let lastWeight = set.lastWeight, let lastReps = set.lastReps else { return nil }
        if set.isTimed { return lastWeight > 0 ? "+\(Fmt.weight(lastWeight)) · \(lastReps) sec" : "\(lastReps) sec" }
        return lastWeight > 0 ? "\(Fmt.weight(lastWeight)) × \(lastReps)" : "\(lastReps) reps"
    }

    /// "135 lb × 8", "Body weight × 15", or for a plank "45 sec" ("25 lb · 45 sec" holding a plate).
    private func setText(_ set: SetEntry) -> String {
        if set.entry?.exercise?.isAssisted == true { return "\(Fmt.lb(set.weight)) help × \(set.reps)" }
        guard set.isTimed else { return "\(weightText(set.weight, entry: nil)) × \(set.reps)" }
        return set.weight > 0 ? "\(Fmt.lb(set.weight)) · \(set.reps) sec" : "\(set.reps) sec"
    }

    /// Lines a set gets at the largest text. "135 lb × 8" shrinks onto one; "Body weight × 15" and "100 lb help × 8"
    /// need two, or the reps would be cut off.
    private func largeTextLines(_ set: SetEntry) -> Int {
        set.weight > 0 && !set.isTimed && set.entry?.exercise?.isAssisted != true ? 1 : 2
    }

    private func pendingRow(_ set: SetEntry, entry: ExerciseEntry) -> some View {
        HStack(spacing: 14) {
            Text("\(set.index + 1)")
                .scaledFont(13, weight: .bold)
                .frame(width: 22, alignment: .leading)
            // At the largest text last time goes under the set, so neither is cut off.
            let row = dynamicTypeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
                                                         : AnyLayout(HStackLayout(spacing: 14))
            row {
                Text(setText(set))
                    .scaledFont(20, weight: .bold, design: .rounded)
                    .monospacedDigit()
                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? largeTextLines(set) : nil)
                    .minimumScaleFactor(dynamicTypeSize.isAccessibilitySize ? 0.5 : 1)
                if !dynamicTypeSize.isAccessibilitySize { Spacer(minLength: 8) }
                // What this same set was last time, so you know what to beat before you get to it.
                if let last = lastTimeText(set) {
                    ViewThatFits(in: .horizontal) {
                        Text("Last \(last)")
                        Text(last)
                    }
                    .scaledFont(13, weight: .semibold)
                    .lineLimit(1)
                } else {
                    Text("up next")
                        .scaledFont(13)
                }
            }
            if dynamicTypeSize.isAccessibilitySize { Spacer(minLength: 0) }
        }
        .foregroundStyle(Theme.muted)
        .padding(.horizontal, 16)
        .frame(minHeight: 56)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    private func activeCard(_ set: SetEntry, entry: ExerciseEntry, history: History) -> some View {
        VStack(alignment: .leading, spacing: dynamicTypeSize.isAccessibilitySize ? 5 : 9) {
            let count = entry.allSets.count
            let badge = CapsLabel("Set \(set.index + 1) of \(count)", color: Theme.volt)
                .padding(.horizontal, 9).padding(.vertical, 6)
                .background(Theme.voltDim, in: RoundedRectangle(cornerRadius: 8))
            badge.padding(.top, 8)
            Text(SetTarget(weight: set.weight, reps: set.reps, lastWeight: set.lastWeight, lastReps: set.lastReps,
                           assisted: entry.exercise?.isAssisted ?? false, timed: entry.isTimed).beatText)
                .scaledFont(14)
                .foregroundStyle(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
            VStack(spacing: dynamicTypeSize.isAccessibilitySize ? 4 : 8) {
                stepper(value: set.weight <= 0 && entry.exercise?.isAssisted != true ? "BW" : (entry.isBodyweight ? "+" : "") + Fmt.weight(set.weight),
                        unit: entry.exercise?.isAssisted == true ? "\(Units.symbol) help" : set.weight <= 0 ? "body weight" : (entry.isBodyweight ? "\(Units.symbol) held" : Units.symbol),
                        lessLabel: "Lower weight by \(Fmt.weight(entry.increment)) \(Units.spoken)",
                        moreLabel: "Raise weight by \(Fmt.weight(entry.increment)) \(Units.spoken)",
                        less: { set.weight = entry.lighter(set.weight) },
                        more: { set.weight = entry.heavier(set.weight) },
                        type: TypeWeightAlert.label(set.weight),
                        onType: { typingWeight = set })
                if entry.isTimed {
                    // Holds count in seconds, 5 at a time.
                    stepper(value: "\(set.reps)", unit: "sec", lessLabel: "5 seconds less", moreLabel: "5 seconds more",
                            less: { set.reps = max(5, set.reps - 5) },
                            more: { set.reps += 5 })
                } else {
                    stepper(value: "\(set.reps)", unit: "reps", lessLabel: "One fewer rep", moreLabel: "One more rep",
                            less: { set.reps = max(1, set.reps - 1) },
                            more: { set.reps += 1 })
                }
            }
            if let bar = entry.plateBar, let plates = Plates.text(total: set.weight, bar: bar)
                ?? (entry.exercise?.equipment == "smith" && set.weight > 0 ? "Lighter than the bar" : nil) {
                HStack(spacing: 6) {
                    Image(systemName: "circle.circle.fill")
                        .scaledFont(12, weight: .bold)
                        .foregroundStyle(Theme.volt)
                        .accessibilityHidden(true)
                    // At the largest text the bar goes under the plates, so "2 × 45" stays on one line.
                    let large = dynamicTypeSize.isAccessibilitySize
                    let row = large ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0)) : AnyLayout(HStackLayout(spacing: 6))
                    row {
                        AmountText(plates)
                            .scaledFont(14, weight: .semibold)
                            .monospacedDigit()
                        if entry.exercise?.equipment == "smith" {
                            smithBarMenu(entry, bar: bar)
                        } else if bar > 0 {
                            Text("\(large ? "" : "· ")\(Fmt.lb(bar)) bar")
                                .scaledFont(13)
                                .foregroundStyle(Theme.muted)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .accessibilityElement(children: entry.exercise?.equipment == "smith" ? .contain : .combine)
                .accessibilityIdentifier("platesLine")
            }
            Button {
                log(set, entry: entry, history: history)
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "checkmark")
                    Text("Log set")
                }
            }
            .buttonStyle(PrimaryButtonStyle(radius: 16))
            .accessibilityIdentifier("logSet")
            .accessibilityHint("Save \(setText(set)) for \(entry.name)")
            if let previous = entry.completedSets.last, previous.index + 1 == set.index,
               previous.effort == nil || previous.effort == .easy, previous.weight == set.weight,
               let step = Progression.weightAfterTopSet(weight: previous.weight, reps: previous.reps,
                   repHigh: entry.repHigh, increment: entry.increment, start: entry.start,
                   isBodyweight: entry.isBodyweight, assisted: entry.exercise?.isAssisted == true), step != set.weight {
                Button(entry.exercise?.isAssisted == true ? "Try \(Fmt.lb(step)) of help" : "Try \(Fmt.lb(step)) this set") {
                    set.weight = step
                    context.saveOrReport()
                }
                .scaledFont(15, weight: .semibold)
                .frame(minHeight: 44)
                .accessibilityIdentifier("optionalStep")
            }
        }
        .padding(.horizontal, 14)
        .padding(.top, 6)
        .padding(.bottom, 14)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .id("activeSet")
    }

    /// Lighter sets to do first. They are a guide only and are not logged.
    @ViewBuilder
    private func warmUpCard(target: Double, entry: ExerciseEntry) -> some View {
        let bar = entry.plateBar
        let sets = WarmUp.sets(target: target, step: entry.increment, bar: bar ?? 0, start: entry.start)
        if !sets.isEmpty {
            let open = openWarmUps.contains(entry.persistentModelID)
            let low = sets.first.map { Fmt.weight($0.weight) } ?? ""
            let high = sets.last.map { Fmt.weight($0.weight) } ?? ""
            let range = sets.count > 1 ? "\(low)–\(high) \(Units.symbol)" : "\(low) \(Units.symbol)"
            VStack(alignment: .leading, spacing: 8) {
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        if open { openWarmUps.remove(entry.persistentModelID) } else { openWarmUps.insert(entry.persistentModelID) }
                    }
                } label: {
                    HStack(spacing: 8) {
                        let title = dynamicTypeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
                                                                       : AnyLayout(HStackLayout(spacing: 8))
                        title {
                            CapsLabel("Warm-up first")
                            if !open {
                                Text("\(sets.count) \(sets.count == 1 ? "set" : "sets") · \(range)")
                                    .scaledFont(13, weight: .semibold)
                                    .monospacedDigit()
                                    .foregroundStyle(Theme.text)
                                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 1)
                                    .multilineTextAlignment(.leading)
                            }
                        }
                        Spacer(minLength: 0)
                        if open {
                            Text("not logged")
                                .scaledFont(12)
                                .foregroundStyle(Theme.muted)
                        }
                        Image(systemName: "chevron.down")
                            .scaledFont(12, weight: .heavy)
                            .foregroundStyle(Theme.muted)
                            .rotationEffect(.degrees(open ? 180 : 0))
                    }
                    .frame(minHeight: 28)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(open ? "Warm-up sets, not logged. Hide" : "Warm-up: \(sets.count) sets, \(range). Show")
                .accessibilityIdentifier("warmUpToggle")
                if open {
                ForEach(Array(sets.enumerated()), id: \.offset) { _, set in
                    let row = dynamicTypeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
                                                                 : AnyLayout(HStackLayout(spacing: 10))
                    row {
                        Text("\(Fmt.lb(set.weight)) × \(set.reps)")
                            .scaledFont(15, weight: .bold)
                            .monospacedDigit()
                        if let bar, let plates = Plates.text(total: set.weight, bar: bar) {
                            Text(plates)
                                .scaledFont(13)
                                .foregroundStyle(Theme.muted)
                                .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 1)
                                .minimumScaleFactor(0.8)
                        }
                        if !dynamicTypeSize.isAccessibilitySize { Spacer(minLength: 0) }
                    }
                    .accessibilityElement(children: .combine)
                }
                }
            }
            .card(padding: 14, radius: 18)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("warmUpCard")
        }
    }

    /// − and + for small changes. When `onType` is given, tapping the number lets you type a value.
    private func stepper(value: String, unit: String, lessLabel: String, moreLabel: String,
                         less: @escaping () -> Void, more: @escaping () -> Void,
                         type typeLabel: String? = nil, onType: (() -> Void)? = nil) -> some View {
        HStack(spacing: 0) {
            CircleIconButton(systemName: "minus", label: lessLabel, fill: Theme.line, repeats: true) {
                less()
                Haptics.tap()
            }
            TypeableValue(label: typeLabel, onType: onType) {
                let number = Text(value)
                    .scaledFont(34, weight: .bold, design: .rounded)
                    .monospacedDigit()
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
                let label = Text(unit)
                    .scaledFont(12, weight: .semibold)
                    .foregroundStyle(Theme.muted)
                // Save two lines on small phones with large text. Longer units and
                // decimal weights can still use the full width on separate lines.
                ViewThatFits(in: .horizontal) {
                    if dynamicTypeSize.isAccessibilitySize {
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            number
                            label
                        }.fixedSize(horizontal: true, vertical: false)
                    }
                    VStack(spacing: 0) { number; label }
                }
                .frame(minWidth: 44, maxWidth: .infinity, minHeight: 44)
            }
            CircleIconButton(systemName: "plus", label: moreLabel, fill: Theme.line, repeats: true) {
                more()
                Haptics.tap()
            }
        }
        .padding(.horizontal, dynamicTypeSize.isAccessibilitySize ? 6 : 12)
        .padding(.vertical, dynamicTypeSize.isAccessibilitySize ? 3 : 8)
        .background(Theme.surface2, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    // MARK: actions

    /// Open a done set again to change it, keeping what it was for Undo.
    private func reopen(_ set: SetEntry, entry: ExerciseEntry) {
        guard let date = set.completedAt else { return }
        let was = UnloggedSet(setID: set.id, number: set.index + 1, set: set, entry: entry, weight: set.weight, reps: set.reps, date: date,
                              later: entry.sortedSets.filter { $0.completedAt == nil && $0.index > set.index }.map { (set: $0, weight: $0.weight) })
        Store.reopen(set, context: context)
        unlogged = was
    }

    /// A swap, here or on the Watch, deletes the sets not logged yet, so an un-checked one can be gone.
    private func isInWorkout(_ setID: UUID) -> Bool {
        workout.allEntries.contains { $0.allSets.contains { $0.id == setID } }
    }

    /// Undo: the set is logged again at its first time, and the sets after it get their weights back.
    private func putBack(_ item: UnloggedSet, history: History) {
        unlogged = nil
        guard isInWorkout(item.setID) else { return }
        // Already logged again, here or on the Watch.
        guard item.set.completedAt == nil else { return }
        item.set.weight = item.weight
        item.set.reps = item.reps
        Store.complete(item.set, in: item.entry, history: history, context: context, at: item.date)
        for later in item.later where later.set.completedAt == nil { later.set.weight = later.weight }
        context.saveOrReport()
        Haptics.tap()
    }

    private func remove(_ set: SetEntry, from entry: ExerciseEntry) {
        unlogged = nil
        withAnimation(.easeInOut(duration: 0.2)) { Store.removeSet(set, from: entry, context: context) }
        Haptics.tap()
    }

    private func log(_ set: SetEntry, entry: ExerciseEntry, history: History) {
        unlogged = nil
        let kind = Store.complete(set, in: entry, history: history, context: context)
        guard !context.hasChanges else { return }
        if let kind {
            Haptics.success()
            let shown = RecordBanner(title: "New record: \(kind.text(weight: set.weight, reps: set.reps))",
                                     detail: "\(entry.name) · \(setText(set))")
            banner = shown
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
                if banner == shown { banner = nil }
            }
        } else {
            Haptics.tap()
        }
        let everythingDone = workout.allEntries.allSatisfy(\.isDone)
        if everythingDone {
            rest.stop()
        } else if let partner = workout.partner(of: entry), partner.nextSet != nil,
                  let target = workout.sortedEntries.firstIndex(where: { $0.id == partner.id }) {
            // Superset: straight to the other exercise. Rest once both are done for this round.
            index = target
            if partner.order > entry.order {
                rest.stop()
            } else {
                rest.start(seconds: max(RestSetting.seconds(for: entry, prefs: prefs), RestSetting.seconds(for: partner, prefs: prefs)),
                           title: workout.title, next: workout.nextUpText(after: partner),
                           exercises: [entry.exerciseID, partner.exerciseID])
            }
        } else {
            rest.start(seconds: RestSetting.seconds(for: entry, prefs: prefs), title: workout.title,
                       next: workout.nextUpText(after: entry), exercises: [entry.exerciseID])
        }
    }

    private var finishTitle: String {
        let left = workout.unconfirmedSets.count
        if workout.completedSets.isEmpty { return "Nothing logged yet. Discard this workout?" }
        return left == 0 ? "Finish this workout?" : "Finish now? \(left) set\(left == 1 ? "" : "s") not logged will be left out."
    }

    /// Asks first only when sets are logged on it; an exercise added by mistake goes in one tap.
    private func requestRemove(_ entry: ExerciseEntry) {
        if entry.completedSets.isEmpty { remove(entry) } else { removing = entry }
    }

    private func remove(_ entry: ExerciseEntry) {
        let entries = workout.sortedEntries
        let at = entries.firstIndex { $0.id == entry.id } ?? index
        unlogged = nil
        withAnimation {
            Store.remove(entry, from: workout, context: context)
            // Stay on the exercise that slid into its place, or the new last one.
            index = min(at, max(workout.allEntries.count - 1, 0))
        }
        removing = nil
    }

    private func requestFinish() {
        let left = !workout.unconfirmedSets.isEmpty
        if left || workout.completedSets.isEmpty {
            confirmFinish = true
        } else {
            finish()
        }
    }

    private func finish() {
        guard !workout.completedSets.isEmpty else {
            discard()
            return
        }
        guard Store.finish(workout, context: context) else { return }
        rest.endWorkout()
        Haptics.success()
        let start = workout.startedAt
        let end = workout.endedAt ?? Date()
        // When the Apple Watch recorded this workout (with heart rate), it saves it to Health itself.
        guard !WatchLink.shared.watchSavesToHealth(workout.id) else { return }
        Task { @MainActor in
            // If this workout was finished before and reopened, its earlier Health entry is replaced.
            if await health.saveLifting(id: workout.id, start: start, end: end) {
                workout.savedToHealth = true
                context.saveOrReport()
            }
        }
    }

    private func discard() {
        rest.endWorkout()
        onDiscard()
        // Delete after the screen has closed, so nothing on screen is still showing the workout.
        let store = context
        let abandoned = workout
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
            Store.finish(abandoned, context: store)
        }
    }
}

// MARK: - pieces

/// Bottom bar with the rest countdown.
struct RestBar: View {
    /// The exercises this rest follows (two for a superset). Set rest remembers the time for them.
    let exercises: [ExerciseEntry]
    @EnvironmentObject private var rest: RestTimer
    @Environment(\.modelContext) private var context
    @Query private var prefs: [ExercisePrefs]

    var body: some View {
        VStack(spacing: 8) {
            RestProgressBar(clock: rest.clock)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    countdown.fixedSize()
                    Spacer(minLength: 0)
                    addTime
                    setRest
                    endRest
                }
                // At larger text, two rows, so the bar leaves room for Log set.
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        countdown.fixedSize()
                        Spacer(minLength: 0)
                        endRest
                    }
                    HStack(spacing: 8) {
                        addTime
                        setRest
                    }
                }
                VStack(alignment: .leading, spacing: 4) {
                    countdown
                    addTime
                    setRest
                    endRest
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16)
        }
        .padding(.bottom, 6)
        .background(Theme.surface.ignoresSafeArea(edges: .bottom))
        .transition(.move(edge: .bottom))
    }

    private var countdown: some View {
        RestCountdown(clock: rest.clock)
    }

    private var addTime: some View {
        Button("+15 s") { rest.add(seconds: 15) }
            .buttonStyle(SmallChipStyle(fill: Theme.line))
            .accessibilityLabel("Add 15 seconds of rest")
    }

    /// For when you are ready before the countdown is.
    private var endRest: some View {
        Button("End rest") { rest.stop() }
            .buttonStyle(SmallChipStyle(fill: Theme.voltDim, foreground: Theme.volt))
            .accessibilityIdentifier("endRest")
    }

    /// "Rest after Bench press", or both names for a superset.
    private var subject: String {
        exercises.map(\.name).joined(separator: " and ")
    }

    /// The length this rest started at, rounded to whole seconds.
    private var length: Int { Int(rest.total.rounded()) }

    private var hasCustom: Bool {
        exercises.contains { RestSetting.custom($0.exerciseID, in: prefs) != nil }
    }

    /// Pick how long to rest after this exercise. The time is remembered for it, so next time it starts there.
    @ViewBuilder
    private var setRest: some View {
        if !exercises.isEmpty { setRestMenu }
    }

    private var setRestMenu: some View {
        Menu {
            // The list is short, so everything fits above the rest bar without scrolling.
            if hasCustom {
                Button { choose(0) } label: {
                    Label("Use the usual rest", systemImage: "arrow.uturn.backward")
                }
            }
            Section("Saved for \(subject)") {
                ForEach(RestSetting.timerChoices, id: \.self) { seconds in
                    Button { choose(seconds) } label: {
                        if seconds == length {
                            Label(RestSetting.label(seconds), systemImage: "checkmark")
                        } else {
                            Text(RestSetting.label(seconds))
                        }
                    }
                }
            }
        } label: {
            Text("Set rest")
                .modifier(SmallChipLook(fill: Theme.line))
        }
        .menuOrder(.fixed)
        .accessibilityLabel("Set rest time for \(subject)")
        .accessibilityHint("Currently \(RestSetting.label(length)).")
        .accessibilityIdentifier("setRest")
    }

    /// Remember `seconds` for these exercises (0 goes back to the usual rest) and change this countdown to match.
    private func choose(_ seconds: Int) {
        Store.setRest(seconds, for: exercises.map(\.exerciseID), context: context)
        let usual = exercises.map { RestSetting.seconds(default: $0.restSeconds) }.max() ?? length
        rest.setLength(seconds: seconds > 0 ? seconds : usual)
        Haptics.tap()
    }
}

/// The seconds left. Watches the rest clock itself, so only this redraws on each tick.
/// Once rest is over it counts up ("+0:01", "+0:02"…) in a softer grey: there if you want it, never shouting.
private struct RestCountdown: View {
    @ObservedObject var clock: RestClock
    @EnvironmentObject private var rest: RestTimer

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            CapsLabel(rest.isOver ? "Rest over" : "Rest")
            Text(rest.text)
                .scaledFont(28, weight: .bold, design: .rounded)
                .monospacedDigit()
                .foregroundStyle(rest.isOver ? Theme.muted : Theme.text)
                .lineLimit(1)
                .fixedSize()
                .accessibilityLabel(spoken)
        }
        .accessibilityIdentifier(rest.isOver ? "restOvertime" : "restCountdown")
    }

    private var spoken: String {
        guard rest.isOver else { return "\(rest.text) of rest left" }
        let seconds = Int(rest.overtime.rounded(.down))
        let minutes = seconds / 60, secs = seconds % 60
        let parts = (minutes > 0 ? ["\(minutes) minute\(minutes == 1 ? "" : "s")"] : []) + ["\(secs) second\(secs == 1 ? "" : "s")"]
        return "Rest is over, \(parts.joined(separator: " ")) ago"
    }
}

/// The bar under the countdown. Also watches the rest clock itself.
private struct RestProgressBar: View {
    @ObservedObject var clock: RestClock
    @EnvironmentObject private var rest: RestTimer

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.line)
                Capsule().fill(rest.isOver ? Theme.muted.opacity(0.5) : Theme.volt).frame(width: proxy.size.width * rest.progress)
            }
        }
        .frame(height: 3)
        .accessibilityHidden(true)
    }
}

/// The personal-record celebration that drops in from the top.
struct RecordBannerView: View {
    let title: String
    let detail: String
    @State private var burst = false

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "trophy.fill")
                .scaledFont(22, weight: .bold)
                .scaleEffect(burst ? 1 : 0.4)
                .rotationEffect(.degrees(burst ? 0 : -25))
            VStack(alignment: .leading, spacing: 1) {
                Text(title).scaledFont(16, weight: .heavy)
                Text(detail).scaledFont(13, weight: .medium).foregroundStyle(Theme.onVoltSoft)
            }
            Spacer(minLength: 0)
        }
        .foregroundStyle(Theme.onVolt)
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
        .background(Theme.volt, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(alignment: .center) { sparks }
        .padding(.horizontal, 16)
        .shadow(color: Theme.volt.opacity(0.35), radius: 24, y: 8)
        .onAppear {
            withAnimation(.spring(duration: 0.5, bounce: 0.5)) { burst = true }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isStaticText)
    }

    /// A small burst of dots flying outward.
    private var sparks: some View {
        ZStack {
            ForEach(0..<12, id: \.self) { i in
                let angle = Double(i) / 12 * 2 * .pi
                Circle()
                    .fill(i % 2 == 0 ? Theme.volt : Theme.text)
                    .frame(width: 6, height: 6)
                    .offset(x: burst ? cos(angle) * 150 : 0, y: burst ? sin(angle) * 70 : 0)
                    .opacity(burst ? 0 : 1)
                    .animation(.easeOut(duration: 0.9), value: burst)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Size the two controls using their *actual* numbers and units. Equal halves can
/// truncate a fractional weight even with two short digits on the reps side.
struct SetControlsLayout: Layout {
    let stack: Bool
    private let gap: CGFloat = 8

    private func frames(width: CGFloat?, subviews: Subviews) -> [CGRect] {
        guard subviews.count == 2 else { return [] }
        let ideal = subviews.map { $0.sizeThatFits(.unspecified) }
        let total = ideal[0].width + gap + ideal[1].width
        let available = width.flatMap { $0.isFinite ? $0 : nil } ?? total
        if stack || available < total {
            let sizes = subviews.map { $0.sizeThatFits(ProposedViewSize(width: available, height: nil)) }
            return [CGRect(x: 0, y: 0, width: available, height: sizes[0].height),
                    CGRect(x: 0, y: sizes[0].height + gap, width: available, height: sizes[1].height)]
        }
        let first = min(max((available - gap) / 2, ideal[0].width), available - gap - ideal[1].width)
        let height = max(ideal[0].height, ideal[1].height)
        return [CGRect(x: 0, y: 0, width: first, height: height),
                CGRect(x: first + gap, y: 0, width: available - gap - first, height: height)]
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let last = frames(width: proposal.width, subviews: subviews).last else { return .zero }
        return CGSize(width: last.maxX, height: last.maxY)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (view, frame) in zip(subviews, frames(width: bounds.width, subviews: subviews)) {
            view.place(at: CGPoint(x: bounds.minX + frame.midX, y: bounds.minY + frame.midY),
                       anchor: .center, proposal: ProposedViewSize(frame.size))
        }
    }
}

/// The number between − and +. With `onType`, a tap on it opens the number pad.
struct TypeableValue<Content: View>: View {
    let label: String?
    let onType: (() -> Void)?
    @ViewBuilder let content: () -> Content

    var body: some View {
        if let onType {
            Button(action: onType) {
                content().contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(label ?? "")
            .accessibilityHint("Double tap to type a weight")
            .accessibilityIdentifier("typeWeight")
        } else {
            content()
        }
    }
}

/// Type a weight instead of tapping + many times: 135 to 225 is one tap and three digits.
/// A blank or unreadable entry leaves the weight as it was.
struct TypeWeightAlert: ViewModifier {
    @Binding var typing: SetEntry?
    var onChange: () -> Void = {}
    @State private var draft = ""

    static func label(_ weight: Double) -> String {
        weight > 0 ? "Weight: \(Fmt.weight(weight)) \(Units.spoken)" : "Weight: body weight"
    }

    func body(content: Content) -> some View {
        content.alert("Weight", isPresented: Binding(get: { typing != nil }, set: { if !$0 { typing = nil } }),
                      presenting: typing) { target in
            TextField(target.weight > 0 ? Fmt.weight(target.weight) : "0", text: $draft)
                .keyboardType(.decimalPad)
                .accessibilityIdentifier("typedWeight")
            Button("Set") {
                if let value = Fmt.parseWeight(draft), value != target.weight {
                    target.weight = value
                    onChange()
                    Haptics.tap()
                }
                draft = ""
            }
            .accessibilityIdentifier("setTypedWeight")
            Button("Cancel", role: .cancel) { draft = "" }
        } message: { _ in
            Text("In \(Units.spoken). 0 means body weight only.")
        }
    }
}

/// Your own note for an exercise. Unlike machine settings, it shows at every gym.
private struct ExerciseNoteAlert: ViewModifier {
    @Binding var exercise: ExerciseDef?
    @Binding var draft: String
    @Environment(\.modelContext) private var context

    func body(content: Content) -> some View {
        content.alert("Your note", isPresented: Binding(get: { exercise != nil }, set: { if !$0 { exercise = nil } }),
                      presenting: exercise) { exercise in
            TextField("Elbows in, pause at the bottom", text: $draft)
                .accessibilityIdentifier("exerciseNoteField")
            Button("Save") { Store.setNote(draft, for: exercise.id, context: context) }
            Button("Cancel", role: .cancel) {}
        } message: { exercise in
            Text("Shows every time you do \(exercise.name), at any gym. Leave it empty to remove it.")
        }
    }
}
