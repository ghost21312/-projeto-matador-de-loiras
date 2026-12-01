import XCTest
@testable import Core

final class LeagueTests: XCTestCase {
    let rules = LeagueRules()
    let me = UUID()
    let week = "2026-11-30" // segunda-feira

    func task(_ title: String, _ area: LeagueArea, _ minutes: Double, _ target: Int) -> LeagueTask {
        LeagueTask(title: title, area: area, minutesPerUnit: minutes, unit: "x", weeklyTarget: target)
    }
    lazy var balanced: LeaguePlan = {
        LeaguePlan(member: me, weekStart: week, tasks: [
            task("Academia", .corpo, 90, 4), task("Leitura", .mente, 2, 70), task("Trabalho", .trabalho, 60, 15),
            task("Comunicação", .social, 15, 5), task("Interação", .social, 20, 5), task("Pele", .cuidado, 5, 7)])
    }()
    /// Registro feito no próprio dia, às 20:00 (horário de Brasília).
    func event(_ t: LeagueTask, _ day: String, _ amount: Int = 1, at: Date? = nil) -> LeagueEvent {
        let cal = LeagueEngine.calendar(rules)
        let time = at ?? cal.date(byAdding: .hour, value: 20, to: LeagueEngine.date(day, cal)!)!
        return LeagueEvent(member: me, task: t.id, day: day, amount: amount, recordedAt: time)
    }
    func complete(_ plan: LeaguePlan, fraction: Double = 1) -> [LeagueEvent] {
        plan.tasks.map { event($0, "2026-12-01", Int((Double($0.weeklyTarget) * fraction).rounded())) }
    }

    func testBalancedPlanFullyDoneScoresMax() {
        let s = LeagueEngine.score(plan: balanced, events: complete(balanced), rules: rules)
        XCTAssertEqual(s.points, 1000)
        XCTAssertEqual(s.ceiling, 1000)
    }
    func testEasyPlanCannotWin() {
        let easy = LeaguePlan(member: me, weekStart: week, tasks: [task("Água", .cuidado, 1, 42), task("Cama", .cuidado, 3, 7), task("1 página", .mente, 2, 7)])
        let s = LeagueEngine.score(plan: easy, events: complete(easy), rules: rules)
        XCTAssertLessThan(s.points, 60)
        XCTAssertEqual(s.points, s.ceiling)
    }
    func testSingleAreaIsCappedAtAreaShare() {
        let work = LeaguePlan(member: me, weekStart: week, tasks: [task("Trabalho", .trabalho, 60, 50)])
        XCTAssertEqual(LeagueEngine.score(plan: work, events: complete(work), rules: rules).points, 400)
    }
    func testOverPlanningGivesNoAdvantage() {
        var big = balanced
        big.tasks = big.tasks.map { var t = $0; t.weeklyTarget *= 2; return t }
        XCTAssertEqual(LeagueEngine.score(plan: big, events: complete(big), rules: rules).points, 1000)
        XCTAssertEqual(LeagueEngine.score(plan: big, events: complete(big, fraction: 0.5), rules: rules).points, 500)
    }
    func testExtraBeyondTargetDoesNotCount() {
        let plan = balanced
        var events = complete(plan, fraction: 0.5)
        events.append(event(plan.tasks[0], "2026-12-02", 50))
        let capped = LeagueEngine.score(plan: plan, events: events, rules: rules)
        XCTAssertEqual(capped.done[plan.tasks[0].id], 4)
        XCTAssertLessThan(capped.points, 1000)
    }
    func testDeadlineIsNoonNextDay() {
        let t = balanced.tasks[0]
        let limit = LeagueEngine.deadline(day: "2026-12-01", rules: rules)!
        let onTime = event(t, "2026-12-01", at: limit)
        let late = event(t, "2026-12-01", at: limit.addingTimeInterval(1))
        XCTAssertEqual(LeagueEngine.score(plan: balanced, events: [onTime], rules: rules).done[t.id], 1)
        XCTAssertEqual(LeagueEngine.score(plan: balanced, events: [late], rules: rules).done[t.id], 0)
        // 12:00 de 2 de dezembro em Brasília = 15:00 UTC.
        XCTAssertEqual(limit, ISO8601DateFormatter().date(from: "2026-12-02T15:00:00Z"))
    }
    func testOutsideWeekVoidedAndOtherMembersIgnored() {
        let t = balanced.tasks[0]
        var voided = event(t, "2026-12-01"); voided.voided = true
        var other = event(t, "2026-12-01"); other.member = UUID()
        let events = [event(t, "2026-12-07"), event(t, "2026-11-29"), voided, other]
        XCTAssertEqual(LeagueEngine.score(plan: balanced, events: events, rules: rules).points, 0)
    }
    func testUndoAndNegativeClamp() {
        let t = balanced.tasks[0]
        XCTAssertEqual(LeagueEngine.score(plan: balanced, events: [event(t, "2026-12-01", 2), event(t, "2026-12-01", -1)], rules: rules).done[t.id], 1)
        XCTAssertEqual(LeagueEngine.score(plan: balanced, events: [event(t, "2026-12-01", -3)], rules: rules).points, 0)
    }
    func testInflatedMinutesAreCapped() {
        var plan = balanced
        plan.tasks[1].minutesPerUnit = 10_000
        XCTAssertEqual(plan.tasks[1].unitLoad(rules), rules.maxMinutesPerUnit * LeagueArea.mente.intensity)
        plan.tasks[1].weeklyTarget = 1_000_000
        XCTAssertEqual(plan.tasks[1].target(rules), rules.maxWeeklyTarget)
    }
    /// Propriedades: limite 0…1000, ordem irrelevante, registrar nunca diminui pontos.
    func testPropertiesOnRandomWeeks() {
        var rng = SystemRandomNumberGenerator()
        let days = LeagueEngine.days(weekStart: week, rules: rules)
        for _ in 0..<300 {
            let plan = LeaguePlan(member: me, weekStart: week, tasks: (0..<Int.random(in: 1...8, using: &rng)).map { _ in
                task("t", LeagueArea.allCases.randomElement(using: &rng)!, Double.random(in: 1...200, using: &rng), Int.random(in: 1...60, using: &rng))
            })
            var events: [LeagueEvent] = []
            var last = 0
            for _ in 0..<Int.random(in: 0...40, using: &rng) {
                events.append(event(plan.tasks.randomElement(using: &rng)!, days.randomElement(using: &rng)!, Int.random(in: 1...5, using: &rng)))
                let s = LeagueEngine.score(plan: plan, events: events, rules: rules)
                XCTAssertTrue((0...1000).contains(s.points))
                XCTAssertLessThanOrEqual(s.points, s.ceiling)
                XCTAssertGreaterThanOrEqual(s.points, last)
                last = s.points
            }
            XCTAssertEqual(LeagueEngine.score(plan: plan, events: events.shuffled(using: &rng), rules: rules).points, last)
        }
    }
    func testRankingSharesTies() {
        let a = UUID(), b = UUID(), c = UUID(), d = UUID()
        let r = LeagueEngine.ranking([a: 800, b: 950, c: 800, d: 300])
        XCTAssertEqual(r.map(\.points), [950, 800, 800, 300])
        XCTAssertEqual(r.map(\.rank), [1, 2, 2, 4])
    }
    func testLevels() {
        XCTAssertEqual(LeagueEngine.level(xp: 0).level, 1)
        XCTAssertEqual(LeagueEngine.level(xp: 249).level, 1)
        XCTAssertEqual(LeagueEngine.level(xp: 250).level, 2)
        XCTAssertEqual(LeagueEngine.level(xp: 1000).level, 3)
    }
}
