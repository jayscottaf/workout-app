import SwiftUI
import SwiftData

/// Fix a workout after the fact: change the weight or reps of a set, or remove a set logged by mistake.
/// When it closes, personal records are worked out again across all workouts.
struct EditWorkoutSheet: View {
    /// Redraws every weight when pounds or kilograms is changed in Settings.
    @AppStorage(Units.key) private var weightUnit = WeightUnit.lb.rawValue
    let workout: Workout

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var editing: UUID?
    @State private var changed = false
    @State private var typingWeight: SetEntry?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Edit workout")
                            .scaledFont(26, weight: .heavy, design: .rounded)
                            .accessibilityAddTraits(.isHeader)
                        Text("Tap a set to change it.")
                            .scaledFont(14)
                            .foregroundStyle(Theme.muted)
                    }
                    Spacer()
                    Button("Done") { close() }
                        .buttonStyle(ChipButtonStyle(foreground: Theme.volt))
                        .accessibilityIdentifier("editDone")
                }

                ForEach(workout.sortedEntries) { entry in
                    VStack(alignment: .leading, spacing: 8) {
                        Text(entry.name).scaledFont(16, weight: .bold)
                        ForEach(entry.completedSets) { set in
                            if editing == set.id {
                                editor(set, entry: entry)
                            } else {
                                row(set)
                            }
                        }
                    }
                    .card()
                }
            }
            .padding(20)
            .padding(.top, 8)
        }
        .screen()
        .animation(.easeOut(duration: 0.2), value: editing)
        .modifier(TypeWeightAlert(typing: $typingWeight, onChange: { changed = true }))
        .interactiveDismissDisabled(changed)
    }

    private func label(_ set: SetEntry) -> String {
        SetCount.amount(weight: set.weight, count: set.reps, timed: set.isTimed)
    }

    private func row(_ set: SetEntry) -> some View {
        Button { editing = set.id } label: {
            HStack(spacing: 14) {
                Text("\(set.index + 1)")
                    .scaledFont(13, weight: .bold)
                    .foregroundStyle(Theme.muted)
                    .frame(width: 22, alignment: .leading)
                Text(label(set))
                    .scaledFont(19, weight: .bold, design: .rounded)
                    .monospacedDigit()
                Spacer(minLength: 0)
                Image(systemName: "pencil")
                    .scaledFont(14, weight: .bold)
                    .foregroundStyle(Theme.muted)
            }
            .padding(.horizontal, 14)
            .frame(height: 50)
            .background(Theme.surface2, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Set \(set.index + 1): \(label(set))")
        .accessibilityHint("Double tap to edit this set")
        .accessibilityIdentifier("editSetRow")
    }

    private func editor(_ set: SetEntry, entry: ExerciseEntry) -> some View {
        VStack(spacing: 10) {
            SetControlsLayout(stack: dynamicTypeSize.isAccessibilitySize) {
                stepper(value: set.weight <= 0 ? "BW" : Fmt.weight(set.weight), unit: set.weight <= 0 ? "body weight" : Units.symbol,
                        lessLabel: "Lower weight", moreLabel: "Raise weight",
                        less: { set.weight = entry.lighter(set.weight) },
                        more: { set.weight = entry.heavier(set.weight) },
                        type: TypeWeightAlert.label(set.weight),
                        onType: { typingWeight = set })
                stepper(value: "\(set.reps)", unit: set.isTimed ? "sec" : "reps",
                        lessLabel: set.isTimed ? "5 seconds less" : "One fewer rep",
                        moreLabel: set.isTimed ? "5 seconds more" : "One more rep",
                        less: { set.reps = set.isTimed ? max(5, set.reps - 5) : max(1, set.reps - 1) },
                        more: { set.reps += set.isTimed ? 5 : 1 })
            }
            HStack(spacing: 8) {
                if workout.completedSets.count > 1 {
                    Button("Remove set", role: .destructive) { remove(set, from: entry) }
                        .buttonStyle(ChipButtonStyle(foreground: Color(hex: 0xFF6961)))
                        .accessibilityIdentifier("removeSet")
                }
                Spacer()
                Button("OK") { editing = nil }
                    .buttonStyle(ChipButtonStyle(foreground: Theme.volt))
                    .accessibilityIdentifier("editSetOK")
            }
        }
        .padding(10)
        .background(Theme.surface2, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Theme.volt, lineWidth: 2))
    }

    private func stepper(value: String, unit: String, lessLabel: String, moreLabel: String,
                         less: @escaping () -> Void, more: @escaping () -> Void,
                         type typeLabel: String? = nil, onType: (() -> Void)? = nil) -> some View {
        HStack(spacing: 0) {
            CircleIconButton(systemName: "minus", label: lessLabel, fill: Theme.line, repeats: true) {
                less()
                changed = true
                Haptics.tap()
            }
            TypeableValue(label: typeLabel, onType: onType) {
                VStack(spacing: 0) {
                    Text(value)
                        .scaledFont(26, weight: .heavy, design: .rounded)
                        .monospacedDigit()
                        .minimumScaleFactor(0.6)
                        .lineLimit(1)
                    Text(unit)
                        .scaledFont(12, weight: .semibold)
                        .foregroundStyle(Theme.muted)
                        .lineLimit(1)
                }
                .frame(minWidth: 44, maxWidth: .infinity, minHeight: 44)
            }
            CircleIconButton(systemName: "plus", label: moreLabel, fill: Theme.line, repeats: true) {
                more()
                changed = true
                Haptics.tap()
            }
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 8)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func remove(_ set: SetEntry, from entry: ExerciseEntry) {
        editing = nil
        changed = true
        Store.remove(set, from: entry, context: context)
    }

    private func close() {
        if changed { Store.recountRecords(context: context) }
        dismiss()
    }
}
