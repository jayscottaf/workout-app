import SwiftUI
import SwiftData

/// One-tap swap to an equivalent exercise when a machine is taken or missing.
struct SwapSheet: View {
    let entry: ExerciseEntry
    let gym: Gym?
    let history: History
    /// Exercises already in this workout, so a swap does not double one up.
    var taken: Set<String> = []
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

                if let current, let gym, entry.completedSets.isEmpty,
                   let instead = Planner.replacement(whenMissing: current, gym: gym.info, history: history, excluding: taken) {
                    missingButton(current, gym: gym, instead: instead)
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
                                    AmountText(option.detail)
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

    /// Nobody lists a gym's machines by hand. When a suggested one isn't there, this swaps it and stops suggesting it here.
    private func missingButton(_ current: ExerciseDef, gym: Gym, instead: ExerciseDef) -> some View {
        Button {
            Store.setHas(current.equipmentType, false, gym: gym, context: context)
            Usage.count(.machineMissing)
            // For today: from now on the routine finds the closest thing this gym has by itself.
            choose(instead, false)
        } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("My gym doesn't have this").scaledFont(16, weight: .bold)
                    Text("Switches to \(instead.name) and stops suggesting \(current.equipmentType.name.lowercased()) at \(gym.name).")
                        .scaledFont(13)
                        .foregroundStyle(Theme.muted)
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Image(systemName: "mappin.slash").foregroundStyle(Theme.volt)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Theme.line, lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("gymMissing")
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
