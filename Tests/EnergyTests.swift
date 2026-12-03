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
        XCTAssertEqual(gain.kcal, 2390)          // +300
        XCTAssertEqual(gain.protein, 130)        // 1,8 g/kg
        let total = gain.protein * 4 + gain.fat * 9 + gain.carbs * 4
        XCTAssertLessThan(abs(total - gain.kcal), 15)
        let cut = try XCTUnwrap(Energy.plan(sex: .male, weightKg: 72, heightCm: 178, age: 19, activity: .moderate, goal: .loseFat))
        XCTAssertEqual(cut.kcal, 1500)           // 2091,6 − 600 = 1491,6 → piso de 1500
        XCTAssertEqual(cut.protein, 144)         // 2,0 g/kg
        // Nunca abaixo do piso de segurança.
        let low = try XCTUnwrap(Energy.plan(sex: .female, weightKg: 50, heightCm: 155, age: 40, activity: .sedentary, goal: .loseFat))
        XCTAssertGreaterThanOrEqual(low.kcal, 1200)
        // Atividade não muda a meta (exercício é gasto extra).
        let active = try XCTUnwrap(Energy.plan(sex: .male, weightKg: 90, heightCm: 185, age: 25, activity: .veryHigh, goal: .loseFat))
        let still = try XCTUnwrap(Energy.plan(sex: .male, weightKg: 90, heightCm: 185, age: 25, activity: .sedentary, goal: .loseFat))
        XCTAssertEqual(active.kcal, still.kcal)
        XCTAssertEqual(still.kcal, still.tdee - 600)
    }

    func testDailyGoalCountsAverageExerciseAndNeverGoesBelowBMR() {
        // 91 kg, 178 cm, 22 anos, perder gordura: TMB 1918, base 2300, meta antiga 1700 (abaixo da TMB).
        let p = Energy.plan(sex: .male, weightKg: 91, heightCm: 178, age: 22, activity: .high, goal: .loseFat)!
        XCTAssertEqual(p.kcal, 1700)
        let rest = Energy.dailyGoal(p, avgExercise: 0)
        XCTAssertEqual(rest.kcal, 1920)            // sem exercício: não fica abaixo da TMB
        let active = Energy.dailyGoal(p, avgExercise: 700)
        XCTAssertEqual(active.kcal, 2230)          // 2300 + 525 − 600
        XCTAssertEqual(active.protein, p.protein)
        XCTAssertEqual(Energy.dailyGoal(p, avgExercise: 5000).kcal, 2600) // exercício limitado a 1200/dia
    }
}
