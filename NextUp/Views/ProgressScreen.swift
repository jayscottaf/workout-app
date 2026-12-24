import SwiftUI
import SwiftData
import Charts

private struct StrengthPoint: Identifiable {
    let id = UUID()
    /// Position in the series. The chart spaces sessions evenly, so several on one day stay readable.
    var index = 0
    let date: Date
    let value: Double
}

private struct LiftOption: Identifiable, Hashable {
    let id: String // history key
    let label: String
}

/// Records, estimated strength chart, weekly volume per muscle group, calendar and monthly recap.
struct ProgressScreen: View {
    /// Redraws every weight when pounds or kilograms is changed in Settings.
    @AppStorage(Units.key) private var weightUnit = WeightUnit.lb.rawValue
    /// Column widths for the weekly sets, growing with the text so names and numbers stay on one line.
    @ScaledMetric(relativeTo: .body) private var muscleWidth: CGFloat = 72
    @ScaledMetric(relativeTo: .body) private var setsWidth: CGFloat = 32
    @ScaledMetric(relativeTo: .body) private var missedWidth: CGFloat = 112
    /// Room one date needs under the strength chart, growing with the text.
    @ScaledMetric(relativeTo: .body) private var dateLabelWidth: CGFloat = 38
    @ScaledMetric(relativeTo: .body) private var dateLabelHeight: CGFloat = 16
    /// Empty space either side of the first and last session, in sessions.
    private static let chartMargin = 0.6
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @EnvironmentObject private var health: HealthService
    @Query(sort: \Workout.startedAt, order: .reverse) private var workouts: [Workout]
    @Query(sort: \Gym.createdAt) private var gyms: [Gym]
    @AppStorage("currentGymID") private var currentGymID = ""
    @State private var selectedKey: String?
    @State private var month = Date()
    @State private var opened: Workout?
    /// Set when a calendar day has more than one workout, to pick which to open.
    @State private var dayChoices: [Workout] = []

    var body: some View {
        let finished = Store.finished(workouts)
        let history = History(finished.map(\.record))

        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("Progress")
                    .scaledTitle(34)
                    .accessibilityAddTraits(.isHeader)
                    .padding(.bottom, 2)

                if finished.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("No lifting records yet").scaledFont(17, weight: .bold)
                        Text("Finish a lifting workout to see your strength trends.")
                            .scaledFont(14)
                            .foregroundStyle(Theme.muted)
                    }
                    .card()
                } else {
                    strengthCard(finished: finished, history: history)
                    volumeCard(history: history)
                    missedCard(history: history)
                    recordsCard(finished: finished)
                }
                if !health.cardio.isEmpty { CardioHistoryButton() }
                calendarCard(finished: finished)
                RecapCard(month: month)
                if let weight = health.bodyWeight {
                    let row = dynamicTypeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                                                                 : AnyLayout(HStackLayout())
                    row {
                        VStack(alignment: .leading, spacing: 2) {
                            CapsLabel("Body weight")
                            Text(Fmt.lb(weight)).scaledTitle(24)
                        }
                        if !dynamicTypeSize.isAccessibilitySize { Spacer() }
                        Text("from Apple Health\(health.bodyWeightDate.map { " · \($0.shortDay)" } ?? "")")
                            .scaledFont(13)
                            .foregroundStyle(Theme.muted)
                    }
                    .card()
                    .accessibilityElement(children: .combine)
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 24)
        }
        .screen()
        // A newly finished workout brings the chart back to the exercise you just did.
        .onChange(of: finished.first?.id) { selectedKey = nil }
        .confirmationDialog("Which workout?", isPresented: Binding(
            get: { !dayChoices.isEmpty }, set: { if !$0 { dayChoices = [] } }), titleVisibility: .visible) {
            ForEach(dayChoices) { workout in
                let sets = workout.completedSets.count
                Button("\(workout.title) · \(workout.startedAt.formatted(date: .omitted, time: .shortened)) · \(sets) \(sets == 1 ? "set" : "sets")") {
                    dayChoices = []
                    opened = workout
                }
            }
            Button("Cancel", role: .cancel) { dayChoices = [] }
        }
        .sheet(item: $opened) { workout in
            SummaryView(workout: workout, isFresh: false) { opened = nil }
        }
    }

    // MARK: strength

    /// Weighted exercises, the one you did last first.
    private func liftOptions(_ finished: [Workout]) -> [LiftOption] {
        var labels: [String: String] = [:]
        var sessions: [[LoggedLift]] = []
        for workout in finished {
            var lifts: [LoggedLift] = []
            for entry in workout.sortedEntries where !entry.completedSets.isEmpty && !entry.isBodyweight {
                lifts.append(LoggedLift(key: entry.historyKey, lastSet: entry.completedSets.compactMap(\.completedAt).max()))
                if labels[entry.historyKey] == nil {
                    let onMachine = entry.historyKey.contains("@") && !workout.gymName.isEmpty
                    let machine = gyms.first(where: { $0.id == workout.gymID })?.allEquipment.first(where: { $0.id == entry.equipmentID })
                    let station = machine?.name ?? entry.equipmentName
                    // A machine named after its exercise is not worth saying twice.
                    let machineName = station.localizedCaseInsensitiveCompare(entry.name) == .orderedSame ? "" : station
                    labels[entry.historyKey] = onMachine ? [entry.name, workout.gymName, machineName].filter { !$0.isEmpty }.joined(separator: " · ") : entry.name
                }
            }
            sessions.append(lifts)
        }
        return LoggedLift.latestFirst(sessions).map { LiftOption(id: $0, label: labels[$0] ?? $0) }
    }

    @ViewBuilder
    private func strengthCard(finished: [Workout], history: History) -> some View {
        let options = liftOptions(finished)
        if let chosen = options.first(where: { $0.id == selectedKey }) ?? options.first {
            let assisted = ExerciseCatalog.exercise(chosen.id.components(separatedBy: "@")[0])?.isAssisted == true
            let sessions = history.sessions(for: chosen.id)
            let reps = sessions.first?.sets.first?.reps ?? 0
            let series = assisted ? Stats.assistanceSeries(sessions, reps: reps) : Stats.strengthSeries(sessions)
            let points = series.enumerated().map { StrengthPoint(index: $0.offset, date: $0.element.date, value: $0.element.value) }
            VStack(alignment: .leading, spacing: 10) {
                // At the largest text the exercise goes under the label, so neither splits.
                let header = dynamicTypeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
                                                                : AnyLayout(HStackLayout(alignment: .top))
                header {
                    CapsLabel(assisted ? "Help at \(reps) reps" : "Estimated strength")
                    if !dynamicTypeSize.isAccessibilitySize { Spacer() }
                    Menu {
                        ForEach(options) { option in
                            Button(option.label) { selectedKey = option.id }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Text(chosen.label)
                                .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 3)
                                .multilineTextAlignment(dynamicTypeSize.isAccessibilitySize ? .leading : .trailing)
                            Image(systemName: "chevron.down")
                        }
                        .scaledFont(13, weight: .bold)
                        .foregroundStyle(Theme.volt)
                        .frame(minHeight: 44, alignment: .top)
                    }
                    .menuOrder(.fixed)
                    .accessibilityLabel("Exercise shown: \(chosen.label). Change exercise")
                }
                .padding(.bottom, dynamicTypeSize.isAccessibilitySize ? 0 : -18)

                if let latest = points.last, let first = points.first {
                    let figures = dynamicTypeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
                                                                     : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 8))
                    figures {
                        Text("\(Int(Units.shown(latest.value).rounded())) \(Units.symbol)").scaledTitle(28)
                        Text(changeText(first: first, latest: latest, count: points.count))
                            .scaledFont(14, weight: .bold)
                            .foregroundStyle((assisted ? latest.value <= first.value : latest.value >= first.value) ? Theme.volt : Theme.muted)
                    }
                }

                Chart(points) { point in
                    LineMark(x: .value("Session", point.index), y: .value(assisted ? "Assistance" : "Estimated max", Units.shown(point.value)))
                        .foregroundStyle(Theme.volt)
                        .interpolationMethod(.monotone)
                        .lineStyle(StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                    PointMark(x: .value("Session", point.index), y: .value(assisted ? "Assistance" : "Estimated max", Units.shown(point.value)))
                        .foregroundStyle(Theme.volt)
                        .symbolSize(28)
                }
                .chartYScale(domain: .automatic(includesZero: false))
                .chartXScale(domain: -Self.chartMargin...(Double(max(points.count - 1, 0)) + Self.chartMargin))
                // Drawn below instead: the chart's own labels drop the newest date or push it into the weights.
                .chartXAxis(.hidden)
                .chartYAxis {
                    AxisMarks(values: .automatic(desiredCount: 3)) { _ in
                        AxisGridLine().foregroundStyle(Theme.line)
                        AxisValueLabel().foregroundStyle(Theme.muted)
                    }
                }
                .chartBackground { proxy in
                    GeometryReader { geometry in
                        if let anchor = proxy.plotFrame { dateLabels(points, plot: geometry[anchor], proxy: proxy) }
                    }
                }
                .frame(height: 122)
                .padding(.bottom, max(16, dateLabelHeight) + 4)
                // Tap a point to open the workout it came from.
                .chartOverlay { proxy in
                    GeometryReader { geometry in
                        Rectangle().fill(Color.clear).contentShape(Rectangle())
                            .onTapGesture { location in
                                guard let plot = proxy.plotFrame,
                                      let value = proxy.value(atX: location.x - geometry[plot].origin.x, as: Double.self),
                                      !points.isEmpty else { return }
                                let index = min(max(Int(value.rounded()), 0), points.count - 1)
                                opened = finished.first { $0.startedAt == points[index].date }
                            }
                    }
                }
                .accessibilityLabel("Chart of \(assisted ? "assistance" : "estimated strength") for \(chosen.label) over \(points.count) sessions")
                .accessibilityIdentifier("strengthChart")

                Text(assisted ? "Least assistance for \(reps) reps each session. Less help means progress. Tap a point to see the workout." : "The most you could likely lift once, worked out from your sets. Tap a point to open that workout.")
                    .scaledFont(13)
                    .foregroundStyle(Theme.muted)
            }
            .card()
        }
    }

    private func changeText(first: StrengthPoint, latest: StrengthPoint, count: Int) -> String {
        guard count > 1 else { return "first session logged" }
        let change = Int(Units.shown(latest.value - first.value).rounded())
        let since = Calendar.current.isDate(first.date, inSameDayAs: latest.date)
            ? "your first session"
            : first.date.formatted(.dateTime.month(.abbreviated).day())
        if change > 0 { return "up \(change) \(Units.symbol) since \(since)" }
        if change < 0 { return "down \(-change) \(Units.symbol) since \(since)" }
        return "level since \(since)"
    }

    /// Grid lines and dates under the chart. At most one date per day, at that day's first session, as many as fit
    /// side by side at this text size. All stay under the plot, clear of the weights on the right.
    private func dateLabels(_ points: [StrengthPoint], plot: CGRect, proxy: ChartProxy) -> some View {
        let calendar = Calendar.current
        var firsts: [Int] = []
        var lastDay: Date?
        for point in points {
            let day = calendar.startOfDay(for: point.date)
            if day != lastDay { firsts.append(point.index); lastDay = day }
        }
        let width = max(38, dateLabelWidth), height = max(16, dateLabelHeight)
        func x(_ index: Int) -> CGFloat { proxy.position(forX: index) ?? 0 }
        func center(_ index: Int) -> CGFloat { ChartLabels.center(x(index), width: width, total: plot.width) }
        let shown = ChartLabels.spread(firsts, minimumGap: width + 10, place: { center($0) })
        return ZStack(alignment: .topLeading) {
            ForEach(shown, id: \.self) { index in
                Rectangle().fill(Theme.line)
                    .frame(width: 1, height: plot.height)
                    .position(x: plot.minX + x(index), y: plot.midY)
                Text(points[index].date.formatted(.dateTime.month(.abbreviated).day()))
                    .scaledFont(11)
                    .foregroundStyle(Theme.muted)
                    .lineLimit(1)
                    .fixedSize()
                    .position(x: plot.minX + center(index), y: plot.maxY + 4 + height / 2)
            }
        }
        .accessibilityHidden(true)
    }

    // MARK: volume

    private func volumeCard(history: History) -> some View {
        let sets = Stats.weeklySets(history.workouts, weekOf: Date())
        let groups = MuscleGroup.allCases.sorted { (sets[$0] ?? 0) > (sets[$1] ?? 0) }
        let top = max(sets.values.max() ?? 0, 1)
        return VStack(alignment: .leading, spacing: 10) {
            CapsLabel("Sets this week, by muscle group")
            Text("Helping muscles count half: a bench press set adds half a set to triceps and shoulders.")
                .scaledFont(12)
                .foregroundStyle(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
            VStack(spacing: 8) {
                ForEach(groups, id: \.self) { group in
                    let count = sets[group] ?? 0
                    let name = Text(group.title).scaledFont(13).lineLimit(1)
                    let number = Text(Self.setsNumber(count)).scaledFont(13).monospacedDigit().foregroundStyle(Theme.muted).lineLimit(1)
                    Group {
                        if dynamicTypeSize.isAccessibilitySize {
                            // The largest text leaves no room beside the bar, so it goes underneath.
                            VStack(spacing: 4) {
                                HStack { name; Spacer(minLength: 8); number }
                                volumeBar(count, top: top)
                            }
                        } else {
                            HStack(spacing: 8) {
                                name.frame(width: max(72, muscleWidth), alignment: .leading)
                                volumeBar(count, top: top)
                                number.frame(width: max(32, setsWidth), alignment: .trailing)
                            }
                        }
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(group.title): \(Self.setsNumber(count)) sets")
                }
            }
        }
        .card()
    }

    private func volumeBar(_ count: Double, top: Double) -> some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.line)
                Capsule().fill(Theme.volt)
                    .frame(width: count == 0 ? 0 : max(8, proxy.size.width * count / top))
            }
        }
        .frame(height: 8)
    }

    /// Muscles with no main sets yet this week, longest since trained first, with an exercise this gym has.
    @ViewBuilder
    private func missedCard(history: History) -> some View {
        let gym = gyms.first { $0.id.uuidString == currentGymID } ?? gyms.first
        let lastTrained = history.lastTrained()
        let missed = MuscleMap.missedThisWeek(history: history, gym: gym?.info).sorted {
            (lastTrained[$0.muscle] ?? .distantPast) < (lastTrained[$1.muscle] ?? .distantPast)
        }
        if !missed.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                CapsLabel("Still to hit this week")
                FlowLayout(spacing: 6) {
                    ForEach(missed, id: \.title) { item in
                        Text(item.title)
                            .scaledFont(13, weight: .semibold)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .overlay(Capsule().strokeBorder(Theme.line, lineWidth: 1))
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("No sets yet this week for " + missed.map { $0.title.lowercased() }.joined(separator: ", "))
                let ideas = missed.filter { $0.suggestion != nil }.prefix(3)
                if !ideas.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(Array(ideas), id: \.title) { item in
                            let name = Text(item.title).scaledFont(14).foregroundStyle(Theme.muted)
                            let idea = Text("Try \(item.suggestion!.name)")
                                .scaledFont(14, weight: .semibold)
                                .fixedSize(horizontal: false, vertical: true)
                            Group {
                                if dynamicTypeSize.isAccessibilitySize {
                                    // No room side by side without splitting a word.
                                    VStack(alignment: .leading, spacing: 2) { name; idea }
                                } else {
                                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                                        name.frame(width: max(112, missedWidth), alignment: .leading)
                                        idea
                                        Spacer(minLength: 0)
                                    }
                                }
                            }
                            .accessibilityElement(children: .combine)
                        }
                    }
                }
                Text(gym.map { "Ideas use what \($0.name) has. Add one from the + button during a workout." }
                     ?? "Add one from the + button during a workout.")
                    .scaledFont(13)
                    .foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .card()
            .accessibilityIdentifier("stillToHit")
        }
    }

    /// "3", or "4.5" when helper sets add a half.
    static func setsNumber(_ value: Double) -> String {
        value.rounded() == value ? String(Int(value)) : String(format: "%.1f", value)
    }

    // MARK: records

    @ViewBuilder
    private func recordsCard(finished: [Workout]) -> some View {
        let records: [(set: SetEntry, workout: Workout)] = finished
            .flatMap { workout in workout.prSets.map { (set: $0, workout: workout) } }
            .sorted { ($0.set.completedAt ?? .distantPast) > ($1.set.completedAt ?? .distantPast) }
        VStack(alignment: .leading, spacing: 10) {
            CapsLabel("Recent personal records")
            if records.isEmpty {
                Text("No records yet. They start counting from your second session on each exercise.")
                    .scaledFont(14)
                    .foregroundStyle(Theme.muted)
            }
            ForEach(Array(records.prefix(5).enumerated()), id: \.element.set.id) { index, item in
                if index > 0 { Rectangle().fill(Theme.line).frame(height: 1) }
                // At the largest text the weight goes under the name, so neither splits.
                let row = dynamicTypeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                                                             : AnyLayout(HStackLayout(alignment: .top, spacing: 8))
                row {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.set.entry?.name ?? "Exercise").scaledFont(15, weight: .bold)
                        Text(recordDetail(item.set, item.workout))
                            .scaledFont(13)
                            .foregroundStyle(Theme.muted)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Text(item.set.weight > 0 ? "\(Fmt.lb(item.set.weight)) × \(item.set.reps)" : "\(item.set.reps) reps")
                        .scaledFont(15, weight: .heavy)
                        .monospacedDigit()
                        .foregroundStyle(Theme.volt)
                        .fixedSize()
                }
                .accessibilityElement(children: .combine)
            }
        }
        .card()
    }

    private func recordDetail(_ set: SetEntry, _ workout: Workout) -> String {
        var parts = [set.prKind?.text(weight: set.weight, reps: set.reps) ?? "Personal record", workout.startedAt.shortDay]
        if set.entry?.historyKey.contains("@") == true, !workout.gymName.isEmpty { parts.append(workout.gymName) }
        return parts.joined(separator: " · ")
    }

    // MARK: calendar

    private func calendarCard(finished: [Workout]) -> some View {
        let calendar = Calendar.current
        let days = monthDays(calendar)
        let lifting = Dictionary(grouping: finished) { calendar.startOfDay(for: $0.startedAt) }
        let cardio = Set(health.cardio.map { calendar.startOfDay(for: $0.date) })
        let symbols = weekdaySymbols(calendar)

        return VStack(alignment: .leading, spacing: 10) {
            let header = dynamicTypeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
                                                            : AnyLayout(HStackLayout())
            header {
                CapsLabel(month.formatted(.dateTime.month(.wide).year()))
                if !dynamicTypeSize.isAccessibilitySize { Spacer() }
                HStack {
                    CircleIconButton(systemName: "chevron.left", label: "Previous month", fill: Theme.surface2) { shiftMonth(-1) }
                    CircleIconButton(systemName: "chevron.right", label: "Next month", fill: Theme.surface2) { shiftMonth(1) }
                }
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 7), spacing: 4) {
                ForEach(Array(symbols.enumerated()), id: \.offset) { _, symbol in
                    Text(symbol)
                        .scaledFont(11, weight: .semibold)
                        .foregroundStyle(Theme.muted)
                        .accessibilityHidden(true)
                }
                ForEach(Array(days.enumerated()), id: \.offset) { _, day in
                    if let day {
                        dayCell(day, workouts: lifting[day] ?? [], hasCardio: cardio.contains(day), calendar: calendar)
                    } else {
                        Color.clear.frame(height: 34)
                    }
                }
            }
            let key = dynamicTypeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                                                         : AnyLayout(HStackLayout(spacing: 14))
            key {
                legend(Theme.volt, "Lifting")
                legend(Theme.blue, "Cardio")
                if !dynamicTypeSize.isAccessibilitySize { Spacer() }
                Text("Tap a lifting day to open it")
            }
            .scaledFont(12)
            .foregroundStyle(Theme.muted)
        }
        .card()
    }

    private func legend(_ color: Color, _ text: String) -> some View {
        HStack(spacing: 5) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(text)
        }
    }

    @ViewBuilder
    private func dayCell(_ day: Date, workouts: [Workout], hasCardio: Bool, calendar: Calendar) -> some View {
        let number = calendar.component(.day, from: day)
        let isToday = calendar.isDateInToday(day)
        let isFuture = day > Date()
        if let workout = workouts.first {
            Button {
                // More than one workout that day: ask which one, oldest first.
                if workouts.count > 1 { dayChoices = workouts.sorted { $0.startedAt < $1.startedAt } } else { opened = workout }
            } label: {
                Text("\(number)")
                    .scaledFont(13, weight: .heavy)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .foregroundStyle(Theme.onVolt)
                    .frame(maxWidth: .infinity, minHeight: 34)
                    .background(Theme.volt, in: Capsule())
                    .overlay(alignment: .topTrailing) {
                        if workouts.count > 1 {
                            Text("\(workouts.count)")
                                .scaledFont(9, weight: .heavy)
                                .foregroundStyle(Theme.volt)
                                .frame(width: 15, height: 15)
                                .background(Theme.bg, in: Circle())
                                .offset(x: 2, y: -3)
                        }
                    }
            }
            .buttonStyle(.plain)
            .accessibilityLabel(workouts.count > 1
                ? "\(day.shortDay): \(workouts.count) workouts. Choose one to open"
                : "\(day.shortDay): \(workout.title). Open workout")
        } else {
            Text("\(number)")
                .scaledFont(13, weight: hasCardio ? .heavy : .semibold)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .foregroundStyle(hasCardio ? Theme.blue : (isFuture ? Theme.faint : Theme.muted))
                .frame(maxWidth: .infinity, minHeight: 34)
                .background(hasCardio ? Theme.blueDim : Color.clear, in: Capsule())
                .overlay(Capsule().strokeBorder(isToday ? Theme.text : Color.clear, lineWidth: 2))
                .accessibilityLabel("\(day.shortDay)\(hasCardio ? ": cardio" : "")\(isToday ? ", today" : "")")
        }
    }

    private func shiftMonth(_ by: Int) {
        month = Calendar.current.date(byAdding: .month, value: by, to: month) ?? month
    }

    /// Days of the shown month, with leading blanks so the 1st lands under the right weekday.
    private func monthDays(_ calendar: Calendar) -> [Date?] {
        guard let interval = calendar.dateInterval(of: .month, for: month),
              let count = calendar.range(of: .day, in: .month, for: month)?.count else { return [] }
        let firstWeekday = calendar.component(.weekday, from: interval.start)
        let blanks = (firstWeekday - calendar.firstWeekday + 7) % 7
        var days: [Date?] = Array(repeating: nil, count: blanks)
        for offset in 0..<count {
            days.append(calendar.date(byAdding: .day, value: offset, to: interval.start))
        }
        return days
    }

    private func weekdaySymbols(_ calendar: Calendar) -> [String] {
        let symbols = calendar.veryShortWeekdaySymbols
        let shift = calendar.firstWeekday - 1
        return Array(symbols[shift...] + symbols[..<shift])
    }
}

/// The monthly recap, written as plain sentences.
struct RecapCard: View {
    let month: Date
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @EnvironmentObject private var health: HealthService
    @Query(sort: \Workout.startedAt, order: .reverse) private var workouts: [Workout]

    var body: some View {
        let recap = makeRecap()
        VStack(alignment: .leading, spacing: 10) {
            CapsLabel("\(recap.monthTitle) recap")
            if recap.workouts > 0 {
                let figures = dynamicTypeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                                                                 : AnyLayout(HStackLayout(spacing: 18))
                figures {
                    figure("\(recap.workouts)", "workouts")
                    figure("\(recap.sets)", "sets")
                    figure("\(recap.records)", "records")
                }
            }
            VStack(alignment: .leading, spacing: 6) {
                ForEach(recap.lines, id: \.self) { line in
                    Text(line)
                        .scaledFont(15)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .card()
    }

    private func figure(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(value).scaledTitle(26).monospacedDigit()
            Text(label).scaledFont(12).foregroundStyle(Theme.muted)
        }
        .accessibilityElement(children: .combine)
    }

    private func makeRecap() -> MonthlyRecap {
        let calendar = Calendar.current
        let cardio = health.cardio.filter { calendar.isDate($0.date, equalTo: month, toGranularity: .month) }
        return Recap.make(for: month, history: Store.history(workouts), cardioSessions: cardio.count,
                          cardioMiles: cardio.reduce(0) { $0 + ($1.miles ?? 0) }, calendar: calendar)
    }
}

struct RecapSheet: View {
    let month: Date
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Monthly recap")
                .scaledTitle(28)
                .accessibilityAddTraits(.isHeader)
            RecapCard(month: month)
            Spacer()
            Button("Done") { dismiss() }
                .buttonStyle(PrimaryButtonStyle())
        }
        .padding(20)
        .padding(.top, 12)
        .screen()
        .presentationDetents([.medium, .large])
    }
}
