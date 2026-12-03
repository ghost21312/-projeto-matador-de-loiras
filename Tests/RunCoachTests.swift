import XCTest
@testable import Core

final class RunCoachTests: XCTestCase {
    let cal: Calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "America/Sao_Paulo")!; return c }()

    func testHardSessionsStayAwayFromLongRunAndEachOther() {
        // Seg, Ter, Qua, Qui, Sex, Sáb, Dom — longão no domingo.
        let k = RunCoach.layout(runDays: [1, 2, 3, 4, 5, 6, 7], longDay: 1, goal: .k10)
        XCTAssertEqual(k[1], .long)
        let hard = k.filter { $0.value.hard }.map(\.key)
        XCTAssertEqual(hard.count, 2)
        for d in hard { XCTAssertGreaterThanOrEqual(RunCoach.gap(d, 1), 2) }
        XCTAssertGreaterThanOrEqual(RunCoach.gap(hard[0], hard[1]), 2)
        XCTAssertEqual(k[2], .recovery)   // segunda depois do longão
    }

    func testThreeDaysHasOneQualityOneLong() {
        let k = RunCoach.layout(runDays: [3, 5, 7], longDay: 7, goal: .k5)
        XCTAssertEqual(k.values.filter(\.hard).count, 1)
        XCTAssertEqual(k[7], .long)
    }

    func testPacesFromFiveK() {
        let p = RunCoach.Paces(fiveKSeconds: 25 * 60)   // 5:00/km
        XCTAssertEqual(p.fiveK, 300, accuracy: 0.1)
        XCTAssertGreaterThan(p.easy, p.tempo)
        XCTAssertGreaterThan(p.tempo, p.interval)
        XCTAssertEqual(RunCoach.clock(p.easy), "6:15")
    }

    func testEstimateUsesBestRecentEffort() {
        let now = Date()
        let runs = [RunRecord(start: now.addingTimeInterval(-86400), end: now, duration: 30 * 60, distance: 5000, points: [], splits: [], elevationGain: 0),
                    RunRecord(start: now.addingTimeInterval(-2 * 86400), end: now, duration: 17 * 60, distance: 3000, points: [], splits: [], elevationGain: 0)]
        let t = RunCoach.estimate5K(runs, now: now)!
        XCTAssertLessThan(t, 30 * 60)   // os 3 km rápidos projetam um 5 km melhor que 30 min
        XCTAssertGreaterThan(t, 29 * 60)
    }

    func testPlanProgressesAndDeloads() {
        let start = cal.date(from: DateComponents(year: 2026, month: 12, day: 7))!   // segunda
        let plan = RunCoachPlan(goal: .k10, start: start, weeks: 10, runDays: [2, 4, 7], longDay: 7, fiveK: 27 * 60)
        let s = RunCoach.plan(plan, fiveK: plan.fiveK, calendar: cal)
        XCTAssertEqual(s.count, 30)
        let longs = s.filter { $0.kind == .long }.map(\.km)
        XCTAssertLessThan(longs[0], longs[2])
        XCTAssertLessThan(longs[3], longs[2])          // semana 4 é mais leve
        XCTAssertLessThan(longs[9], longs[8])          // polimento na última
        XCTAssertTrue(s.contains { $0.kind == .test })  // teste na última semana
        let tiros = s.first { $0.kind == .intervals }!
        XCTAssertEqual(tiros.segments.first?.part, .warmup)
        XCTAssertEqual(tiros.segments.last?.part, .cooldown)
    }

    func testLegDayTurnsHardIntoEasy() {
        let p = RunCoach.Paces(fiveKSeconds: 25 * 60)
        let s = RunCoach.session(kind: .intervals, goal: .hybrid, week: 2, weeks: 8, paces: p, date: Date(), calendar: cal)
        let a = RunCoach.adapt(s, legsYesterday: true, notFeelingWell: false, fiveK: 25 * 60, goal: .hybrid, weeks: 8, calendar: cal)
        XCTAssertEqual(a.kind, .easy)
        XCTAssertNotNil(a.note)
        let b = RunCoach.adapt(s, legsYesterday: false, notFeelingWell: true, fiveK: 25 * 60, goal: .hybrid, weeks: 8, calendar: cal)
        XCTAssertEqual(b.kind, .recovery)
    }

    func testRunWalkEndsWithThirtyMinutes() {
        let p = RunCoach.Paces(fiveKSeconds: 35 * 60)
        let last = RunCoach.session(kind: .runWalk, goal: .start, week: 8, weeks: 8, paces: p, date: Date(), calendar: cal)
        XCTAssertEqual(last.segments.count, 1)
        XCTAssertEqual(last.segments[0].seconds, 1800)
    }
}
