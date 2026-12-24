import XCTest
@testable import WorkoutCore
final class ReturnVisitTests: XCTestCase {
    let now = Date(timeIntervalSince1970:1794700000)
    func testTwoMachines() {
        let press = ExerciseCatalog.exercise("machine_chest_press")!
        let a = EquipmentInfo(id: UUID(), typeID: press.equipment, name: "Window", increment: 10)
        let b = EquipmentInfo(id: UUID(), typeID: press.equipment, name: "Door", increment: 5)
        let id = UUID()
        func workout(_ piece: EquipmentInfo, _ days: Int, _ lbs: Double) -> WorkoutRecord {
            WorkoutRecord(date: now.addingTimeInterval(-Double(days)*86400), day: .chestTriceps, gymID: id,
            entries:[EntryRecord(exerciseID: press.id, historyKey: HistoryKey.make(exerciseID: press.id,equipment:piece), sets: [SetRecord(weight:lbs,reps:8)])])
        }
        let h = History([workout(a,6,80), workout(b,1,55)])
        for order in [[a,b],[b,a]] {
            let gym = GymInfo(id:id,name:"Home",equipment:order)
            let p = Planner.planExercise(press,slotID:nil,gym:gym,history:h,now:now)
            XCTAssertEqual(p.equipment?.id,b.id)
            XCTAssertEqual(p.increment,5)
            XCTAssertEqual(p.suggestion.targets.first?.weight,55)
            XCTAssertEqual(p.suggestion.targets.first?.reps,9)
        }
    }
    func testShortDay() {
        let day = DayType.chestTriceps
        let earlier = WorkoutRecord(date:now.addingTimeInterval(-6*86400),day:day,gymID:nil,entries:[
        EntryRecord(exerciseID:"db_bench",historyKey:"db_bench",slotID:day.slotID(0),sets:Array(repeating:SetRecord(weight:35,reps:9),count:3)),
        EntryRecord(exerciseID:"plank",historyKey:"plank",sets:[SetRecord(weight:0,reps:30)],isExtra:true)])
        let quick = Planner.plan(day:day, includeAbs:false,quick:true,gym:nil,history:History([earlier]),now:now.addingTimeInterval(-86400))
        let later = WorkoutRecord(date:now.addingTimeInterval(-86400),day:day,gymID:nil,entries:quick.map { e in
             EntryRecord(exerciseID:e.exercise.id,historyKey:e.historyKey,slotID:e.slotID,sets:e.suggestion.targets.map{SetRecord(weight:$0.weight,reps:$0.reps)},isExtra:e.isExtra)
        }, isQuick:true)
        for h in [History([earlier]),History([earlier,later])] {
            let plan = Planner.plan(day:day,includeAbs:false,quick:false,gym:nil,history:h,now:now)
            XCTAssertEqual(plan.flatMap { $0.suggestion.targets }.count,19)
            XCTAssertTrue(plan.contains { $0.isExtra && $0.exercise.id == "plank" })
        }
    }
    func testUnitsAndHolds() throws {
        let csv = """
        Date,Workout Name,Duration,Exercise Name,Set Order,Weight,Reps,Seconds
        2026-11-20 18:00:00,A,30m,Squat (Barbell),1,100,5,
        2026-11-20 18:00:00,A,30m,Plank,1,0,,45
        """
        for unit in [WeightUnit.lb, .kg] {
            let rows = try Import.read(csv,unit:unit).1
            XCTAssertEqual(rows[0].exercises.count,2)
            XCTAssertEqual(rows[0].exercises.first?.sets.first?.weight,unit == .lb ? 100 : 220.5)
            XCTAssertEqual(rows[0].exercises.last?.sets.first?.reps,45)
        }
        let data = Export.csv([ExportSet(date:now,workout:"A",gym:"Home",exercise:"Plank",muscle:"Abs",compound:false,equipment:"Body weight",setNumber:1,weight:0,reps:45,pr:nil,timed:true)])
        XCTAssertTrue(data.contains("Seconds"))
    }
    func testAssisted() {
        for help in [50.0,70.0] {
            let before = SetRecord(weight:60,reps:8)
            let kind = Stats.detectPR(weight:help,reps:8,prior:[before],assisted:true)
            let sessions = [Session(date:now,sets:[SetRecord(weight:help,reps:8)]),Session(date:now.addingTimeInterval(-86400),sets:[before])]
            XCTAssertEqual(kind?.rawValue,help == 50 ? "assistance" : nil)
            XCTAssertEqual(Stats.assistanceSeries(sessions,reps:8).map(\.value),[60,help])
            XCTAssertTrue(Stats.assistanceSeries(sessions,reps:10).isEmpty)
            let edited = Stats.recordKinds(sessions.reversed().map { [Stats.RecordInput(historyKey:"assisted",sets:$0.sets,assisted:true)] })
            XCTAssertEqual(edited.last?[0][0],kind)
        }
    }
    func testHoldAndShortSession() {
        let prior = SetRecord(weight: 0, reps: 45)
        XCTAssertEqual(Stats.detectPR(weight: 0, reps: 50, prior: [prior], timed: true), .hold)
        let h = History([WorkoutRecord(date: now, day: .chestTriceps, gymID: nil,
          entries: [EntryRecord(exerciseID: "db_bench", historyKey: "db_bench", sets: [.init(weight: 35, reps: 8)])])])
        let result = Planner.plan(day: .chestTriceps, includeAbs: false, quick: false, gym: nil, history: h, now: now)
        XCTAssertEqual(result[0].suggestion.targets.count, 3)
        XCTAssertNil(result[0].suggestion.targets[2].lastWeight)
    }

    func testMalformedRowsAreVisible() throws {
        let csv = "Date,Workout Name,Duration,Exercise Name,Set Order,Weight,Reps\n2026-11-20 18:00:00,A,30m,Squat,1,100,5\n2026-11-20 18:00:00,A,30m,Squat,2,100,inf"
        let preview = try Import.inspect(csv, unit:.kg)
        XCTAssertEqual(preview.skipped, [3])
        XCTAssertTrue(preview.needsUnit)
    }

    func testBusy() {
        let day = DayType.chestTriceps
        let h = History([WorkoutRecord(date:now.addingTimeInterval(-86400),day:day,gymID:nil,entries:[EntryRecord(exerciseID:"machine_chest_press",historyKey:"machine_chest_press",slotID:nil,sets:[SetRecord(weight:80,reps:8)])])])
        XCTAssertEqual(Planner.plan(day:day,includeAbs:false,quick:false,gym:nil,history:h,now:now).first?.exercise.id,day.slots.first)
    }

    func testProgressListsLatestLiftsFirst() {
        func lift(_ key: String, _ minutes: Double?) -> LoggedLift {
            LoggedLift(key: key, lastSet: minutes.map { now.addingTimeInterval($0 * 60) })
        }
        // Today: the curl is listed first but was done last. The row was also done last week, and appears once.
        let today = [lift("curl", 40), lift("row", 10), lift("pulldown", 25)]
        let lastWeek = [lift("bench", -10_000), lift("row", -9_990)]
        XCTAssertEqual(LoggedLift.latestFirst([today, lastWeek]), ["curl", "pulldown", "row", "bench"])
        // No usable times: later in the workout counts as more recent.
        XCTAssertEqual(LoggedLift.latestFirst([[lift("a", nil), lift("b", nil)], []]), ["b", "a"])
        XCTAssertTrue(LoggedLift.latestFirst([]).isEmpty)
    }

    func testChartDatesNeverCrowd() {
        // Room for all, then too many to show, then larger text needing more sessions between dates.
        XCTAssertEqual(ChartLabels.spread([0, 1, 2, 3], minimumGap: 0.9), [0, 1, 2, 3])
        XCTAssertEqual(ChartLabels.spread(Array(0...6), minimumGap: 1), [0, 2, 4, 6])
        XCTAssertEqual(ChartLabels.spread(Array(0...5), minimumGap: 1.2), [0, 3, 5])
        XCTAssertEqual(ChartLabels.spread(Array(0...5), minimumGap: 4), [0, 5])
        // Several sessions on the first day leave uneven gaps.
        XCTAssertEqual(ChartLabels.spread([0, 4, 5], minimumGap: 2), [0, 5])
        // One date at most: the newest.
        XCTAssertEqual(ChartLabels.spread([0, 1], minimumGap: 2), [1])
        XCTAssertEqual(ChartLabels.spread([0], minimumGap: 2), [0])
        XCTAssertEqual(ChartLabels.spread([], minimumGap: 2), [])
    }

    func testChartDatesStayUnderThePlot() {
        // 40 wide on a 200 wide plot: the first and last move in, the rest stay under their session.
        XCTAssertEqual(ChartLabels.center(5, width: 40, total: 200), 20)
        XCTAssertEqual(ChartLabels.center(100, width: 40, total: 200), 100)
        XCTAssertEqual(ChartLabels.center(195, width: 40, total: 200), 180)
        // Moving in brings neighbors closer, so fewer fit. The newest always stays.
        let place = { (i: Int) in ChartLabels.center(Double(i) * 50, width: 40, total: 200) }
        XCTAssertEqual(ChartLabels.spread([0, 1, 3, 4], minimumGap: 45, place: place), [0, 4])
    }
}
