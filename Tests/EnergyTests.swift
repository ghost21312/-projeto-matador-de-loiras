import XCTest
@testable import Core

final class EnergyTests: XCTestCase {
    func testMifflinStJeor() {
        // Homem, 72 kg, 178 cm, 19 anos: 10·72 + 6,25·178 − 5·19 + 5 = 1742,5 → 1743.
        XCTAssertEqual(Energy.bmr(sex: .male, weightKg: 72, heightCm: 178, age: 19), 1743)
        // Mulher, 60 kg, 165 cm, 30 anos: 600 + 1031,25 − 150 − 161 = 1320,25 → 1320.
        XCTAssertEqual(Energy.bmr(sex: .female, weightKg: 60, heightCm: 165, age: 30), 1320)
        XCTAssertNil(Energy.bmr(sex: .male, weightKg: 0, heightCm: 178, age: 19))
    }
    func testGoalsAdjustAndMacrosAddUp() throws {
        let gain = try XCTUnwrap(Energy.plan(sex: .male, weightKg: 72, heightCm: 178, age: 19, activity: .moderate, goal: .gainMuscle))
        XCTAssertEqual(gain.tdee, 2090)          // 1743 × 1,2 (sem exercício) = 2091,6
        XCTAssertEqual(gain.kcal, 2370)          // +275 (0,25 kg/semana)
        let total = gain.protein * 4 + gain.fat * 9 + gain.carbs * 4
        XCTAssertLessThan(abs(total - gain.kcal), 15)
        let cut = try XCTUnwrap(Energy.plan(sex: .male, weightKg: 72, heightCm: 178, age: 19, activity: .moderate, goal: .loseFat))
        XCTAssertEqual(cut.kcal, 1540)           // 2091,6 − 550
        // Nunca abaixo do piso de segurança.
        let low = try XCTUnwrap(Energy.plan(sex: .female, weightKg: 50, heightCm: 155, age: 40, activity: .sedentary, goal: .loseFat))
        XCTAssertGreaterThanOrEqual(low.kcal, 1200)
    }

    func testDailyGoalLikeMyFitnessPal() {
        // 91 kg, 178 cm, 22 anos, perder 0,5 kg/semana: base 2300 − 550 = 1750; com 870 kcal de exercício no dia = 2620.
        let p = Energy.plan(sex: .male, weightKg: 91, heightCm: 178, age: 22, activity: .high, goal: .loseFat)!
        XCTAssertEqual(p.kcal, 1750)
        let rest = Energy.dailyGoal(p, exercise: 0)
        XCTAssertEqual(rest.kcal, 1750)
        let day = Energy.dailyGoal(p, exercise: 870)
        XCTAssertEqual(day.kcal, 2620)
        // 50% carboidratos, 20% proteína, 30% gordura.
        XCTAssertEqual(day.carbs, 328)
        XCTAssertEqual(day.protein, 131)
        XCTAssertEqual(day.fat, 87)
        XCTAssertEqual(Energy.dailyGoal(p, exercise: 9000).kcal, 3250) // exercício limitado a 1500/dia
    }
}
