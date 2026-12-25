import SwiftUI
import SwiftData

struct StartingLoadPicker: View {
    @AppStorage(StartingLoad.key) private var load = StartingLoad.current.rawValue
    var body: some View {
        Picker("First weights", selection: $load) {
            ForEach(StartingLoad.allCases, id: \.self) { Text($0.rawValue).tag($0.rawValue) }
        }
        .pickerStyle(.segmented)
        .accessibilityIdentifier("startingLoad")
    }
}

struct WelcomeView: View {
    static let seenKey = "didSeeWelcome"
    @Environment(\.modelContext) private var context
    let onDone: () -> Void
    @AppStorage(Units.key) private var unitRaw = WeightUnit.lb.rawValue
    @AppStorage("weeklyGoal") private var weeklyGoal = 3
    @State private var daysPerWeek = 3
    /// The routine picked by hand. Until then the choice follows the days per week.
    @State private var picked: String?

    private var suggested: RoutinePreset { Presets.suggested(daysPerWeek: daysPerWeek) }
    private var chosen: RoutinePreset { Presets.all.first { $0.id == picked } ?? suggested }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                Image(systemName: "dumbbell.fill").font(.largeTitle).foregroundStyle(Theme.volt)
                Text("Your first workout").scaledTitle(32)
                    .accessibilityAddTraits(.isHeader)
                Text("Adjust the weight and reps, then tap Log set. Next time, your sets guide the plan.")
                    .foregroundStyle(Theme.muted)
                VStack(alignment: .leading, spacing: 14) {
                    CapsLabel("Your routine")
                    Stepper("\(daysPerWeek) day\(daysPerWeek == 1 ? "" : "s") a week", value: $daysPerWeek, in: 1...7)
                        .scaledFont(17, weight: .semibold)
                        .accessibilityIdentifier("welcomeDays")
                    ForEach(Presets.all) { preset in routineRow(preset) }
                    Text("Days take turns, so a missed day just moves to your next visit.")
                        .scaledFont(15).foregroundStyle(Theme.muted)
                }.card()
                VStack(alignment: .leading, spacing: 14) {
                    CapsLabel("Units")
                    Picker("Weights in", selection: Binding(
                        get: { WeightUnit(rawValue: unitRaw) ?? .lb },
                        set: { unit in
                            Store.switchUnit(to: unit, context: context)
                            unitRaw = unit.rawValue
                        })) {
                        Text("Pounds (lb)").tag(WeightUnit.lb)
                        Text("Kilograms (kg)").tag(WeightUnit.kg)
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("welcomeUnit")
                    CapsLabel("First weights").padding(.top, 8)
                    StartingLoadPicker()
                    Text("Choose Lighter if you're unsure. You can change every suggestion.")
                        .scaledFont(15).foregroundStyle(Theme.muted)
                }.card()
                // Above the button, so it has been on screen before counting starts.
                Text("Next Up shares anonymous counts, like workouts finished, to help improve the app. You can turn that off in Settings, Your data.")
                    .scaledFont(14).foregroundStyle(Theme.muted)
                Button("See today's plan") {
                    RoutineStore.shared.use(chosen)
                    weeklyGoal = daysPerWeek
                    onDone()
                    Usage.firstScreenDone()
                    Usage.opened()
                    Usage.count(.setupFinished(routine: chosen.id, daysPerWeek: daysPerWeek))
                }
                    .buttonStyle(PrimaryButtonStyle()).accessibilityIdentifier("welcomeDone")
                Text("You can change any of this later in Settings.")
                    .scaledFont(14).foregroundStyle(Theme.muted)
            }
            .padding(24)
        }.screen()
    }

    private func routineRow(_ preset: RoutinePreset) -> some View {
        let selected = preset.id == chosen.id
        return Button {
            picked = preset.id
            Haptics.tap()
        } label: {
            HStack(spacing: 12) {
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .scaledFont(22)
                    .foregroundStyle(selected ? Theme.volt : Theme.faint)
                VStack(alignment: .leading, spacing: 2) {
                    Text(preset.name).scaledFont(16, weight: .semibold)
                    Text(preset.id == suggested.id ? "Suggested. \(preset.summary)" : preset.summary)
                        .scaledFont(14).foregroundStyle(Theme.muted)
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("welcomeRoutine-\(preset.id)")
    }
}
