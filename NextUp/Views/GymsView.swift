import SwiftUI
import SwiftData

/// Each gym with its own equipment. Machines keep separate history per gym; free weights share one.
struct GymsView: View {
    /// Redraws every weight when pounds or kilograms is changed in Settings.
    @AppStorage(Units.key) private var weightUnit = WeightUnit.lb.rawValue
    @Environment(\.modelContext) private var context
    @Query(sort: \Gym.createdAt) private var gyms: [Gym]
    @Query private var workouts: [Workout]
    @AppStorage("currentGymID") private var currentGymID = ""

    @State private var selectedID: UUID?
    @State private var showAddGym = false
    @State private var showAddEquipment = false
    @State private var editing: Equipment?
    @State private var renaming = false
    @State private var nameDraft = ""
    @State private var confirmDelete = false
    @State private var tickingGym: Gym?
    @State private var group: MuscleGroup?
    @State private var query = ""

    private var currentGym: Gym? { gyms.first { $0.id.uuidString == currentGymID } ?? gyms.first }
    private var selected: Gym? { gyms.first { $0.id == selectedID } ?? currentGym }

    var body: some View {
        let gym = selected
        let counts = sessionCounts()

        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Text("Gyms")
                        .scaledFont(34, weight: .heavy, design: .rounded)
                        .accessibilityAddTraits(.isHeader)
                    Spacer()
                    CircleIconButton(systemName: "plus", label: "Add a gym", fill: Theme.surface, foreground: Theme.volt) {
                        showAddGym = true
                    }
                }

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(gyms) { item in
                            Button(item.name) {
                                // Tapping the gym already shown opens its equipment list.
                                if item.id == gym?.id { tickingGym = item } else { selectedID = item.id }
                            }
                            .accessibilityIdentifier("gymChip-\(item.name)")
                                .buttonStyle(ChipButtonStyle(fill: item.id == gym?.id ? Theme.volt : Theme.surface,
                                                             foreground: item.id == gym?.id ? Theme.onVolt : Theme.text))
                        }
                    }
                }

                if let gym {
                    gymCard(gym)
                    Button { tickingGym = gym } label: {
                        Label("Choose equipment at \(gym.name)", systemImage: "checklist")
                            .scaledFont(16, weight: .bold)
                            .foregroundStyle(Theme.onVolt)
                            .frame(maxWidth: .infinity, minHeight: 52)
                            .background(Theme.volt, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("chooseEquipment")
                    EquipmentFilterBar(group: $group, query: $query)
                    let types = EquipmentDirectory.matching(query, group: group, gym: gym.info)
                    let ids = Set(types.map(\.id))
                    let filtered = gym.items.filter { ids.contains($0.type?.catalogID ?? $0.typeID) }
                        .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
                    let shared = filtered.filter { $0.type?.category != .machine }
                    let machines = filtered.filter { $0.type?.category == .machine }
                    if filtered.isEmpty {
                        Text("No matching equipment at this gym. Tap Add equipment to find more.")
                            .foregroundStyle(Theme.muted)
                    }
                    if !shared.isEmpty {
                        section("Free weights and body weight", shared, counts: counts)
                    }
                    if !machines.isEmpty {
                        section("Machines · tracked separately here", machines, counts: counts)
                    }
                    let hidden = gym.allEquipment.filter { $0.disabledAt != nil }
                    if !hidden.isEmpty {
                        DisclosureGroup("Removed equipment (\(hidden.count))") {
                            ForEach(hidden) { item in
                                Button("Restore \(item.name)") {
                                    item.disabledAt = nil
                                    item.confirmed = true
                                    context.saveOrReport()
                                }
                                .frame(minHeight: 44)
                            }
                        }
                        .padding(.horizontal)
                    }
                    Button("Add equipment") { showAddEquipment = true }
                        .scaledFont(15, weight: .bold)
                        .foregroundStyle(Theme.volt)
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Theme.line, lineWidth: 1))
                        .buttonStyle(.plain)
                    Text("Suggestions only use equipment listed here. Set each one's step size to match the real jumps between weights, so \"next weight up\" is a weight you can actually load.")
                        .scaledFont(13)
                        .foregroundStyle(Theme.muted)
                } else {
                    Text("Add your first gym to get suggestions that match its equipment.")
                        .foregroundStyle(Theme.muted)
                        .card()
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 24)
        }
        .screen()
        .sheet(isPresented: $showAddGym) {
            AddGymSheet { name, typeIDs in
                let gym = Store.makeGym(name: name, typeIDs: typeIDs, context: context)
                context.saveOrReport()
                selectedID = gym.id
            }
        }
        .sheet(isPresented: $showAddEquipment) {
            if let gym { AddEquipmentSheet(gym: gym) }
        }
        .sheet(item: $tickingGym) { item in
            GymEquipmentSheet(gym: item)
        }
        .sheet(item: $editing) { item in
            EquipmentEditSheet(equipment: item)
        }
        .alert("Rename gym", isPresented: $renaming) {
            TextField("Name", text: $nameDraft)
            Button("Save") {
                let name = nameDraft.trimmingCharacters(in: .whitespaces)
                if !name.isEmpty { gym?.name = name }
                context.saveOrReport()
            }
            Button("Cancel", role: .cancel) {}
        }
        .confirmationDialog("Delete \(gym?.name ?? "this gym")? Workouts you logged there are kept.",
                            isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete gym", role: .destructive) {
                if let gym {
                    if gym.id.uuidString == currentGymID { currentGymID = "" }
                    selectedID = nil
                    context.delete(gym)
                    context.saveOrReport()
                }
            }
            Button("Keep it", role: .cancel) {}
        }
    }

    private func gymCard(_ gym: Gym) -> some View {
        let isCurrent = gym.id == currentGym?.id
        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(gym.name).scaledFont(17, weight: .bold)
                Text("\(isCurrent ? "You are training here" : "Not your current gym") · \(gym.items.count) pieces of equipment")
                    .scaledFont(13)
                    .foregroundStyle(Theme.muted)
            }
            Spacer(minLength: 0)
            if isCurrent {
                Text("CURRENT")
                    .scaledFont(12, weight: .heavy)
                    .foregroundStyle(Theme.volt)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(Theme.voltDim, in: RoundedRectangle(cornerRadius: 8))
            } else {
                Button("Train here") { currentGymID = gym.id.uuidString }
                    .buttonStyle(ChipButtonStyle(fill: Theme.volt, foreground: Theme.onVolt))
            }
            Menu {
                Button("Rename") {
                    nameDraft = gym.name
                    renaming = true
                }
                if gyms.count > 1 {
                    Button("Delete gym", role: .destructive) { confirmDelete = true }
                }
            } label: {
                Image(systemName: "ellipsis")
                    .scaledFont(16, weight: .heavy)
                    .foregroundStyle(Theme.muted)
                    .frame(width: 44, height: 44)
            }
            .accessibilityLabel("More options for \(gym.name)")
        }
        .card()
    }

    private func section(_ title: String, _ items: [Equipment], counts: [UUID: Int]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            CapsLabel(title)
            VStack(spacing: 0) {
                ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                    if index > 0 { Rectangle().fill(Theme.line).frame(height: 1).padding(.leading, 16) }
                    Button { editing = item } label: {
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.name).scaledFont(16, weight: .semibold)
                                if !item.confirmed && (counts[item.id] ?? 0) == 0 {
                                    Text("Assumed available").scaledFont(12).foregroundStyle(Theme.amber)
                                } else if item.preferred {
                                    Text("Preferred").scaledFont(12).foregroundStyle(Theme.volt)
                                }
                                Text("\(item.type?.loading ?? "Equipment") · \(Fmt.lb(item.increment)) steps\(item.stackOffset > 0 ? " from \(Fmt.weight(item.stackOffset))" : "")")
                                    .scaledFont(13)
                                    .foregroundStyle(Theme.muted)
                            }
                            Spacer(minLength: 8)
                            let count = counts[item.id] ?? 0
                            if count > 0 {
                                Text("\(count) session\(count == 1 ? "" : "s")")
                                    .scaledFont(13)
                                    .foregroundStyle(Theme.muted)
                            }
                            Image(systemName: "chevron.right")
                                .scaledFont(12, weight: .heavy)
                                .foregroundStyle(Theme.faint)
                        }
                        .padding(.horizontal, 16)
                        .frame(minHeight: 60)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        }
    }

    /// How many finished sessions used each piece of equipment.
    private func sessionCounts() -> [UUID: Int] {
        var counts: [UUID: Int] = [:]
        for workout in workouts where workout.endedAt != nil {
            for id in Set(workout.sortedEntries.compactMap(\.equipmentID)) {
                counts[id, default: 0] += 1
            }
        }
        return counts
    }
}

struct AddGymSheet: View {
    let onSave: (String, [String]) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var group: MuscleGroup?
    @State private var query = ""
    /// Start with the usual stations and let the user adjust them.
    @State private var chosen = Set(EquipmentCatalog.commonIDs)
    @State private var showList = false
    @State private var newMachine = false

    private var summary: String {
        let total = EquipmentDirectory.matching().count
        return chosen.count >= total ? "Everything (\(total))" : "\(chosen.count) of \(total)"
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Name") {
                    TextField("For example: Downtown gym", text: $name)
                }
                Section {
                    DisclosureGroup(isExpanded: $showList) {
                        HStack {
                            Button("Tick all") { chosen = Set(EquipmentDirectory.matching().map(\.id)) }
                                .disabled(chosen.count >= EquipmentDirectory.matching().count)
                            Spacer()
                            Button("Clear all") { chosen.removeAll() }
                                .disabled(chosen.isEmpty)
                        }
                        .buttonStyle(.borderless)
                        EquipmentFilterBar(group: $group, query: $query)
                        ForEach(EquipmentDirectory.matching(query, group: group)) { type in
                            Toggle(type.name, isOn: Binding(
                                get: { chosen.contains(type.id) },
                                set: { isOn in
                                    if isOn { chosen.insert(type.id) } else { chosen.remove(type.id) }
                                }))
                        }
                        Button("Add a machine that is not listed") { newMachine = true }
                    } label: {
                        LabeledContent("Equipment", value: summary)
                    }
                    .accessibilityIdentifier("newGymEquipment")
                } footer: {
                    Text("Common equipment is selected to start. Open the list to adjust what this gym has. You can change it any time.")
                }
            }
            .navigationTitle("New gym")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        let ordered = EquipmentCatalog.all.map(\.id).filter { chosen.contains($0) }
                        onSave(name.trimmingCharacters(in: .whitespaces), ordered)
                        dismiss()
                    }
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .sheet(isPresented: $newMachine) {
                NewMachineSheet(gym: nil) { chosen.insert($0.id) }
            }
        }
    }
}

struct AddEquipmentSheet: View {
    let gym: Gym
    @State private var group: MuscleGroup?
    @State private var query = ""
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @State private var newMachine = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    EquipmentFilterBar(group: $group, query: $query)
                    let types = EquipmentDirectory.matching(query, group: group, gym: gym.info)
                    if types.isEmpty { Text("No matches. Try a different name or muscle group.").foregroundStyle(.secondary) }
                    ForEach(types) { type in
                        let have = gym.items.filter { $0.info.matches(type.id) }.count
                        Button {
                            if have == 0 {
                                Store.setHas(type, true, gym: gym, context: context)
                                return
                            }
                            let item = Equipment(typeID: type.id, name: "\(type.name) \(have + 1)",
                                                 increment: type.step)
                            context.insert(item)
                            item.gym = gym
                            context.saveOrReport()
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(type.name).foregroundStyle(Theme.text)
                                    Text(type.loading).font(.footnote).foregroundStyle(.secondary)
                                }
                                Spacer()
                                if have > 0 {
                                    Text("\(have) added").font(.footnote).foregroundStyle(.secondary)
                                }
                                Image(systemName: "plus.circle.fill").foregroundStyle(Theme.volt)
                            }
                        }
                    }
                    Button("Add a machine that is not listed") { newMachine = true }
                } footer: {
                    Text("Add the same machine twice if the gym has two that feel different. Each keeps its own history.")
                }
            }
            .navigationTitle("Add to \(gym.name)")
            .navigationBarTitleDisplayMode(.inline)
            .sheet(isPresented: $newMachine) { NewMachineSheet(gym: gym) }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
    }
}

struct EquipmentEditSheet: View {
    @Bindable var equipment: Equipment
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context

    var body: some View {
        NavigationStack {
            Form {
                Section("Name") {
                    TextField("Name", text: $equipment.name)
                }
                Section {
                    Stepper("Goes up in \(Fmt.lb(equipment.increment)) steps", value: $equipment.increment,
                            in: Units.step(1)...Units.step(50), step: Units.step(2.5))
                } footer: {
                    Text(equipment.type?.category == .machine
                         ? "This machine keeps its own history, because the same number on a different machine is not the same effort."
                         : "Free weights share one history across all your gyms. Only the step size is specific to this gym.")
                }
                if equipment.type?.category == .machine, equipment.typeID != "smith",
                   StackGrid.startChoices(step: equipment.increment, smallest: Units.stepChoices().first ?? 0).count > 1 {
                    Section {
                        Picker("Stack goes", selection: Binding(
                            get: { StackGrid.chosenStart(step: equipment.increment, start: equipment.stackStart ?? 0,
                                                         smallest: Units.stepChoices().first ?? 0) },
                            set: { equipment.stackStart = $0 > 0 ? $0 : nil })) {
                            ForEach(StackGrid.startChoices(step: equipment.increment, smallest: Units.stepChoices().first ?? 0), id: \.self) { start in
                                Text(StackGrid.preview(step: equipment.increment, start: start, format: Fmt.weight)).tag(start)
                            }
                        }
                        .accessibilityIdentifier("stackStartPicker")
                    } footer: {
                        Text("Some stacks are marked 2.5, 7.5, 12.5 and so on. Pick the numbers on this one so + and − and the suggestions land on real plates.")
                    }
                }
                if equipment.typeID == "smith" {
                    Section {
                        Picker("Bar weighs", selection: Binding(get: { equipment.smithBar },
                                                               set: { equipment.barWeight = $0 })) {
                            ForEach(Plates.smithBarChoices, id: \.self) { choice in
                                Text(choice == 0 ? "Counterbalanced (0)" : Fmt.lb(choice)).tag(choice)
                            }
                        }
                        .accessibilityIdentifier("smithBarPicker")
                    } footer: {
                        Text("Used to work out the plates for each side. Smith bars differ from gym to gym; the weight is often on a sticker on the machine.")
                    }
                }
                Section {
                    TextField(equipment.type?.settingsExample ?? "Seat 4, back pad 2", text: $equipment.notes, axis: .vertical)
                        .accessibilityIdentifier("equipmentNotes")
                } header: {
                    Text("Your settings")
                } footer: {
                    Text("Shown on the workout screen whenever you use this at this gym.")
                }
                Section {
                    Button("Remove from this gym", role: .destructive) {
                        let store = context
                        let removed = equipment
                        dismiss()
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                            removed.disabledAt = Date()
                            store.saveOrReport()
                        }
                    }
                }
            }
            .navigationTitle(equipment.type?.name ?? "Equipment")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        equipment.confirmed = true
                        context.saveOrReport()
                        dismiss()
                    }
                }
            }
        }
    }
}

/// Shared by gym setup, equipment management and the in-workout picker.
private struct EquipmentFilterBar: View {
    @Binding var group: MuscleGroup?
    @Binding var query: String
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Equipment or exercise", text: $query)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .accessibilityIdentifier("equipmentSearch")
                if !query.isEmpty {
                    Button { query = "" } label: { Image(systemName: "xmark.circle.fill").frame(width: 44, height: 44) }
                        .buttonStyle(.plain).accessibilityLabel("Clear equipment search")
                }
            }
            .padding(.horizontal, 12)
            .frame(minHeight: 46)
            .background(Theme.surface2, in: RoundedRectangle(cornerRadius: 13))
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 5), count: size > .large ? 2 : 4), spacing: 6) {
                chip(nil)
                ForEach(MuscleGroup.allCases, id: \.self) { chip($0) }
            }
        }
    }

    private func chip(_ value: MuscleGroup?) -> some View {
        let selected = group == value
        return Button { group = value } label: {
            Text(value?.title ?? "All")
                .scaledFont(14, weight: .semibold)
                .lineLimit(size.isAccessibilitySize ? 2 : 1)
                .minimumScaleFactor(0.8)
                .foregroundStyle(selected ? Theme.onVolt : Theme.text)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(selected ? Theme.volt : Theme.surface2, in: RoundedRectangle(cornerRadius: 12))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("equipmentGroup-\(value?.rawValue ?? "all")")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// Tick what this gym has, from inside a workout. Swap and Add use the new list right away.
struct GymEquipmentSheet: View {
    let gym: Gym
    var onUse: ((ExerciseDef) -> Void)? = nil
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @State private var newMachine = false
    @State private var created: EquipmentType?
    @State private var picking: EquipmentType?
    @State private var group: MuscleGroup?
    @State private var onlyHere = false
    @State private var query = ""

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    EquipmentFilterBar(group: $group, query: $query)
                    Toggle("Only at this gym", isOn: $onlyHere)
                        .tint(Theme.volt)
                        .accessibilityIdentifier("equipmentOnlyHere")
                } footer: {
                    if onUse != nil { Text("Tap a name to use it now. Switches update your gym.") }
                }
                let types = EquipmentDirectory.matching(query, group: group, gym: gym.info, onlyHere: onlyHere)
                Section {
                    if types.isEmpty {
                        Text(onlyHere ? "No matches here. Turn off Only at this gym to see more." : "No matches. Try another name or muscle group.")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(types) { type in equipmentRow(type) }
                    if types.isEmpty {
                        Button("Add a machine that is not listed") { newMachine = true }
                    }
                } header: {
                    Text("\(group?.title ?? "All equipment") · \(types.count)")
                } footer: {
                    Text("Turning equipment off keeps its settings and history.")
                }
            }
            .scrollDismissesKeyboard(.immediately)
            .navigationTitle("\(gym.name) equipment")
            .navigationBarTitleDisplayMode(.inline)
            .sheet(isPresented: $newMachine, onDismiss: {
                picking = created
                created = nil
            }) {
                NewMachineSheet(gym: gym) { if onUse != nil { created = $0 } }
            }
            .sheet(item: $picking) { type in
                let choices = exercises(for: type)
                if choices.isEmpty {
                    CreateExerciseSheet(gym: gym, machine: type, onCreate: use)
                } else {
                    NavigationStack {
                        List(choices) { exercise in
                            Button(exercise.name) { use(exercise) }
                                .accessibilityIdentifier("use-\(exercise.id)")
                        }
                        .navigationTitle(type.name)
                        .navigationBarTitleDisplayMode(.inline)
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { picking = nil } }
                        }
                    }
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { newMachine = true } label: { Image(systemName: "plus") }
                        .accessibilityLabel("Add a machine that is not listed")
                        .accessibilityIdentifier("newMachine")
                }
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
    }

    private func exercises(for type: EquipmentType) -> [ExerciseDef] {
        let options = EquipmentDirectory.exercises(on: type, gym: gym.info)
        return options.filter { group == nil || $0.muscle.group == group }
    }

    @ViewBuilder
    private func equipmentRow(_ type: EquipmentType) -> some View {
        let enabled = Binding(get: { gym.items.contains { $0.info.matches(type.id) } },
                              set: { Store.setHas(type, $0, gym: gym, context: context) })
        let label = VStack(alignment: .leading, spacing: 2) {
            Text(type.name)
            Text(type.loading).font(.footnote).foregroundStyle(.secondary)
        }
        if onUse != nil {
            HStack(spacing: 12) {
                Button {
                    let choices = exercises(for: type)
                    if choices.count == 1, let exercise = choices.first { use(exercise) }
                    else { picking = type }
                } label: {
                    HStack {
                        label.multilineTextAlignment(.leading)
                        Spacer(minLength: 0)
                        Text(enabled.wrappedValue ? "Use" : "Add")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Theme.volt)
                            .fixedSize()
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Use \(type.name) in this workout")
                .accessibilityIdentifier("useEquipment-\(type.id)")
                Toggle("Available at \(gym.name): \(type.name)", isOn: enabled).labelsHidden().tint(Theme.volt)
            }
        } else {
            Toggle(isOn: enabled) { label }.tint(Theme.volt)
        }
    }

    private func use(_ exercise: ExerciseDef) {
        if !Planner.isAvailable(exercise, gym: gym.info) {
            Store.setHas(exercise.equipmentType, true, gym: gym, context: context)
        }
        picking = nil
        onUse?(exercise)
    }
}
