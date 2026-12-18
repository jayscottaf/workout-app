import Foundation
import XCTest
@testable import WorkoutCore

final class CardioJournalTests: XCTestCase {
    let now = Date(timeIntervalSince1970: 1_795_000_000)

    func testTimerAndCompletedEntrySurviveRelaunch() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        var journal = try CardioJournal.load(from: file)
        journal.timer = CardioTimer(kind: .stairs, start: now)
        try journal.save(to: file)
        journal = try CardioJournal.load(from: file)
        XCTAssertEqual(journal.timer?.seconds(at: now.addingTimeInterval(125)), 125)
        journal.timer?.end = now.addingTimeInterval(125)
        try journal.save(to: file)
        let timer = try XCTUnwrap(try CardioJournal.load(from: file).timer)
        XCTAssertEqual(timer.seconds(at: now.addingTimeInterval(700)), 125)
        journal.timer = nil
        journal.entries = [try XCTUnwrap(CardioItem.entry(kind: timer.kind, end: timer.end!, seconds: 125,
                                  distance: "1,609344", kilometers: true, calories: "44"))]
        try journal.save(to: file)
        let saved = try CardioJournal.load(from: file)
        XCTAssertNil(saved.timer)
        let row = try XCTUnwrap(saved.entries.first)
        XCTAssertEqual(row.durationText, "2:05")
        XCTAssertEqual(row.calories, 44)
        XCTAssertEqual(row.miles!, 1, accuracy: 0.0001)
        XCTAssertEqual(row.date, now)
        XCTAssertTrue(row.local)
    }

    func testCorruptFileDoesNotLookEmpty() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        try Data("broken".utf8).write(to: file)
        XCTAssertThrowsError(try CardioJournal.load(from: file))
    }

    func testInvalidAndOptionalFields() {
        func make(_ seconds: Int, _ distance: String = "", _ calories: String = "") -> CardioItem? {
            .entry(kind: .cycle, end: now, seconds: seconds, distance: distance, kilometers: false, calories: calories)
        }
        XCTAssertNil(make(0))
        XCTAssertNil(make(86401))
        XCTAssertNil(make(120, "-3"))
        XCTAssertNil(make(120, "nan"))
        XCTAssertNil(make(120, "", "-1"))
        XCTAssertNil(make(120, "", "3.4"))
        XCTAssertNotNil(make(1))
        XCTAssertNil(make(1)?.miles)
        XCTAssertNil(make(1)?.calories)
    }

    func testHealthRoundTripAndIndependentWatchRecording() throws {
        let local = try XCTUnwrap(CardioItem.entry(kind: .run, end: now, seconds: 1800, distance: "3",
                                                  kilometers: false, calories: "210"))
        let journal = CardioJournal(entries: [local])
        let sync = CardioItem(id: local.id, date: now, kind: .run, minutes: 29, miles: nil)
        let watch = CardioItem(id: UUID(), date: local.date.addingTimeInterval(30), kind: .run, minutes: 30, miles: 3)
        let ride = CardioItem(id: UUID(), date: local.date, kind: .cycle, minutes: 30, miles: 5)
        let later = CardioItem(id: UUID(), date: now, kind: .run, minutes: 10, miles: 1)
        let rows = journal.merged(with: [sync,watch,ride,later])
        XCTAssertEqual(rows.count, 3)
        XCTAssertEqual(rows.first?.id, later.id)
        XCTAssertEqual(rows.compactMap(\.calories), [210])
        XCTAssertEqual(Streak.status(dates: [], cardioDates: rows.map(\.date), goal: 1, now: now).cardio, 1)
    }
}
