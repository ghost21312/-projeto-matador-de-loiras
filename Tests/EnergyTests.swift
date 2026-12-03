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
        XCTAssertEqual(gain.kcal, 2370)          // +275 (≈0,25 kg/semana)
        XCTAssertEqual(gain.protein, 115)        // 1,6 g/kg
        let total = gain.protein * 4 + gain.fat * 9 + gain.carbs * 4
        XCTAssertLessThan(abs(total - gain.kcal), 15)
        // Perder gordura sem exercício: 2090 − 396 (5,5 × 72) = 1694 → nunca abaixo da TMB (1743).
        let cut = try XCTUnwrap(Energy.plan(sex: .male, weightKg: 72, heightCm: 178, age: 19, activity: .moderate, goal: .loseFat))
        XCTAssertEqual(cut.kcal, 1740)
        XCTAssertEqual(cut.protein, 130)         // 1,8 g/kg
        let low = try XCTUnwrap(Energy.plan(sex: .female, weightKg: 50, heightCm: 155, age: 40, activity: .sedentary, goal: .loseFat))
        XCTAssertGreaterThanOrEqual(low.kcal, 1200)
    }

    func testDailyGoalByScience() {
        // 91 kg, 178 cm, 22 anos, perder gordura, ~700 kcal/dia de exercício na semana:
        // gasto 2300 + 700 = 3000; déficit 5,5 × 91 ≈ 500 (≈0,5% do peso/semana) → 2500 kcal.
        let p = Energy.plan(sex: .male, weightKg: 91, heightCm: 178, age: 22, activity: .high, goal: .loseFat)!
        let week = Energy.dailyGoal(p, weightKg: 91, avgExercise: 700)
        XCTAssertEqual(week.kcal, 2500)
        XCTAssertEqual(week.protein, 164)        // 1,8 g/kg
        XCTAssertEqual(week.fat, 73)             // 0,8 g/kg
        XCTAssertEqual(week.carbs, 297)          // ≈ 3,3 g/kg, faixa de treino moderado (3–5 g/kg)
        // Semana sem exercício: não fica abaixo da TMB (1918).
        XCTAssertEqual(Energy.dailyGoal(p, weightKg: 91, avgExercise: 0).kcal, 1920)
        // Déficit nunca passa de 750 kcal.
        let big = NutritionPlanData(bmr: 2200, tdee: 2640, kcal: 0, protein: 0, fat: 0, carbs: 0, goal: .loseFat)
        XCTAssertEqual(Energy.dailyGoal(big, weightKg: 150, avgExercise: 800).kcal, 2690)
    }
}
