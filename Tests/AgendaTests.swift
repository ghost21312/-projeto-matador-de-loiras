import XCTest
@testable import Core

final class AgendaTests: XCTestCase {
    func testCommuteIsNotTheActivity() {
        XCTAssertTrue(Slot.isCommute("Ir andando para academia"))
        XCTAssertTrue(Slot.isCommute("Voltar da academia"))
        XCTAssertFalse(Slot.isCommute("Academia"))
        XCTAssertFalse(Slot.isCommute("Corrida"))
    }
    func testStableKeyIgnoresIdAndAccents() {
        let a = Slot(title: "Banho e higiene", start: 370, duration: 20, days: [1, 2])
        let b = Slot(title: "banho e HIGIENE", start: 370, duration: 15, days: [3])
        XCTAssertNotEqual(a.id, b.id)
        XCTAssertEqual(a.stableKey, b.stableKey)
    }
    func testOneDayMoveHidesRoutineOnlyThatDay() {
        let cal = Calendar.current
        let today = cal.startOfDay(for: .now)
        let tomorrow = cal.date(byAdding: .day, value: 1, to: today)!
        var db = Database()
        let routine = Slot(title: "Jantar", start: 1170, duration: 30, days: Array(1...7))
        db.slots = [routine, Slot(title: "Jantar", start: 1200, duration: 30, days: [cal.component(.weekday, from: today)], onlyDate: today)]
        XCTAssertTrue(db.overridden(routine, on: today))
        XCTAssertFalse(db.overridden(routine, on: tomorrow))
        XCTAssertFalse(db.overridden(db.slots[1], on: today))
    }
}
