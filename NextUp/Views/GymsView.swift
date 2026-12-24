import SwiftUI
import SwiftData

/// Each gym with its own equipment. Machines keep separate history per gym; free weights share one.
struct GymsView: View {
    /// Redraws every weight when pounds or kilograms is changed in Settings.
    @AppStorage(Units.key) private var weightUnit = WeightUnit.lb.rawValue
    @Environment(\.modelContext) private var context
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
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
    @State private var browsingGym: Gym?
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
                        .scaledTitle(34)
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
                                if item.id == gym?.id { browsingGym = item } else { selectedID = item.id }
                            }
                            .accessibilityIdentifier("gymChip-\(item.name)")
                                .buttonStyle(ChipButtonStyle(fill: item.id == gym?.id ? Theme.volt : Theme.surface,
                                                             foreground: item.id == gym?.id ? Theme.onVolt : Theme.text))
                        }
                    }
                }

                if let gym {
                    gymCard(gym)
                    Button { browsingGym = gym } label: {
                        Label("Browse all equipment", systemImage: "magnifyingglass")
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
                    Text("Tap a station to edit settings. In Browse all equipment, mark a machine unavailable to leave it out of suggestions. Your history stays intact.")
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
            AddGymSheet { name in
                let gym = Store.makeGym(name: name, typeIDs: EquipmentCatalog.commonIDs, context: context)
                for item in gym.items { item.confirmed = false }
                context.saveOrReport()
                selectedID = gym.id
            }
        }
        .sheet(isPresented: $showAddEquipment) {
            if let gym { AddEquipmentSheet(gym: gym) }
        }
        .sheet(item: $browsingGym) { item in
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
        let large = dynamicTypeSize.isAccessibilitySize
        // At the largest text the badge and menu go under the name, so no word splits.
        let layout = large ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 12))
        return layout {
            VStack(alignment: .leading, spacing: 3) {
                Text(gym.name).scaledFont(17, weight: .bold)
                Text("\(isCurrent ? "You are training here" : "Not your current gym") · \(gym.items.count) pieces of equipment")
                    .scaledFont(13)
                    .foregroundStyle(Theme.muted)
            }
            if !large { Spacer(minLength: 0) }
            HStack(spacing: 12) {
                if isCurrent {
                    Text("CURRENT")
                        .scaledFont(12, weight: .heavy)
                        .fixedSize()
                        .foregroundStyle(Theme.volt)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(Theme.voltDim, in: RoundedRectangle(cornerRadius: 8))
                } else {
                    Button("Train here") { currentGymID = gym.id.uuidString }
                        .buttonStyle(ChipButtonStyle(fill: Theme.volt, foreground: Theme.onVolt))
                }
                if large { Spacer(minLength: 0) }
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
                        let count = counts[item.id] ?? 0
                        let sessions = Text("\(count) session\(count == 1 ? "" : "s")").scaledFont(13).foregroundStyle(Theme.muted)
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
                                if count > 0, dynamicTypeSize.isAccessibilitySize { sessions }
                            }
                            Spacer(minLength: 8)
                            if count > 0, !dynamicTypeSize.isAccessibilitySize { sessions }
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
    let onSave: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Gym name", text: $name)
                } footer: {
                    Text("Search any machine when you train. Next Up remembers what you use here.")
                }
            }
            .navigationTitle("New gym")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        onSave(name.trimmingCharacters(in: .whitespaces))
                        dismiss()
                    }
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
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
                TextField("Find a machine or exercise", text: $query)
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
                .foregroundStyle(selected ? Theme.volt : Theme.text)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(selected ? Theme.voltDim : Theme.surface2, in: RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(selected ? Theme.volt.opacity(0.5) : .clear))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("equipmentGroup-\(value?.rawValue ?? "all")")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// Every gym can browse the catalog. During a workout the row is a single action.
struct GymEquipmentSheet: View {
    let gym: Gym
    var onUse: ((ExerciseDef) -> Void)? = nil
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @State private var newMachine = false
    @State private var created: EquipmentType?
    @State private var picking: EquipmentType?
    @State private var group: MuscleGroup?
    @State private var latest: [EquipmentDirectory.Usage: Date] = [:]
    @State private var managing: EquipmentType?
    @State private var query = ""

    var body: some View {
        NavigationStack {
            let matches = EquipmentDirectory.matching(query, group: group, gym: gym.info)
            let recentIDs = EquipmentDirectory.recentTypes(latest, group: group)
            let sections = EquipmentDirectory.sections(matches, recentIDs: recentIDs, query: query)
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    EquipmentFilterBar(group: $group, query: $query)
                    if matches.isEmpty {
                        ContentUnavailableView {
                            Label("No matching equipment", systemImage: "magnifyingglass")
                        } description: {
                            Text("Try another name or muscle group.")
                        } actions: {
                            Button("Show all equipment") { group = nil; query = "" }
                        }
                    } else {
                        rows(sections.recent, title: "Recent at \(gym.name)")
                        rows(sections.other, title: !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                             ? "Search results" : group?.title ?? (sections.recent.isEmpty ? "All equipment" : "More equipment"))
                    }
                    Button("Add a machine that is not listed") { newMachine = true }
                        .frame(maxWidth: .infinity, minHeight: 48)
                }
                .padding(16)
            }
            .screen()
            .onAppear { loadRecent() }
            .confirmationDialog(managing?.name ?? "Equipment", isPresented: Binding(
                get: { managing != nil }, set: { if !$0 { managing = nil } }
            ), titleVisibility: .visible, presenting: managing) { type in
                if saved(type) {
                    Button("Unavailable here") { Store.setHas(type, false, gym: gym, context: context) }
                } else {
                    Button("Save at this gym") { Store.setHas(type, true, gym: gym, context: context) }
                }
                Button("Cancel", role: .cancel) {}
            } message: { _ in
                Text("This affects suggestions at \(gym.name) only. Your machine settings and history are kept.")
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

    private func loadRecent() {
        // Use completed sets, including those from this workout. Browsing alone never promotes a station.
        var dates: [EquipmentDirectory.Usage: Date] = [:]
        var active: [UUID: String] = [:]
        for item in gym.items { active[item.id] = item.type?.catalogID ?? item.typeID }
        let gymID = gym.id
        let request = FetchDescriptor<Workout>(predicate: #Predicate { $0.gymID == gymID })
        // Recents are optional. A failed fetch must leave the complete catalog usable.
        for workout in (try? context.fetch(request)) ?? [] {
            for entry in workout.allEntries {
                guard let station = entry.equipmentID, let type = active[station],
                      let last = entry.allSets.compactMap(\.completedAt).max() else { continue }
                let key = EquipmentDirectory.Usage(typeID: type, group: entry.exercise?.muscle.group)
                dates[key] = max(dates[key] ?? .distantPast, last)
            }
        }
        latest = dates
    }

    private func saved(_ type: EquipmentType) -> Bool {
        gym.items.contains { $0.info.matches(type.id) }
    }

    @ViewBuilder
    private func rows(_ types: [EquipmentType], title: String) -> some View {
        if !types.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                CapsLabel(title).padding(.vertical, 6)
                ForEach(types) { type in
                    equipmentRow(type)
                    Divider().overlay(Theme.line)
                }
            }
        }
    }

    private func managementStatus(_ type: EquipmentType) -> String {
        let stations = gym.items.filter { ($0.type?.catalogID ?? $0.typeID) == type.id }
        if stations.isEmpty { return "Save for suggestions" }
        return stations.contains(where: \.confirmed) ? "Saved here" : "Suggested equipment"
    }

    private func equipmentRow(_ type: EquipmentType) -> some View {
        let working = onUse != nil
        // Only gym settings needs inventory status. Avoid looking up every station on each search keystroke.
        let status = working ? "" : managementStatus(type)
        return Button {
            if working {
                let choices = exercises(for: type)
                if choices.count == 1, let exercise = choices.first { use(exercise) }
                else { picking = type }
            } else {
                managing = type
            }
        } label: {
            HStack(spacing: 12) {
                StationIcon(type: type)
                VStack(alignment: .leading, spacing: 4) {
                    Text(type.name).scaledFont(16, weight: .semibold)
                    Text(type.loading).scaledFont(13).foregroundStyle(Theme.muted)
                    if !working {
                        Text(status).scaledFont(12, weight: .medium).foregroundStyle(Theme.muted)
                    }
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Image(systemName: working ? "chevron.right" : "ellipsis")
                    .font(.footnote.bold()).foregroundStyle(Theme.muted)
            }
            .padding(.vertical, 13)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(working ? "Use \(type.name) in this workout" : "\(type.name), \(status)")
        .accessibilityValue(type.loading)
        .accessibilityIdentifier(working ? "useEquipment-\(type.id)" : "manageEquipment-\(type.id)")
    }

    private func use(_ exercise: ExerciseDef) {
        if !Planner.isAvailable(exercise, gym: gym.info) {
            Store.setHas(exercise.equipmentType, true, gym: gym, context: context)
        }
        picking = nil
        onUse?(exercise)
    }
}

/// The seated stack and angled bench need to look different even when both match the search.
private struct StationIcon: View {
    let type: EquipmentType

    var body: some View {
        let extensionStation = type.id == "backExtension" || type.id == "backExtensionMachine"
        Group {
            if extensionStation {
                Path { p in
                    func line(_ points: [CGPoint]) { p.addLines(points) }
                    line([CGPoint(x: 2, y: 27), CGPoint(x: 30, y: 27)])
                    if type.id == "backExtensionMachine" {
                        p.addRect(CGRect(x: 21, y: 3, width: 7, height: 24))
                        for y in [9, 13, 17, 21] {
                            line([CGPoint(x: 24, y: y), CGPoint(x: 28, y: y)])
                        }
                        p.addRect(CGRect(x: 5, y: 17, width: 11, height: 3))
                        line([CGPoint(x: 11, y: 20), CGPoint(x: 11, y: 27)])
                        line([CGPoint(x: 17, y: 14), CGPoint(x: 15, y: 6), CGPoint(x: 18, y: 6), CGPoint(x: 20, y: 14)])
                    } else {
                        line([CGPoint(x: 6, y: 27), CGPoint(x: 21, y: 12)])
                        line([CGPoint(x: 15, y: 19), CGPoint(x: 24, y: 27)])
                        line([CGPoint(x: 17, y: 11), CGPoint(x: 24, y: 4), CGPoint(x: 27, y: 7),
                              CGPoint(x: 20, y: 14), CGPoint(x: 17, y: 11)])
                        line([CGPoint(x: 4, y: 16), CGPoint(x: 9, y: 21)])
                        line([CGPoint(x: 2, y: 18), CGPoint(x: 6, y: 14)])
                    }
                }
                .stroke(style: StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round))
                .frame(width: 32, height: 32)
            } else {
                Image(systemName: type.category == .bodyweight ? "figure.strengthtraining.functional" :
                        type.category == .machine ? "figure.strengthtraining.traditional" : "dumbbell")
                    .font(.system(size: 23))
            }
        }
        .frame(width: 48, height: 48)
        .foregroundStyle(extensionStation ? Theme.volt : Theme.text)
        .background(extensionStation ? Theme.voltDim : Theme.surface2, in: RoundedRectangle(cornerRadius: 14))
        .accessibilityHidden(true)
    }
}
