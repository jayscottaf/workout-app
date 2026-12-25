import SwiftUI
import SwiftData
import UIKit
import UniformTypeIdentifiers

extension Store {
    /// Every logged set of every workout, ready for `Export.csv`.
    static func exportSets(_ workouts: [Workout]) -> [ExportSet] {
        workouts.flatMap { workout in
            workout.sortedEntries.flatMap { entry in
                entry.completedSets.enumerated().map { offset, set in
                    let def = entry.exercise
                    return ExportSet(date: set.completedAt ?? workout.startedAt, workout: workout.title, gym: workout.gymName,
                                     exercise: entry.name, muscle: def?.muscle.title ?? "", compound: def?.compound ?? false,
                                     equipment: entry.equipmentName.isEmpty ? (def?.equipmentType.name ?? "") : entry.equipmentName,
                                     setNumber: offset + 1, weight: set.weight, reps: set.reps, pr: set.prKind, timed: entry.isTimed, assisted: def?.isAssisted == true)
                }
            }
        }
    }

    /// Writes the CSV to a temporary file and returns where it is.
    static func writeExport(_ workouts: [Workout], now: Date = Date()) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(Export.fileName(on: now))
        try Export.csv(exportSets(workouts)).write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    struct ImportResult {
        var source: Import.Source
        var workouts = 0
        var sets = 0
        var skipped = 0
        var newExercises: [String] = []
    }

    /// Saves workouts read from Strong or Hevy as finished workouts. Ones already here (same start
    /// time, within a minute) are skipped, so importing the same file twice adds nothing.
    /// Resolve stations in the selected gym. Stage everything in a separate context and save once.
    @MainActor
    static func importWorkouts(_ imported: [ImportedWorkout], source: Import.Source, gymID: UUID,
                               stations: [String: UUID], context destination: ModelContext) throws -> ImportResult {
        guard !destination.hasChanges else { throw WorkoutBackup.Problem.unsaved }
        let context = ModelContext(destination.container)
        context.autosaveEnabled = false
        var result = ImportResult(source: source)
        var existing = try context.fetch(FetchDescriptor<Workout>()).map(\.startedAt)
        guard let gym = try context.fetch(FetchDescriptor<Gym>()).first(where: { $0.id == gymID })
        else { throw WorkoutBackup.Problem.invalid }
        var matches: [String: ExerciseDef] = [:]

        func exercise(for name: String) -> ExerciseDef? {
            if let known = matches[name] { return known }
            let def: ExerciseDef?
            switch Import.match(name) {
            case .builtIn(let id):
                def = ExerciseCatalog.exercise(id)
            case .custom(let title, let muscle, let equipmentID):
                if let mine = ExerciseCatalog.custom.first(where: { $0.name.lowercased() == title.lowercased() }) {
                    def = mine
                } else {
                    let custom = CustomExercise(name: title, muscle: muscle, equipmentID: equipmentID,
                                                repLow: 8, repHigh: 12, compound: false)
                    context.insert(custom)
                    def = custom.def
                    result.newExercises.append(title)
                }
            }
            matches[name] = def
            return def
        }

        func machine(for def: ExerciseDef) throws -> Equipment? {
            guard def.equipmentType.category == .machine else { return nil }
            let options = gym.sortedEquipment.filter { $0.info.matches(def.equipment) }
            if let selected = stations[def.equipment] {
                guard let item = options.first(where: { $0.id == selected }) else { throw WorkoutBackup.Problem.invalid }
                return item
            }
            guard options.count < 2 else { throw WorkoutBackup.Problem.invalid }
            if let have = options.first { return have }
            let item = Equipment(typeID: def.equipment, name: def.equipmentType.name, increment: def.equipmentType.step)
            context.insert(item)
            item.gym = gym
            return item
        }

        for item in imported {
            if existing.contains(where: { abs($0.timeIntervalSince(item.start)) < 60 }) { result.skipped += 1; continue }
            existing.append(item.start)
            let workout = Workout(day: nil, isQuick: false, gymID: gym.id, gymName: gym.name, startedAt: item.start)
            workout.dayTitle = item.title
            workout.endedAt = item.end
            context.insert(workout)
            let step = item.end.timeIntervalSince(item.start) / Double(max(1, item.exercises.reduce(0) { $0 + $1.sets.count }))
            var clock = item.start
            for (order, imported) in item.exercises.enumerated() {
                guard let def = exercise(for: imported.name) else { throw WorkoutBackup.Problem.invalid }
                let entry = ExerciseEntry(exerciseID: def.id, order: order)
                context.insert(entry)
                entry.workout = workout
                let equipment = try machine(for: def)
                entry.equipmentID = equipment?.id
                entry.equipmentName = equipment?.name ?? def.equipmentType.name
                entry.historyKey = HistoryKey.make(exerciseID: def.id, equipment: equipment?.info)
                entry.repLow = def.repLow
                entry.repHigh = def.repHigh
                entry.increment = equipment?.increment ?? def.equipmentType.step
                entry.stackStart = equipment?.stackStart
                entry.restSeconds = def.restSeconds
                entry.explanation = "Imported from \(source.rawValue)."
                for (index, done) in imported.sets.enumerated() {
                    let set = SetEntry(index: index, target: SetTarget(weight: done.weight, reps: done.reps, lastWeight: nil, lastReps: nil))
                    context.insert(set)
                    set.entry = entry
                    clock = clock.addingTimeInterval(step)
                    set.completedAt = min(clock, item.end)
                    result.sets += 1
                }
            }
            result.workouts += 1
        }
        recountRecords(context: context, save: false)
        try context.save()
        loadCustom(context)
        return result
    }
}

/// Icon and words side by side. A list's own style wraps the second line under the icon at larger text.
struct RowLabelStyle: LabelStyle {
    @ScaledMetric private var iconWidth: CGFloat = 28

    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 14) {
            configuration.icon.frame(width: iconWidth)
            configuration.title
        }
    }
}

/// Settings section: save or send your whole history as a spreadsheet file.
struct ExportSection: View {
    @EnvironmentObject private var health: HealthService
    @Environment(\.modelContext) private var context
    @Query(sort: \Workout.startedAt) private var workouts: [Workout]
    @State private var file: ExportFile?
    @State private var failed = false
    @State private var picking = false
    @State private var restoring = false
    @State private var preview: ImportFile?
    @State private var importMessage: String?
    @State private var backup: BackupFile?

    var body: some View {
        Section {
            Button {
                do { file = ExportFile(url: try Store.writeExport(workouts)) } catch { failed = true }
            } label: {
                Label("Export workouts (CSV)", systemImage: "square.and.arrow.up").labelStyle(RowLabelStyle())
            }
            .disabled(workouts.isEmpty)
            .accessibilityIdentifier("exportCSV")
            Button {
                restoring = false
                picking = true
            } label: {
                Label("Import from Strong or Hevy", systemImage: "square.and.arrow.down").labelStyle(RowLabelStyle())
            }
            .accessibilityIdentifier("importCSV")
            Button {
                do {
                    guard !health.loadFailed else {
                        importMessage = "Cardio could not be loaded. Reopen Next Up before saving a backup."
                        return
                    }
                    try context.save()
                    backup = BackupFile(data: try JSONEncoder().encode(WorkoutBackup(context: context)))
                } catch { importMessage = error.localizedDescription }
            } label: {
                Label("Save a backup", systemImage: "externaldrive").labelStyle(RowLabelStyle())
            }
            .accessibilityIdentifier("saveBackup")
            Button {
                restoring = true
                picking = true
            } label: {
                Label("Restore a backup", systemImage: "arrow.counterclockwise").labelStyle(RowLabelStyle())
            }
            .accessibilityIdentifier("restoreBackup")
        } header: {
            Text("Your data")
        } footer: {
            Text("CSV lists your logged sets. A backup includes lifting and completed Next Up cardio, gym names, machine notes, custom exercises, routine and training settings. Save it somewhere private. Full restore requires a fresh setup. You can also restore just missing cardio. Unfinished timers, Apple Health imports and permissions stay separate.\n\nLifting, Next Up cardio and gyms can sync through your private iCloud account when available. A backup is a separate copy you control.")
        }
        .fileExporter(isPresented: Binding(get: { backup != nil }, set: { if !$0 { backup = nil } }),
                      document: backup, contentType: .json, defaultFilename: "Next Up backup") { result in
            if case .failure(let error) = result { importMessage = error.localizedDescription }
        }
        .fileImporter(isPresented: $picking, allowedContentTypes: restoring ? [.json] : [.commaSeparatedText, .plainText, .text]) { result in
            guard case .success(let url) = result else {
                if case .failure(let error) = result { importMessage = error.localizedDescription }
                return
            }
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            do {
                let data = try Data(contentsOf: url, options: .mappedIfSafe)
                if restoring {
                    let copy = try JSONDecoder().decode(WorkoutBackup.self, from: data)
                    try copy.validate()
                    preview = ImportFile(contents: .backup(copy))
                } else if let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) {
                    preview = ImportFile(contents: .csv(text, try Import.inspect(text, unit: Units.current)))
                } else {
                    importMessage = "The file could not be read."
                }
            } catch Import.Problem.empty {
                importMessage = "No working sets with reps or supported timed holds were found."
            } catch Import.Problem.unknownFormat {
                importMessage = "Choose a CSV exported by Strong or Hevy."
            } catch { importMessage = error.localizedDescription }
        }
        .alert("Your data", isPresented: Binding(get: { importMessage != nil }, set: { if !$0 { importMessage = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(importMessage ?? "") }
        .sheet(item: $preview) { file in
            ImportPreview(file: file) { message in
                preview = nil
                importMessage = message
            }
        }
        .sheet(item: $file) { file in
            ShareSheet(items: [file.url]).ignoresSafeArea()
        }
        .alert("Could not make the file", isPresented: $failed) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Nothing was changed. Please try again.")
        }
    }
}

private struct BackupFile: FileDocument {
    static let readableContentTypes: [UTType] = [.json]
    var data: Data
    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws {
        guard let contents = configuration.file.regularFileContents else { throw WorkoutBackup.Problem.invalid }
        data = contents
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

private struct ImportFile: Identifiable {
    enum Contents { case backup(WorkoutBackup), csv(String, Import.Preview) }
    let id = UUID()
    let contents: Contents
}

private struct ImportPreview: View {
    let file: ImportFile
    let done: (String?) -> Void
    @Environment(\.modelContext) private var context
    @Query(sort: \Gym.createdAt) private var gyms: [Gym]
    @Query private var existing: [Workout]
    @State private var selected = UserDefaults.standard.string(forKey: "currentGymID") ?? ""
    @State private var stations: [String: UUID] = [:]
    @State private var unit: WeightUnit?
    @State private var problem: String?

    var body: some View {
        NavigationStack {
            Form {
                switch file.contents {
                case .backup(let copy):
                    Section("Backup from \(copy.created.formatted())") {
                        Text("\(copy.workouts.count) workouts · \(copy.setCount) sets")
                        if let cardio = copy.cardio {
                            Text("\(cardio.count) Next Up cardio sessions")
                        } else {
                            Text("Older backup · no cardio included")
                        }
                        Text("\(copy.gyms.count) gyms · \(copy.exercises.count) custom exercises")
                        Text("\(copy.days.count) routine days · \(copy.unit.symbol)")
                    }
                    if let cardio = copy.cardio, !cardio.isEmpty {
                        Section {
                            Button("Restore missing cardio only") {
                                do {
                                    let count = try copy.restoreCardio(into: context)
                                    done("Added \(count) cardio sessions. Skipped \(cardio.count - count) already saved.")
                                } catch { problem = error.localizedDescription }
                            }
                            Text("Keeps your lifting, gyms and settings. Matching sessions appear once. Nothing is written to Apple Health.")
                        }
                    }
                    Section {
                        Text("This restores your routine and training preferences. Existing workouts and customized gyms are protected. Let iCloud finish syncing before restoring.")
                        Button("Restore training data") {
                            do {
                                try copy.restore(into: context)
                                // A backup from an older version carries badges from its record rule.
                                Store.recountRecords(context: context)
                                done("Restored \(copy.workouts.count) workouts and \(copy.setCount) sets. Merged \(copy.cardio?.count ?? 0) cardio sessions.")
                            } catch { problem = error.localizedDescription }
                        }.disabled(!existing.isEmpty)
                        if !existing.isEmpty { Text("This iPhone already has workouts. Restore requires an empty history.") }
                    }
                case .csv(let text, let sample):
                    csv(text, sample: sample)
                }
            }
            .navigationTitle("Review import")
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { done(nil) } } }
            .alert("Could not import", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
                Button("OK", role: .cancel) {}
            } message: { Text(problem ?? "") }
        }
    }

    private func equipment(for name: String) -> String? {
        switch Import.match(name) {
        case .builtIn(let id): return ExerciseCatalog.exercise(id)?.equipment
        case .custom(let title, _, let type):
            return ExerciseCatalog.custom.first(where: { $0.name.lowercased() == title.lowercased() })?.equipment ?? type
        }
    }

    @ViewBuilder
    private func csv(_ text: String, sample: Import.Preview) -> some View {
        let moves = sample.workouts.flatMap(\.exercises)
        let names = Set(moves.map(\.name)).sorted()
        let machines = Set(names.compactMap(equipment(for:))).sorted().filter { EquipmentCatalog.type($0)?.category == .machine }
        let duplicates = sample.workouts.filter { workout in existing.contains { abs($0.startedAt.timeIntervalSince(workout.start)) < 60 } }
        Section(sample.source.rawValue) {
            Text("\(sample.workouts.count) workouts · \(moves.reduce(0) { $0 + $1.sets.count }) sets")
            Text("\(duplicates.count) workouts already here will be skipped.")
            if !sample.skipped.isEmpty {
                DisclosureGroup("\(sample.skipped.count) skipped rows") {
                    Text("Warmups, unsupported exercises or incomplete data at rows " + sample.skipped.map(String.init).joined(separator: ", "))
                }
            }
            if sample.needsUnit {
                Picker("Unlabeled weights", selection: $unit) {
                    Text("Choose unit").tag(WeightUnit?.none)
                    Text("Pounds").tag(Optional(WeightUnit.lb))
                    Text("Kilograms").tag(Optional(WeightUnit.kg))
                }
            } else { Text("Units from file") }
        }
        if let gym = gyms.first(where: { $0.id.uuidString == selected }) ?? gyms.first {
            Section("Equipment") {
                Picker("Gym", selection: Binding(get: { gym.id.uuidString }, set: { selected = $0; stations = [:] })) {
                    ForEach(gyms) { Text($0.name).tag($0.id.uuidString) }
                }
                ForEach(machines, id: \.self) { type in
                    let items = gym.sortedEquipment.filter { $0.info.matches(type) }
                    let label = EquipmentCatalog.type(type)?.name ?? type
                    if items.count > 1 {
                        Picker(label, selection: Binding(get: { stations[type] }, set: { stations[type] = $0 })) {
                            Text("Choose machine").tag(UUID?.none)
                            ForEach(items) { Text($0.name).tag(Optional($0.id)) }
                        }
                    } else { Text(items.first?.name ?? "Add \(label)") }
                }
            }
            Section("Exercise matches") {
                ForEach(names, id: \.self) { name in
                    switch Import.match(name) {
                    case .builtIn(let id): Text("\(name) → \(ExerciseCatalog.exercise(id)?.name ?? id)")
                    case .custom(let title, _, _): Text("\(name) → Custom · \(title)")
                    }
                }
            }
            Button("Import workouts") {
                do {
                    let parsed = try Import.inspect(text, unit: unit ?? Units.current)
                    let result = try Store.importWorkouts(parsed.workouts, source: parsed.source,
                                                          gymID: gym.id, stations: stations, context: context)
                    done("Added \(result.workouts) workouts and \(result.sets) sets. Skipped \(result.skipped) duplicates.")
                } catch { problem = error.localizedDescription }
            }
            .disabled((sample.needsUnit && unit == nil) || machines.contains { type in
                gym.items.filter { $0.info.matches(type) }.count > 1 && stations[type] == nil
            })
        }
    }
}

private struct ExportFile: Identifiable {
    let url: URL
    var id: URL { url }
}

/// The standard iOS share sheet (Save to Files, AirDrop, Mail, ...).
struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
