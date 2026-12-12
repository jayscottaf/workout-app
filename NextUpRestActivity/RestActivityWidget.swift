import ActivityKit
import SwiftUI
import WidgetKit

@main
struct NextUpRestBundle: WidgetBundle {
    var body: some Widget {
        RestActivityWidget()
    }
}

private enum Look {
    static let volt = Color(red: 0xC8 / 255, green: 0xF0 / 255, blue: 0x4A / 255)
    static let muted = Color(red: 0x9B / 255, green: 0xA5 / 255, blue: 0x9E / 255)
    static let bg = Color(red: 0x0A / 255, green: 0x0C / 255, blue: 0x0B / 255)
}

/// The rest countdown shown on the Lock Screen and in the Dynamic Island while the phone is locked
/// or another app is open. The countdown is drawn by iOS itself, so it keeps ticking with the app asleep.
struct RestActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: RestActivityAttributes.self) { context in
            LockScreenView(state: context.state, title: context.attributes.title, isOver: context.isStale || !context.state.isResting)
                .activityBackgroundTint(Look.bg.opacity(0.9))
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label(context.state.isResting ? (context.isStale ? "Rest over" : "Rest") : "Workout",
                          systemImage: context.state.isResting ? "timer" : "dumbbell.fill")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(Look.volt)
                        .padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Countdown(state: context.state, isOver: context.isStale || !context.state.isResting)
                        .font(.system(size: context.state.showsWorkoutTime ? 22 : 28, weight: .heavy, design: .rounded))
                        .frame(maxWidth: context.state.showsWorkoutTime ? 116 : 90, alignment: .trailing)
                        .padding(.trailing, 4)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(context.state.next)
                            .font(.system(size: 14, weight: .semibold))
                            .lineLimit(1)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        if !context.isStale && context.state.isResting {
                            ProgressView(timerInterval: context.state.startDate...context.state.endDate, countsDown: true,
                                         label: { EmptyView() }, currentValueLabel: { EmptyView() })
                                .tint(Look.volt)
                        }
                    }
                    .padding(.horizontal, 4)
                }
            } compactLeading: {
                Image(systemName: context.state.isResting ? "timer" : "dumbbell.fill").foregroundStyle(Look.volt)
            } compactTrailing: {
                Countdown(state: context.state, isOver: context.isStale || !context.state.isResting)
                    .font(.system(size: context.state.showsWorkoutTime ? 12 : 14, weight: .bold, design: .rounded))
                    .foregroundStyle(Look.volt)
                    .frame(maxWidth: context.state.showsWorkoutTime ? 52 : 44)
            } minimal: {
                Image(systemName: context.state.isResting ? "timer" : "dumbbell.fill").foregroundStyle(Look.volt)
            }
        }
    }
}

extension RestActivityAttributes.ContentState {
    var isResting: Bool { resting ?? true }
    /// Between sets the activity counts the workout up, which passes an hour ("1:11:53"), so it needs
    /// a smaller size than the rest countdown ("1:27") to stay on one line.
    var showsWorkoutTime: Bool { !isResting && workoutStart != nil }
}

/// "1:27" counting down while resting, "+0:12" counting up (in grey) once rest is over,
/// and the workout time counting up between sets.
/// Always one line: past an hour the workout time shrinks to fit rather than wrapping its last digit.
private struct Countdown: View {
    let state: RestActivityAttributes.ContentState
    let isOver: Bool

    var body: some View {
        label
            .lineLimit(1)
            .minimumScaleFactor(0.5)
    }

    @ViewBuilder private var label: some View {
        if !state.isResting, let start = state.workoutStart {
            Text(start, style: .timer)
                .monospacedDigit()
                .multilineTextAlignment(.trailing)
        } else if state.endDate <= state.startDate {
            Text("Go")
        } else if isOver {
            // Time since rest ended. iOS keeps this ticking with the app asleep.
            HStack(spacing: 0) {
                Text("+")
                Text(timerInterval: state.endDate...state.endDate.addingTimeInterval(60 * 60), countsDown: false)
                    .multilineTextAlignment(.trailing)
            }
            .monospacedDigit()
            .foregroundStyle(Look.muted)
        } else {
            Text(timerInterval: state.startDate...state.endDate, countsDown: true)
                .monospacedDigit()
                .multilineTextAlignment(.trailing)
        }
    }
}

private struct LockScreenView: View {
    let state: RestActivityAttributes.ContentState
    let title: String
    let isOver: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(!state.isResting ? "WORKOUT" : isOver ? "REST IS OVER" : "REST")
                        .font(.system(size: 12, weight: .bold))
                        .tracking(0.8)
                        .foregroundStyle(Look.volt)
                    Text(title)
                        .font(.system(size: 13))
                        .foregroundStyle(Look.muted)
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                VStack(alignment: .trailing, spacing: 0) {
                    Countdown(state: state, isOver: isOver)
                        .font(.system(size: state.showsWorkoutTime ? 34 : 40, weight: .heavy, design: .rounded))
                        .foregroundStyle(.white)
                        .frame(maxWidth: state.showsWorkoutTime ? 170 : 140, alignment: .trailing)
                    if state.showsWorkoutTime {
                        Text("workout time")
                            .font(.system(size: 12))
                            .foregroundStyle(Look.muted)
                    }
                }
                .layoutPriority(1)
            }
            if !isOver {
                ProgressView(timerInterval: state.startDate...state.endDate, countsDown: true,
                             label: { EmptyView() }, currentValueLabel: { EmptyView() })
                    .tint(Look.volt)
            }
            Text(state.next)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.white)
                .lineLimit(1)
        }
        .padding(16)
    }
}
