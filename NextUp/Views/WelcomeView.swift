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

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                Image(systemName: "dumbbell.fill").font(.largeTitle).foregroundStyle(Theme.volt)
                Text("Your first workout").scaledFont(32, weight: .heavy, design: .rounded)
                    .accessibilityAddTraits(.isHeader)
                Text("Adjust the weight and reps, then tap Log set. Next time, your sets guide the plan.")
                    .foregroundStyle(Theme.muted)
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
                Button("See today's plan", action: onDone)
                    .buttonStyle(PrimaryButtonStyle()).accessibilityIdentifier("welcomeDone")
                Text("Start with a three-day routine and common gym equipment. Customize them whenever you like in Settings and Gyms.")
                    .scaledFont(14).foregroundStyle(Theme.muted)
            }
            .padding(24)
        }.screen()
    }
}
