import SwiftUI
import SwiftData
import UserNotifications

@main
struct NextUpApp: App {
    /// Set when the saved workouts could not be opened at launch.
    static var databaseProblem: String?
    private let container: ModelContainer
    @StateObject private var health: HealthService
    @StateObject private var rest = RestTimer.shared

    init() {
        // "-demoData" fills the app with six weeks of sample history kept in memory only.
        // It is used for screenshots and UI tests and never touches real data.
        let demo = ProcessInfo.processInfo.arguments.contains("-demoData")
        let schema = Schema([Gym.self, Equipment.self, Workout.self, ExerciseEntry.self, SetEntry.self, ExercisePrefs.self,
                             CustomEquipment.self, CustomExercise.self, CardioRecord.self, SavedSettings.self])
        // iCloud sync when the app is signed with its iCloud container (your builds); otherwise on this iPhone only.
        // Same file either way, so turning sync on or off never loses anything.
        let synced = ModelConfiguration(schema: schema, isStoredInMemoryOnly: demo, cloudKitDatabase: demo ? .none : .automatic)
        let local = ModelConfiguration(schema: schema, isStoredInMemoryOnly: demo, cloudKitDatabase: .none)
        do {
            do {
                container = try ModelContainer(for: schema, configurations: [synced])
            } catch {
                container = try ModelContainer(for: schema, configurations: [local])
            }
        } catch {
            // Never crash on launch. The saved file is left exactly as it is (nothing is deleted),
            // the app opens with a temporary empty database, and a message explains what happened.
            NextUpApp.databaseProblem = "\(error)"
            let temporary = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
            do {
                container = try ModelContainer(for: schema, configurations: [temporary])
            } catch {
                fatalError("Could not open even a temporary workout database: \(error)")
            }
        }
        if Self.databaseProblem == nil {
            let skipSamples = demo && ProcessInfo.processInfo.arguments.contains("-setupPreview")
            if !demo { SettingsSync.noteFirstLaunch(container.mainContext) }
            Store.seedIfNeeded(container.mainContext, demo: demo && !skipSamples)
            // Only here, before any screen can be showing that gym.
            if !demo { Store.removeExtraStarterGym(container.mainContext) }
        }
        if !demo && UserDefaults.standard.string(forKey: "lifterSex") != nil {
            UserDefaults.standard.set(StartingLoad.current.rawValue, forKey: StartingLoad.key)
            UserDefaults.standard.removeObject(forKey: "lifterSex")
        }
        // The Lock Screen card stays while a workout is in progress (even if the app was closed), else it is cleared.
        let open = try? ModelContext(container).fetch(FetchDescriptor<Workout>(predicate: #Predicate { $0.endedAt == nil })).first
        RestTimer.shared.resume(workoutTitle: open?.title, started: open?.startedAt)
        // Your routine (the days and their exercises) is read before anything plans a workout.
        _ = RoutineStore.shared
        // Exercises and machines you made yourself join the built-in lists.
        Store.loadCustom(ModelContext(container))
        if !demo && Self.databaseProblem == nil { Store.applyRecordRule(context: container.mainContext) }
        let health = HealthService(container: container, available: Self.databaseProblem == nil)
        _health = StateObject(wrappedValue: health)
        // Apple Watch: also runs when the Watch wakes the app in the background.
        // Not while on the temporary blank database: the Watch would take it as the truth and drop its workout.
        if NextUpApp.databaseProblem == nil {
            WatchLink.shared.activate(container: container, health: health)
        }
        // Coach nudges: notes when one is opened, and keeps notifications quiet while the app is open.
        UNUserNotificationCenter.current().delegate = CoachNotifications.shared
        // A countdown started, lengthened or skipped on the phone shows on the Watch too.
        RestTimer.shared.onChange = { WatchLink.shared.push() }
    }

    @ViewBuilder private var appScreen: some View {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-demoData") &&
           ProcessInfo.processInfo.arguments.contains("-recoveryTests") {
            RecoveryChecks()
        } else {
            RootView()
        }
        #else
        RootView()
        #endif
    }

    var body: some Scene {
        WindowGroup {
            if Self.databaseProblem != nil {
                ContentUnavailableView("Workout history unavailable", systemImage: "externaldrive.badge.exclamationmark",
                    description: Text("Logging is paused to protect your saved workouts. Check free space and reopen Next Up. If this continues, contact support before deleting the app."))
                    .preferredColorScheme(.dark)
            } else {
                appScreen
                    .modifier(SaveWarning())
                    .environmentObject(health)
                    .environmentObject(rest)
                    .preferredColorScheme(.dark)
                    .tint(Theme.volt)
            }
        }
        .modelContainer(container)
    }
}

struct RootView: View {
    @Environment(\.scenePhase) private var scenePhase
    @EnvironmentObject private var health: HealthService
    @Query(sort: \Workout.startedAt, order: .reverse) private var workouts: [Workout]
    @Query private var cardioRows: [CardioRecord]
    // These can arrive from iCloud at any time.
    @Query private var customExercises: [CustomExercise]
    @Query private var customMachines: [CustomEquipment]
    @Query private var savedSettings: [SavedSettings]
    /// Read by the body, so the screens draw again once new custom exercises are in the catalog.
    @State private var catalogVersion = 0
    @AppStorage(SettingsSync.replacedKey) private var replacedSettings: Data?
    @Environment(\.modelContext) private var context
    @State private var session: Workout?
    @State private var didResume = false
    @State private var tab = 0
    @AppStorage(WelcomeView.seenKey) private var sawWelcome = false
    @State private var previewWelcome = ProcessInfo.processInfo.arguments.contains("-setupPreview")
    private var showWelcome: Binding<Bool> {
        Binding(get: {
            let demo = ProcessInfo.processInfo.arguments.contains("-demoData")
            return workouts.isEmpty && (demo ? previewWelcome : !sawWelcome)
        }, set: { shown in
            guard !shown else { return }
            if previewWelcome { previewWelcome = false } else { sawWelcome = true }
        })
    }

    var body: some View {
        let _ = catalogVersion
        TabView(selection: $tab) {
            TodayView(onStart: { session = $0 })
                .tabItem { Label("Today", systemImage: "dumbbell.fill") }
                .tag(0)
            ProgressScreen(catalogVersion: catalogVersion)
                .tabItem { Label("Progress", systemImage: "chart.line.uptrend.xyaxis") }
                .tag(1)
            GymsView(catalogVersion: catalogVersion)
                .tabItem { Label("Gyms", systemImage: "mappin.and.ellipse") }
                .tag(2)
        }
        // A tapped coach nudge is shown in full on Today.
        .onReceive(CoachNotifications.shared.$opened) { card in if card != nil { tab = 0 } }
        .fullScreenCover(item: $session) { workout in
            WorkoutFlowView(workout: workout) { session = nil }.modifier(SaveWarning())
        }
        .onAppear {
            // Pick an unfinished workout back up if the app was closed mid-session.
            guard !didResume else { return }
            didResume = true
            session = workouts.first { $0.endedAt == nil }
        }
        .onChange(of: workouts.first { $0.endedAt == nil }?.id) { _, id in
            // A finished workout reopened from the calendar: bring up its workout screen.
            if session == nil, let id { session = workouts.first { $0.id == id } }
        }
        .sheet(isPresented: showWelcome) { WelcomeView { showWelcome.wrappedValue = false } }
        .onReceive(WatchLink.shared.$closeWorkoutID) { id in
            // The Watch discarded the workout on screen: close it before it is deleted.
            if let id, session?.id == id { session = nil }
        }
        .onChange(of: watchSignature, initial: true) { _, _ in WatchLink.shared.push() }
        .onChange(of: customSignature) { _, _ in
            Store.loadCustom(context)
            catalogVersion += 1
        }
        .onChange(of: savedSettings.map(\.updatedAt), initial: true) { _, _ in SettingsSync.run(context) }
        .onReceive(SettingsSync.localChanges) { _ in SettingsSync.run(context) }
        .alert("Use your other iPhone's settings?", isPresented: Binding(
            get: { replacedSettings != nil && session == nil }, set: { _ in })) {
            Button("Use them here too") { SettingsSync.forgetReplaced(context) }
            Button("Keep this iPhone's") { SettingsSync.bringBackReplaced(context) }
        } message: {
            Text("Your iPhones now share one routine and training settings. They were different on this one. Your choice applies to both.")
        }
        // A workout started or finished, or new cardio from Apple Health: work out the coach nudges again.
        .onChange(of: coachSignature) { _, _ in refreshCoach() }
        .onChange(of: cardioRows.compactMap(\.item), initial: true) { _, rows in
            health.receiveCardio(rows)
        }
        .task { await health.refresh() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                Task { await health.refresh() }
                WatchLink.shared.push()
                SettingsSync.run(context)
                Usage.opened()
            }
            if phase == .active || phase == .background { refreshCoach() }
        }
    }

    private var customSignature: [String] {
        customExercises.map { "\($0.id)\($0.name)\($0.muscleRaw)\($0.equipmentID)\($0.repLow)\($0.repHigh)\($0.compound)\($0.retired)" }
            + customMachines.map { "\($0.id)\($0.name)\($0.increment)\($0.retired)" }
    }

    private var coachSignature: String {
        "\(workouts.count)-\(workouts.first?.startedAt.timeIntervalSince1970 ?? 0)-\(workouts.first?.endedAt != nil)-\(health.cardio.count)"
    }

    private func refreshCoach() {
        CoachNotifications.shared.refresh(workouts: workouts, cardioDates: health.cardio.map(\.date))
    }

    /// Changes whenever something the Watch shows has changed.
    private var watchSignature: String {
        guard let latest = workouts.first else { return "none" }
        let sets = latest.allEntries.flatMap(\.allSets)
        let weights = sets.reduce(0) { $0 + $1.weight + Double($1.reps) }
        return "\(workouts.count)-\(latest.id)-\(latest.endedAt?.timeIntervalSince1970 ?? 0)-\(latest.allEntries.count)"
            + "-\(sets.count)-\(latest.completedSets.count)-\(weights)-\(RestSetting.current)"
    }
}
