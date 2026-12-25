import SwiftUI

/// Log cardio, with an optional second button beside it. Where both do not fit on one line (larger text), they stack.
struct CardioActions<Beside: View>: View {
    @ViewBuilder var beside: Beside
    @EnvironmentObject private var health: HealthService
    @State private var showing = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if health.loadFailed {
                Text("Cardio could not load. Your original file is preserved. Reopen Next Up to retry.")
                    .foregroundStyle(Theme.amber)
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    logButton
                    beside
                }
                VStack(alignment: .leading, spacing: 8) {
                    logButton
                    beside
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .sheet(isPresented: $showing) { CardioSheet(timer: health.journal.timer) }
    }

    private var logButton: some View {
        Button { showing = true } label: {
            HStack(spacing: 8) {
                Image(systemName: health.journal.timer?.kind.symbol ?? "figure.run")
                if let timer = health.journal.timer {
                    Text(timer.end == nil ? "View timer" : "Finish cardio")
                    TimelineView(.periodic(from: .now, by: 1)) { tick in
                        Text(clock(timer.seconds(at: tick.date))).monospacedDigit()
                    }
                } else {
                    Text("Log cardio")
                }
            }
            .scaledFont(15, weight: .bold)
            .foregroundStyle(Theme.blue)
            .padding(.horizontal, 16).frame(minHeight: 44)
            .background(Theme.blueDim, in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain).disabled(health.loadFailed).accessibilityIdentifier("logCardio")
    }
}

private func clock(_ seconds: Int) -> String {
    String(format: "%d:%02d", seconds / 60, seconds % 60)
}

private struct CardioSheet: View {
    @EnvironmentObject private var health: HealthService
    @Environment(\.dismiss) private var dismiss
    @State private var kind: CardioKind
    @State private var manual = false
    @State private var minutes = ""
    @State private var distance = ""
    @State private var calories = ""
    @State private var kilometers = Units.isKg
    @State private var end = Date()
    @State private var share = false
    @State private var saving = false
    @State private var discard = false
    @State private var message: String?
    @State private var saved = false
    @FocusState private var typing: Bool

    init(timer: CardioTimer?) {
        _kind = State(initialValue: timer?.kind ?? .walk)
    }

    private var timer: CardioTimer? { health.journal.timer }
    private var item: CardioItem? {
        let seconds: Int
        if let timer, let stopped = timer.end {
            seconds = timer.seconds(at: stopped)
        } else if manual, let count = Int(minutes), (1...1440).contains(count) {
            seconds = count * 60
        } else { return nil }
        return .entry(kind: kind, end: timer?.end ?? end, seconds: seconds, distance: distance,
                      kilometers: kilometers, calories: calories)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if timer == nil {
                        Picker("Recording", selection: $manual) {
                            Text("Timer").tag(false)
                            Text("Completed").tag(true)
                        }.pickerStyle(.segmented)
                    }
                    if timer == nil || timer?.end != nil {
                        Picker("Activity", selection: $kind) {
                            ForEach(CardioKind.allCases, id: \.self) { activity in
                                Label(activity.title, systemImage: activity.symbol).tag(activity)
                            }
                        }.pickerStyle(.menu).accessibilityIdentifier("cardioActivity")
                        .frame(maxWidth: .infinity, minHeight: 48).background(Theme.surface, in: Capsule())
                    }
                    if let timer {
                        TimelineView(.periodic(from: .now, by: 1)) { tick in
                            let elapsed = timer.seconds(at: tick.date)
                            VStack(spacing: 14) {
                                if timer.end == nil { Label(timer.kind.title, systemImage: timer.kind.symbol).foregroundStyle(Theme.blue) }
                                Text(clock(elapsed)).monospacedDigit().scaledFont(54, weight: .heavy, design: .rounded)
                                    .lineLimit(1).minimumScaleFactor(0.55)
                                if timer.end == nil {
                                    Button("Stop timer") { update { $0?.end = Date() } }
                                        .buttonStyle(PrimaryButtonStyle()).disabled(elapsed < 1)
                                } else if elapsed > 86400 {
                                    Text("This timer ran over 24 hours. Discard it and log the completed activity.")
                                }
                            }.frame(maxWidth: .infinity)
                        }
                    }
                    if manual || timer?.end != nil {
                        fields
                    } else if timer == nil {
                        Button { update { $0 = CardioTimer(kind: kind, start: Date()) } } label: {
                            Label("Start cardio", systemImage: "play.fill")
                        }.buttonStyle(PrimaryButtonStyle()).accessibilityIdentifier("startCardio")
                        Text("The timer keeps running when you lock your phone. Add distance and calories when you finish.")
                            .foregroundStyle(Theme.muted)
                    }
                    if timer != nil {
                        Button("Discard timer", role: .destructive) { discard = true }
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                }.padding(20)
            }
            .scrollDismissesKeyboard(.interactively)
            .screen()
            .navigationTitle("Log cardio").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(timer == nil ? "Cancel" : "Close") { dismiss() }
                }
                ToolbarItemGroup(placement: .keyboard) { Spacer(); Button("Done") { typing = false } }
            }
            .disabled(saving)
            .interactiveDismissDisabled(saving)
            .confirmationDialog("Discard this timer?", isPresented: $discard, titleVisibility: .visible) {
                Button("Discard", role: .destructive) { update { $0 = nil } }
            }
            .alert(saved ? "Saved in Next Up" : "Check cardio", isPresented: Binding(
                get: { message != nil }, set: { if !$0 { message = nil } })) {
                Button("OK") { if saved { dismiss() } }
            } message: { Text(message ?? "") }
        }
    }

    private var fields: some View {
        VStack(alignment: .leading, spacing: 14) {
            if manual {
                DatePicker("Ended", selection: $end, in: ...Date())
                HStack {
                    TextField("Duration", text: $minutes).keyboardType(.numberPad)
                        .accessibilityIdentifier("cardioMinutes")
                    Text("min").foregroundStyle(Theme.muted)
                }
            }
            HStack {
                TextField("Distance (optional)", text: $distance).keyboardType(.decimalPad)
                    .accessibilityIdentifier("cardioDistance")
                Picker("Units", selection: $kilometers) {
                    Text("mi").tag(false)
                    Text("km").tag(true)
                }.pickerStyle(.segmented).frame(width: 106)
            }
            HStack {
                TextField("Active calories (optional)", text: $calories).keyboardType(.numberPad)
                    .accessibilityIdentifier("cardioCalories")
                Text("kcal").foregroundStyle(Theme.muted)
            }
            if health.connected && health.savingAllowed {
                Toggle("Also save to Apple Health", isOn: $share)
            }
            Text(share ? "Shares the workout and permitted metrics. Only share if you didn’t record it elsewhere." : "Saved in Next Up. Syncs when private iCloud is available.")
                .font(.footnote).foregroundStyle(Theme.muted)
            Button(saving ? "Saving…" : "Save cardio") { save() }
                .buttonStyle(PrimaryButtonStyle()).accessibilityIdentifier("saveCardio")
        }.textFieldStyle(.roundedBorder).focused($typing)
    }

    private func update(_ change: (inout CardioTimer?) -> Void) {
        var next = timer
        change(&next)
        do { try health.setTimer(next) }
        catch { message = "Couldn’t update cardio on this phone. Check storage and try again." }
    }

    private func save() {
        typing = false
        guard !saving, !saved else { return }
        guard let item else {
            message = "Use 1–1,440 whole minutes for completed workouts. Enter positive distance and whole calories, or leave them blank."
            return
        }
        guard !health.cardio.contains(where: { $0.matches(item) }) else {
            message = "A matching workout is already in cardio history. Check the activity, time and duration."
            return
        }
        do {
            try health.logCardio(item)
        } catch {
            message = "Couldn’t save cardio. Check storage and try again."
            return
        }
        saved = true
        guard share else { dismiss(); return }
        saving = true
        Task {
            if await health.shareCardio(item) { dismiss() }
            else { saving = false; message = "No new Apple Health workout was added. Check access or look for an existing workout." }
        }
    }
}

struct CardioHistoryButton: View {
    @EnvironmentObject private var health: HealthService
    @State private var shown = false
    @State private var removing: CardioItem?
    @State private var failed = false

    var body: some View {
        if let latest = health.cardio.first {
            Button { shown = true } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Cardio history").scaledFont(16, weight: .bold)
                        Text("\(latest.shortDescription) · \(latest.date.shortDay)")
                            .scaledFont(14).foregroundStyle(Theme.muted)
                    }
                    Spacer()
                    Image(systemName: "chevron.right").foregroundStyle(Theme.blue)
                }.card(padding: 14)
            }.buttonStyle(.plain).accessibilityIdentifier("cardioHistory")
            .sheet(isPresented: $shown) {
                NavigationStack {
                    List(health.cardio) { entry in
                        VStack(alignment: .leading, spacing: 6) {
                            Label(entry.shortDescription, systemImage: entry.kind.symbol).font(.headline)
                            Text(entry.date.formatted(date: .abbreviated, time: .shortened))
                            Text(entry.local ? "Next Up" : "Apple Health").foregroundStyle(Theme.muted)
                        }
                        .swipeActions {
                            if entry.local { Button("Delete", role: .destructive) { removing = entry } }
                        }
                    }
                    .navigationTitle("Cardio history")
                    .toolbar { Button("Done") { shown = false } }
                    .alert("Delete from Next Up?", isPresented: Binding(get: { removing != nil },
                        set: { if !$0 { removing = nil } }), presenting: removing) { entry in
                        Button("Delete", role: .destructive) {
                            do { try health.removeCardio(entry) }
                            catch { failed = true }
                        }
                        Button("Cancel", role: .cancel) {}
                    } message: { _ in Text("Deletion syncs to your other devices. Apple Health keeps its own copy if shared. It may appear again as imported cardio.") }
                    .alert("Couldn’t delete cardio", isPresented: $failed) { Button("OK") {} }
                }
            }
        }
    }
}

private extension CardioItem {
    var shortDescription: String {
        var parts = [kind.title, durationText]
        if let miles {
            let value = Units.isKg ? miles * 1.609344 : miles
            parts.append(value.formatted(.number.precision(.fractionLength(0...2))) + (Units.isKg ? " km" : " mi"))
        }
        if let calories { parts.append("\(calories) kcal") }
        return parts.joined(separator: " · ")
    }
}
