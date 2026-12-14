import Foundation

// Plate maths and warm-up sets. Plain rules with no app or screen code,
// so the iPhone, the Apple Watch and the unit tests all use the same file.

enum Plates {
    /// A standard Olympic bar, in pounds: 45 lb, or 20 kg when weights are shown in kilograms.
    static var barWeight: Double { Units.isKg ? 20 * Units.lbPerKg : 45 }
    /// A typical EZ curl bar (the bent one), in pounds. They vary from about 15 to 25 lb (about 10 kg).
    static var ezBarWeight: Double { Units.isKg ? 10 * Units.lbPerKg : 20 }
    /// A typical Smith machine bar, in pounds. They vary a lot (about 15 to 45 lb, some are counterbalanced),
    /// so each gym's Smith machine can set its own; check the sticker on the machine.
    static let smithBarWeight: Double = 25
    /// Common Smith machine bar weights, in pounds, to pick from. 0 is a counterbalanced bar.
    static let smithBarChoices: [Double] = [0, 15, 20, 25, 30, 35, 45]
    /// The plates most gyms have, heaviest first, in pounds.
    static let standard: [Double] = [45, 35, 25, 10, 5, 2.5]
    /// Kilogram plates, heaviest first, in kilograms.
    static let standardKg: [Double] = [25, 20, 15, 10, 5, 2.5, 1.25]

    /// What to load on each side of the bar to reach `total`.
    /// `leftover` is what is still missing per side when the plates cannot make the exact weight.
    struct Load: Equatable {
        var perSide: [Double]
        var leftover: Double
    }

    /// The weight of the bar (or 0 for a plate-loaded machine) when plates apply to this equipment,
    /// nil when they do not (dumbbells, weight stacks, body weight).
    static func bar(forEquipment typeID: String) -> Double? {
        switch typeID {
        case "barbell": return barWeight
        case "ezBar": return ezBarWeight
        case "smith": return smithBarWeight
        case "legPress", "hackSquat", "rowMachine": return 0
        default: return nil
        }
    }

    /// nil when the weight is lighter than the bar itself (a lighter bar is being used).
    static func load(total: Double, bar: Double = barWeight, plates: [Double] = standard) -> Load? {
        guard total > 0, total >= bar else { return nil }
        var remaining = (total - bar) / 2
        var result: [Double] = []
        for plate in plates.sorted(by: >) {
            while remaining >= plate - 0.001 {
                result.append(plate)
                remaining -= plate
            }
        }
        return Load(perSide: result, leftover: max(0, (remaining * 100).rounded() / 100))
    }

    /// "Each side: 45 + 10 + 2.5", "Just the bar", or nil when plates do not apply.
    /// `total` and `bar` are in pounds; the plates are pound or kilogram plates to match Settings.
    static func text(total: Double, bar: Double = barWeight) -> String? {
        let kg = Units.isKg
        let found = kg
            ? load(total: (total / Units.lbPerKg * 100).rounded() / 100, bar: (bar / Units.lbPerKg * 100).rounded() / 100,
                   plates: standardKg)
            : load(total: total, bar: bar)
        guard let load = found else { return nil }
        if load.perSide.isEmpty && load.leftover == 0 { return bar > 0 ? "Just the bar" : nil }
        var parts: [String] = []
        var index = 0
        while index < load.perSide.count {
            let plate = load.perSide[index]
            var count = 0
            while index < load.perSide.count, load.perSide[index] == plate {
                count += 1
                index += 1
            }
            parts.append(count > 1 ? "\(count) × \(number(plate))" : number(plate))
        }
        if load.leftover > 0 { parts.append("\(number(load.leftover)) more") }
        return "Each side: " + parts.joined(separator: " + ")
    }

    static func number(_ value: Double) -> String {
        if value == value.rounded() { return String(Int(value)) }
        let text = String(format: "%.2f", value)
        return text.hasSuffix("0") ? String(text.dropLast()) : text
    }
}

struct WarmUpSet: Equatable {
    var weight: Double
    var reps: Int
}

enum WarmUp {
    /// Lighter sets to do before the first working set: about half, 70% and 85% of the working weight.
    /// `bar` is the lightest weight possible (the empty bar), 0 when there is none.
    /// Nothing is suggested when the working weight is too light to need it.
    /// `start` is where a weight stack's numbers begin (2.5 on a 2.5, 7.5, 12.5 … stack), 0 for most.
    static func sets(target: Double, step: Double, bar: Double = 0, start: Double = 0) -> [WarmUpSet] {
        let step = step > 0 ? step : 5
        guard target > 0, target >= max(bar * 1.4, step * 4) else { return [] }
        var result: [WarmUpSet] = []
        for (fraction, reps) in [(0.5, 8), (0.7, 5), (0.85, 3)] {
            let weight = max(bar, StackGrid.nearest(target * fraction, step: step, start: start))
            guard weight > 0, weight <= target - step else { continue }
            if let last = result.last, weight <= last.weight { continue }
            result.append(WarmUpSet(weight: weight, reps: reps))
        }
        return result
    }
}

/// The real weights on a stack or rack: start, start + step, start + 2 steps …
/// Most go 0, 5, 10 (start 0); some stacks go 2.5, 7.5, 12.5 (5 lb steps starting at 2.5).
/// All weights are in pounds, like everything saved.
enum StackGrid {
    private static let slack = 0.001

    /// `start` folded into one step (a stack that starts at 7.5 on 5 lb steps is the 2.5 grid).
    static func offset(step: Double, start: Double) -> Double {
        guard step > 0, start > 0 else { return 0 }
        let rest = start.truncatingRemainder(dividingBy: step)
        return rest < slack || step - rest < slack ? 0 : rest
    }

    /// The real weight closest to `value`. Never below the lightest one when the stack has an offset.
    static func nearest(_ value: Double, step: Double, start: Double = 0) -> Double {
        guard step > 0 else { return value }
        let offset = Self.offset(step: step, start: start)
        let snapped = offset + ((value - offset) / step).rounded() * step
        return offset > 0 ? max(offset, snapped) : snapped
    }

    /// The next real weight above `value`. With no offset this is simply one step more, as it always was.
    static func up(_ value: Double, step: Double, start: Double = 0) -> Double {
        guard step > 0 else { return value }
        let offset = Self.offset(step: step, start: start)
        guard offset > 0 else { return value + step }
        if value < offset - slack { return offset }
        let below = (((value - offset) / step) + slack).rounded(.down)
        return offset + (below + 1) * step
    }

    /// The next real weight below `value`, never under 0 (or under the lightest weight on an offset stack).
    static func down(_ value: Double, step: Double, start: Double = 0) -> Double {
        guard step > 0 else { return value }
        let offset = Self.offset(step: step, start: start)
        guard offset > 0 else { return max(0, value - step) }
        if value <= offset + slack { return offset }
        let above = (((value - offset) / step) - slack).rounded(.up)
        return max(offset, offset + (above - 1) * step)
    }

    /// Where a stack can start for this step: 0 and each smaller step under it
    /// (5 lb steps: 0 or 2.5; 10 lb steps: 0, 2.5, 5 or 7.5), in pounds.
    static func startChoices(step: Double, smallest: Double) -> [Double] {
        guard step > 0, smallest > 0, smallest < step - slack else { return [0] }
        var result: [Double] = [0]
        var value = smallest
        while value < step - slack {
            result.append(value)
            value += smallest
        }
        return result
    }

    /// Which of `startChoices` this stack uses (the closest one, so kilogram rounding never leaves none picked).
    static func chosenStart(step: Double, start: Double, smallest: Double) -> Double {
        let offset = Self.offset(step: step, start: start)
        return startChoices(step: step, smallest: smallest).min { abs($0 - offset) < abs($1 - offset) } ?? 0
    }

    /// "2.5, 7.5, 12.5 …": the first three weights, for picking a start.
    static func preview(step: Double, start: Double, format: (Double) -> String) -> String {
        let offset = Self.offset(step: step, start: start)
        let first = offset > 0 ? offset : step
        return (0..<3).map { format(first + Double($0) * step) }.joined(separator: ", ") + " …"
    }
}
