import XCTest
@testable import Core

final class DailyScoreTests: XCTestCase {
    var cal: Calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "America/Sao_Paulo")!; return c }()
    lazy var day0: Date = cal.date(from: DateComponents(year: 2026, month: 12, day: 2))! // quarta
    let wake = Habit(name: "Acordar", symbol: "", unit: "registro", goal: 1, area: 3, strictTime: true)
    let read = Habit(name: "Leitura", symbol: "", unit: "páginas", goal: 10, area: 2)
    let gym = Habit(name: "Academia", symbol: "", unit: "treino", goal: 1, area: 1, weight: 2)
    let coffee = Habit(name: "Café", symbol: "", unit: "porções", goal: 4, area: 1, limit: true)
    lazy var slots = [Slot(title: "Água e cama", start: 490, duration: 10, days: Array(1...7))] // 08:10

    func at(_ h: Int, _ m: Int, plus days: Int = 0) -> Date {
        cal.date(byAdding: .minute, value: h * 60 + m, to: cal.date(byAdding: .day, value: days, to: day0)!)!
    }
    func rec(_ h: Habit, _ q: Int, _ time: Date) -> Entry { Entry(habit: h.id, time: time, quantity: q, loggedAt: time) }
    func rec(_ h: Habit, _ time: Date) -> Entry { rec(h, 1, time) }

    func testEveryoneMaxesAt100WhateverThePlanSize() {
        let small = Day(plan: [read], entries: [rec(read, 10, at(9, 0))])
        let big = Day(plan: [wake, read, gym, coffee], entries: [rec(wake, at(8, 5)), rec(read, 10, at(20, 0)), rec(gym, at(18, 0))])
        XCTAssertEqual(DailyScore.score(day: small, date: day0, slots: slots, calendar: cal).points, 100)
        XCTAssertEqual(DailyScore.score(day: big, date: day0, slots: slots, calendar: cal).points, 100)
    }
    func testWeightsAndPartialProgress() {
        // Leitura peso 1 com 5/10 e academia peso 2 feita: (0,5 + 2) / 3 = 83.
        let d = Day(plan: [read, gym], entries: [rec(read, 5, at(9, 0)), rec(gym, at(18, 0))])
        XCTAssertEqual(DailyScore.score(day: d, date: day0, slots: slots, calendar: cal).points, 83)
    }
    func testWakeUpPunctuality() {
        func points(_ h: Int, _ m: Int) -> Int { DailyScore.score(day: Day(plan: [wake], entries: [rec(wake, at(h, m))]), date: day0, slots: slots, calendar: cal).points }
        XCTAssertEqual(points(7, 30), 100)  // acordou antes
        XCTAssertEqual(points(8, 40), 100)  // dentro de 30 min
        XCTAssertEqual(points(9, 30), 50)   // atrasado
        XCTAssertEqual(points(10, 20), 0)   // muito atrasado
        XCTAssertFalse(DailyScore.canRegister(wake, day: day0, now: at(10, 20), slots: slots, calendar: cal))
        XCTAssertTrue(DailyScore.canRegister(wake, day: day0, now: at(8, 30), slots: slots, calendar: cal))
        XCTAssertTrue(DailyScore.canRegister(read, day: day0, now: at(23, 0), slots: slots, calendar: cal))
    }
    func testEditedTimeDoesNotChangePunctuality() {
        var e = rec(wake, at(10, 20))
        e.time = at(8, 10) // pessoa editou o horário depois
        XCTAssertEqual(DailyScore.score(day: Day(plan: [wake], entries: [e]), date: day0, slots: slots, calendar: cal).points, 0)
    }
    func testLateRegistrationOfPastDayIgnored() {
        let ok = rec(read, 10, at(11, 59, plus: 1))
        let late = rec(read, 10, at(12, 1, plus: 1))
        XCTAssertEqual(DailyScore.score(day: Day(plan: [read], entries: [ok]), date: day0, slots: slots, calendar: cal).points, 100)
        XCTAssertEqual(DailyScore.score(day: Day(plan: [read], entries: [late]), date: day0, slots: slots, calendar: cal).points, 0)
        XCTAssertFalse(DailyScore.canRegister(read, day: day0, now: at(12, 1, plus: 1), slots: slots, calendar: cal))
    }
    func testLimitHabitsDoNotGivePointsAndReducedModeIsCapped() {
        let onlyCoffee = Day(plan: [coffee], entries: [rec(coffee, at(9, 0))])
        XCTAssertEqual(DailyScore.score(day: onlyCoffee, date: day0, slots: slots, calendar: cal).possible, 0)
        var reduced = Day(plan: [read], entries: [rec(read, 5, at(9, 0))])
        reduced.reduced = true
        let r = DailyScore.score(day: reduced, date: day0, slots: slots, calendar: cal)
        XCTAssertEqual(r.points, 70)
        XCTAssertEqual(r.possible, 70)
    }
    func testWeekAndWinners() {
        let week = DailyScore.week(containing: day0, calendar: cal)
        XCTAssertEqual(week.count, 7)
        XCTAssertEqual(cal.component(.weekday, from: week[0]), 1)
        XCTAssertEqual(DailyScore.winners(["arthur": 610, "theo": 610, "ana": 400]), ["arthur", "theo"])
        XCTAssertEqual(DailyScore.winners(["arthur": 0]), [])
    }
}

final class CompetitionScoreTests: XCTestCase {
    func testSmallPlanCannotReachHundredAndCareWeighsLess() {
        let wake = Habit(name: "Acordar", symbol: "", unit: "registro", goal: 1, area: 3)
        let skin = Habit(name: "Cuidados com a pele", symbol: "", unit: "vez", goal: 1, area: 1)
        let run = Habit(name: "Corrida", symbol: "", unit: "feito", goal: 1, area: 1)
        let t = Date(timeIntervalSince1970: 1_796_000_000)
        func e(_ h: Habit) -> Entry { Entry(habit: h.id, time: t, loggedAt: t) }
        // Plano pequeno (3 metas): fez tudo, mas o mínimo de 20 pesos limita.
        let small = Day(plan: [wake, skin, run], entries: [e(wake), e(skin), e(run)])
        XCTAssertEqual(DailyScore.score(day: small, date: t, slots: [], rules: .competition).points, 28) // (2+0,5+3)/20
        // Acordar + corrida vale mais que acordar + pele.
        let a = DailyScore.score(day: Day(plan: [wake, skin, run], entries: [e(wake), e(run)]), date: t, slots: [], rules: .competition).points
        let b = DailyScore.score(day: Day(plan: [wake, skin, run], entries: [e(wake), e(skin)]), date: t, slots: [], rules: .competition).points
        XCTAssertGreaterThan(a, b)
        XCTAssertEqual(DailyScore.categoryWeight(skin), 0.5)
        XCTAssertEqual(DailyScore.categoryWeight(run), 3)
    }
}
