import SwiftUI
import SwiftData

/// Each gym with its own equipment. Machines keep separate history per gym; free weights share one.
struct GymsView: View {
    /// Changes when custom exercises arrive from iCloud, so their names are drawn again.
    private let catalogVersion: Int

    init(catalogVersion: Int) { self.catalogVersion = catalogVersion }

    /// Redraws every weight when pounds or kilograms is changed in Settings.
    @AppStorage(Units.key) private var weightUnit = WeightUnit.lb.rawValue
    @Environment(\.modelContext) private var context
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Query(sort: \Gym.createdAt) private var gyms: [Gym]
    @Query private var workouts: [Workout]
    @AppStorage("currentGymID") private var currentGymID = ""

    @State private var selectedID: UUID?
    @State private var showAddGym = false
    @State private var editing: Equipment?
    @State private var renaming = false
    @State private var nameDraft = ""
    @State private var confirmDelete = false
    @State private var editingList: Gym?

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
                            Button(item.name) { selectedID = item.id }
                            .accessibilityIdentifier("gymChip-\(item.name)")
                                .buttonStyle(ChipButtonStyle(fill: item.id == gym?.id ? Theme.volt : Theme.surface,
                                                             foreground: item.id == gym?.id ? Theme.onVolt : Theme.text))
                        }
                    }
                }

                if let gym {
                    gymCard(gym)
                    browseRow(gym)
                    let known = gym.items.filter { isKnown($0, in: gym, counts: counts) }
                        .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
                    let shared = known.filter { $0.type?.category != .machine }
                    let machines = known.filter { $0.type?.category == .machine }
                    if known.isEmpty {
                        Text("Nothing to set up. Pick any machine during a workout and it shows up here, with its settings and history.")
                            .scaledFont(15)
                            .foregroundStyle(Theme.muted)
                            .fixedSize(horizontal: false, vertical: true)
                            .card()
                    }
                    if !machines.isEmpty {
                        section("Machines you've used here", machines, counts: counts)
                    }
                    if !shared.isEmpty {
                        section("Free weights and body weight", shared, counts: counts)
                    }
                    if !known.isEmpty {
                        Text("Tap one to change its weight steps or your settings, like the seat height.")
                            .scaledFont(13)
                            .foregroundStyle(Theme.muted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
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
        .sheet(item: $editingList) { item in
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

    /// The full list, with search and muscle groups. One quiet row, so the machines you use stay in view.
    private func browseRow(_ gym: Gym) -> some View {
        Button { editingList = gym } label: {
            HStack(spacing: 12) {
                // The largest text needs the room, so "equipment" stays in one piece.
                if !dynamicTypeSize.isAccessibilitySize {
                    Image(systemName: "magnifyingglass")
                        .scaledFont(15, weight: .bold)
                        .foregroundStyle(Theme.volt)
                        .accessibilityHidden(true)
                }
                Text("Browse all equipment")
                    .scaledFont(16, weight: .semibold)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .scaledFont(12, weight: .heavy)
                    .foregroundStyle(Theme.faint)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .frame(minHeight: 52)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("Search or pick a muscle group to see everything this gym could have")
        .accessibilityIdentifier("editEquipment")
    }

    private func gymCard(_ gym: Gym) -> some View {
        let isCurrent = gym.id == currentGym?.id
        let large = dynamicTypeSize.isAccessibilitySize
        // At the largest text the badge and menu go under the name, so no word splits.
        let layout = large ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 12))
        return layout {
            VStack(alignment: .leading, spacing: 3) {
                Text(gym.name).scaledFont(17, weight: .bold)
                Text(isCurrent ? "You are training here" : "Not your current gym")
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
                                AmountText("\(item.type?.loading ?? "Equipment") · \(Fmt.lb(item.increment)) steps\(item.stackOffset > 0 ? " from \(Fmt.weight(item.stackOffset))" : "")")
                                    .scaledFont(13)
                                    .foregroundStyle(Theme.muted)
                                if !item.notes.isEmpty {
                                    Text(item.notes).scaledFont(13).foregroundStyle(Theme.text).lineLimit(2)
                                }
                                if count > 0, dynamicTypeSize.isAccessibilitySize { sessions }
                            }
                            Spacer(minLength: 8)
                            if count > 0, !dynamicTypeSize.isAccessibilitySize { sessions }
                            Image(systemName: "chevron.right")
                                .scaledFont(12, weight: .heavy)
                                .foregroundStyle(Theme.faint)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        .frame(minHeight: 60)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("station-\(item.typeID)")
                }
            }
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        }
    }

    /// Worth listing: you have logged on it, saved something about it, or added it yourself.
    /// The rest of a gym's equipment is only assumed, so it stays out of the way under Browse all equipment.
    private func isKnown(_ item: Equipment, in gym: Gym, counts: [UUID: Int]) -> Bool {
        (counts[item.id] ?? 0) > 0 || !item.notes.isEmpty || isAdjusted(item) || item.stackStart != nil || item.barWeight != nil
            || item.typeID.hasPrefix(CustomEquipment.prefix)
            // A second one of the same machine is always added by hand.
            || gym.items.filter { $0.typeID == item.typeID }.count > 1
    }

    /// Renamed, or with weight steps of its own.
    private func isAdjusted(_ item: Equipment) -> Bool {
        guard let type = item.type else { return true }
        return item.name != type.name || abs(item.increment - type.step) > 0.01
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
                if equipment.type?.category == .machine {
                    Section {
                        Button("This gym has another one") { addAnother() }
                            .accessibilityIdentifier("addAnother")
                    } footer: {
                        Text("For two of the same machine that feel different. Each keeps its own history.")
                    }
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

    private func addAnother() {
        guard let gym = equipment.gym, let type = equipment.type else { return }
        let have = gym.items.filter { $0.typeID == equipment.typeID }.count
        let item = Equipment(typeID: equipment.typeID, name: "\(type.name) \(have + 1)", increment: equipment.increment)
        context.insert(item)
        item.gym = gym
        // So it is listed on the Gyms tab before its first set.
        item.confirmed = true
        context.saveOrReport()
        dismiss()
    }
}

/// Shared by Browse all equipment and the in-workout picker.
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

/// The whole catalog. During a workout a row uses that machine; from the Gyms tab it says whether the gym has it.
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
    @State private var query = ""

    var body: some View {
        NavigationStack {
            let matches = EquipmentDirectory.matching(query, group: group, gym: gym.info)
            let recentIDs = EquipmentDirectory.recentTypes(latest, group: group)
            let sections = EquipmentDirectory.sections(matches, recentIDs: recentIDs, query: query)
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if onUse == nil {
                        Text("Ticked equipment is used for suggestions here. You don't have to keep this up to date: it's mostly for a home gym. Settings and history are kept either way.")
                            .scaledFont(14)
                            .foregroundStyle(Theme.muted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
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

    private func equipmentRow(_ type: EquipmentType) -> some View {
        let working = onUse != nil
        // Only Browse all equipment needs it. Avoid looking up every station on each search keystroke.
        let has = !working && saved(type)
        return Button {
            if working {
                let choices = exercises(for: type)
                if choices.count == 1, let exercise = choices.first { use(exercise) }
                else { picking = type }
            } else {
                Store.setHas(type, !has, gym: gym, context: context)
                Haptics.tap()
            }
        } label: {
            HStack(spacing: 12) {
                StationIcon(type: type)
                VStack(alignment: .leading, spacing: 4) {
                    Text(type.name).scaledFont(16, weight: .semibold)
                    Text(type.loading).scaledFont(13).foregroundStyle(Theme.muted)
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                if working {
                    Image(systemName: "chevron.right").font(.footnote.bold()).foregroundStyle(Theme.muted)
                } else {
                    Image(systemName: has ? "checkmark.circle.fill" : "circle")
                        .scaledFont(22).foregroundStyle(has ? Theme.volt : Theme.faint)
                }
            }
            .padding(.vertical, 13)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(working ? "Use \(type.name) in this workout" : "\(type.name), \(has ? "at this gym" : "not at this gym")")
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
