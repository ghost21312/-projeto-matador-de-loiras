import XCTest
@testable import Core

final class LifePlanTests: XCTestCase {
    func noOverlaps(_ slots: [Slot], file: StaticString = #filePath, line: UInt = #line) {
        for s in slots { XCTAssertFalse(slots.contains(where: s.overlaps), "\(s.title) sobreposto", file: file, line: line) }
        for s in slots { XCTAssertLessThanOrEqual(s.start + s.duration, 1440, file: file, line: line) }
    }
    var typical: LifePlanAnswers {
        var a = LifePlanAnswers()
        a.wake = 8 * 60 + 10; a.sleep = 23 * 60 + 40
        a.meals = [PlanBlock(title: "Almoço", start: 720, duration: 45, days: Array(1...7)),
                   PlanBlock(title: "Jantar", start: 1170, duration: 30, days: Array(1...7))]
        a.activities = [PlanBlock(title: "Trabalho", start: 540, duration: 180, days: Array(2...6)),
                        PlanBlock(title: "Academia", start: 900, duration: 90, days: [2, 4, 6])]
        return a
    }

    func testTypicalRoutineHasNoOverlapsAndCoversEveryDay() {
        let r = PlanBuilder.build(typical)
        noOverlaps(r.slots)
        XCTAssertTrue(r.conflicts.isEmpty)
        for day in 1...7 {
            let titles = r.slots.filter { $0.days.contains(day) }.map(\.title)
            XCTAssertTrue(titles.contains("Água e cama"))
            XCTAssertTrue(titles.contains("Dormir"))
        }
        XCTAssertEqual(r.slots.first { $0.title == "Água e cama" }?.start, 490)
    }
    func testCollisionIsPushedToNextFreeTime() {
        var a = typical
        a.activities.append(PlanBlock(title: "Leitura", start: 600, duration: 20, days: [2]))
        let r = PlanBuilder.build(a)
        noOverlaps(r.slots)
        // Trabalho vai de 09:00 a 12:00 e o almoço até 12:45; a leitura vai para depois.
        XCTAssertEqual(r.slots.first { $0.title == "Leitura" }?.start, 765)
        XCTAssertEqual(r.slots.first { $0.title == "Almoço" }?.start, 720)
    }
    func testLongWorkIsSplitAroundLunch() {
        var a = typical
        a.activities = [PlanBlock(title: "Trabalho", start: 540, duration: 480, days: Array(2...6))]
        let r = PlanBuilder.build(a)
        noOverlaps(r.slots)
        let work = r.slots.filter { $0.title == "Trabalho" }.map { [$0.start, $0.start + $0.duration] }
        XCTAssertEqual(work, [[540, 720], [765, 1020]])
        XCTAssertEqual(r.slots.first { $0.title == "Almoço" }?.start, 720)
    }
    func testBlockThatDoesNotFitIsReported() {
        var a = typical
        a.activities.append(PlanBlock(title: "Maratona de série", start: 1380, duration: 180, days: [3]))
        let r = PlanBuilder.build(a)
        XCTAssertEqual(r.conflicts, ["Maratona de série"])
        noOverlaps(r.slots)
    }
    func testWeekendScheduleIsSeparate() {
        var a = typical
        a.weekendWake = 10 * 60; a.weekendSleep = 23 * 60 + 59
        let r = PlanBuilder.build(a)
        noOverlaps(r.slots)
        let wakes = r.slots.filter { $0.title == "Água e cama" }
        XCTAssertEqual(Set(wakes.map(\.start)), [490, 600])
        XCTAssertEqual(wakes.first { $0.start == 600 }?.days, [1, 7])
    }
    func testSleepAfterMidnightMovesToNextDay() {
        var a = LifePlanAnswers()
        a.wake = 9 * 60; a.sleep = 30
        let r = PlanBuilder.build(a)
        noOverlaps(r.slots)
        XCTAssertEqual(r.slots.first { $0.title == "Dormir" }?.days, Array(1...7))
        XCTAssertEqual(r.slots.first { $0.title == "Dormir" }?.start, 30)
    }
    func testHabitsAreDedupedAndClamped() {
        var a = typical
        a.habits = [HabitChoice(name: "Leitura", unit: "páginas", goal: 10, area: 2),
                    HabitChoice(name: "leitura", goal: 5),
                    HabitChoice(name: "Água", goal: 99_999, area: 9, days: [0, 8]),
                    HabitChoice(name: "  ")]
        let h = PlanBuilder.habits(a)
        XCTAssertEqual(h.filter { $0.name.lowercased() == "leitura" }.count, 1)
        let water = h.first { $0.name == "Água" }!
        XCTAssertEqual(water.goal, 1000)
        XCTAssertEqual(water.area, 5)
        XCTAssertEqual(water.weekdays, Array(1...7))
        XCTAssertEqual(h.first { $0.name == "Alimentação" }?.goal, 2)
    }
    /// A IA pode omitir campos opcionais; o decodificador preenche padrões.
    func testDecodesPartialJSON() throws {
        let json = #"{"wake":420,"sleep":1380,"meals":[{"title":"Almoço","start":720,"duration":40}],"activities":[],"goals":[{"area":5,"text":"Juntar reserva","current":2,"target":6}],"habits":[{"name":"Leitura","goal":10}],"notes":""}"#
        let a = try JSONDecoder().decode(LifePlanAnswers.self, from: Data(json.utf8))
        XCTAssertEqual(a.meals.first?.days, Array(1...7))
        XCTAssertEqual(a.habits.first?.unit, "vez")
        XCTAssertNil(a.weekendWake)
        XCTAssertEqual(PlanBuilder.minutes("07:30"), 450)
        XCTAssertNil(PlanBuilder.minutes("25:00"))
    }
}
extension LifePlanTests {
    func testActivitiesBecomeHabitsOnTheirDays() {
        var a = typical
        a.habits = [HabitChoice(name: "Academia", goal: 1, area: 1, days: [2, 4, 6])]
        let h = PlanBuilder.habits(a)
        let work = h.first { $0.name == "Trabalho" }
        XCTAssertEqual(work?.weekdays, Array(2...6))
        XCTAssertEqual(work?.symbol, "briefcase.fill")
        XCTAssertEqual(h.filter { $0.name == "Academia" }.count, 1)   // não duplica o que já é hábito
    }
}

extension LifePlanTests {
    /// Pediu academia às 14:30: fica às 14:30 (não é empurrada para o fim do trabalho) e o trabalho se divide em volta.
    func testPinnedTimeStaysWhereThePersonAsked() {
        var a = LifePlanAnswers()
        a.wake = 360; a.sleep = 1380
        a.meals = [PlanBlock(title: "Almoço", start: 720, duration: 45, days: Array(1...7))]
        a.activities = [PlanBlock(title: "Trabalho", start: 570, duration: 360, days: Array(2...6)),
                        PlanBlock(title: "Academia", start: 870, duration: 60, days: Array(2...6), pinned: true)]
        let slots = PlanBuilder.build(a).slots
        XCTAssertEqual(slots.first { $0.title == "Academia" }?.start, 870)
        let work = slots.filter { $0.title == "Trabalho" }
        XCTAssertFalse(work.contains { $0.start >= 870 && $0.start < 930 })
        XCTAssertFalse(work.contains { $0.start < 870 && $0.start + $0.duration > 870 })
    }
}
