import XCTest
@testable import Core

final class LifeAreasTests: XCTestCase {
    func testMeasuredMovesSlowlyAndExtrasCount() {
        var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "America/Sao_Paulo")!
        let start = Date(timeIntervalSince1970: 1_796_000_000)
        var db = Database()
        db.baseline = [5, 5, 5, 5, 5, 5]
        db.first = start
        let gym = Habit(name: "Academia", symbol: "", unit: "treino", goal: 1, area: 1)
        db.habits = [gym]
        for d in 0..<10 {
            let date = cal.date(byAdding: .day, value: d, to: start)!
            db.days[Database.key(date, cal)] = Day(plan: [gym], entries: [Entry(habit: gym.id, time: date)])
        }
        let end = cal.date(byAdding: .day, value: 9, to: start)!
        let v = LifeAreas.measured(db, until: end, calendar: cal)
        XCTAssertGreaterThan(v[1], 5.5, "cumprir a meta de saúde sobe a nota")
        XCTAssertLessThan(v[1], 7, "mas devagar (10 dias não chegam a 7)")
        XCTAssertEqual(v[0], 5, accuracy: 0.001, "área sem metas não muda")
        db.extras = [ExtraActivity(date: end, title: "Balada", minutes: 300, points: 0, effects: [0.5, -0.6, 0, 0, 0.6, -0.2])]
        let w = LifeAreas.measured(db, until: end, calendar: cal)
        XCTAssertGreaterThan(w[0], v[0]); XCTAssertLessThan(w[1], v[1]); XCTAssertGreaterThan(w[4], v[4])
        db.extras?.append(ExtraActivity(date: end, title: "Surf", minutes: 120, points: 12, effects: [0.3, 0.5, 0, 0, 0, 0]))
        db.extras?.append(ExtraActivity(date: end, title: "Futebol", minutes: 90, points: 15, effects: [0.3, 0.6, 0, 0, 0.3, 0]))
        XCTAssertEqual(LifeAreas.bonus(db.extras ?? [], on: end, calendar: cal), 20, "bônus limitado a 20 por dia")
    }
}
