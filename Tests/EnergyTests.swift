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
        // Perder gordura sem exercício: 2090 − 500 = 1590 (o déficit inteiro; piso só em 1500).
        let cut = try XCTUnwrap(Energy.plan(sex: .male, weightKg: 72, heightCm: 178, age: 19, activity: .moderate, goal: .loseFat))
        XCTAssertEqual(cut.kcal, 1590)
        XCTAssertEqual(cut.protein, 130)         // 1,8 g/kg
        let low = try XCTUnwrap(Energy.plan(sex: .female, weightKg: 50, heightCm: 155, age: 40, activity: .sedentary, goal: .loseFat))
        XCTAssertGreaterThanOrEqual(low.kcal, 1200)
    }

    func testDailyGoalByScience() {
        // 91 kg, 178 cm, 22 anos, perder gordura, ~700 kcal/dia de exercício na semana:
        // gasto 2300 + 700 = 3000; ritmo normal −500 (≈0,45 kg/semana, 0,5% do peso) → 2500 kcal.
        let p = Energy.plan(sex: .male, weightKg: 91, heightCm: 178, age: 22, activity: .high, goal: .loseFat)!
        let week = Energy.dailyGoal(p, weightKg: 91, avgExercise: 700)
        XCTAssertEqual(week.kcal, 2500)
        XCTAssertEqual(week.protein, 164)        // 1,8 g/kg
        XCTAssertEqual(week.fat, 73)             // 0,8 g/kg
        XCTAssertEqual(week.carbs, 297)          // ≈ 3,3 g/kg, faixa de treino moderado (3–5 g/kg)
        // Semana sem exercício: 2300 − 500 = 1800 (o déficit escolhido vale de verdade).
        XCTAssertEqual(Energy.dailyGoal(p, weightKg: 91, avgExercise: 0).kcal, 1800)
        // Ritmo rápido: 3440 − 600 = 2840.
        let big = NutritionPlanData(bmr: 2200, tdee: 2640, kcal: 0, protein: 0, fat: 0, carbs: 0, goal: .loseFat, pace: .fast)
        XCTAssertEqual(Energy.dailyGoal(big, weightKg: 150, avgExercise: 800).kcal, 2840)
    }

    func testLossPaces() {
        // 🐢 400 / 🐕 500 / 🐇 600 kcal de déficit sobre o gasto com exercício (3000).
        let kcal = LossPace.allCases.map { pace in
            Energy.dailyGoal(Energy.plan(sex: .male, weightKg: 91, heightCm: 178, age: 22, activity: .high, goal: .loseFat, pace: pace)!, weightKg: 91, avgExercise: 700).kcal
        }
        XCTAssertEqual(kcal, [2600, 2500, 2400])
        XCTAssertEqual(LossPace.fast.kgPerWeek, 0.545, accuracy: 0.01)
        // Mulher pequena sem exercício: déficit limitado a 25% e nunca abaixo de 1200 nem da TMB.
        let small = Energy.plan(sex: .female, weightKg: 50, heightCm: 155, age: 40, activity: .sedentary, goal: .loseFat, pace: .fast)!
        XCTAssertGreaterThanOrEqual(small.kcal, max(1200, small.bmr - 5))
        // Manter não tem déficit.
        let keep = Energy.plan(sex: .male, weightKg: 91, heightCm: 178, age: 22, activity: .high, goal: .maintain, pace: .fast)!
        XCTAssertNil(keep.pace)
        XCTAssertEqual(keep.kcal, keep.tdee)
    }

    func testGoalFollowsCurrentWeightAndManualAdjust() {
        // 91 kg → 85 kg: TMB −60 (Mifflin, 10 kcal/kg), gasto sem exercício 2300 → 2230.
        let p = Energy.plan(sex: .male, weightKg: 91, heightCm: 178, age: 22, activity: .high, goal: .loseFat)!
        let now = p.updated(weightKg: 85)
        XCTAssertEqual(now.bmr, p.bmr - 60)
        XCTAssertEqual(now.tdee, 2230)
        XCTAssertEqual(Energy.dailyGoal(now, weightKg: 85, avgExercise: 300).kcal, 2030)  // 2230 + 300 − 500
        // Ajuste fino de −200 entra todo dia; limitado a ±300.
        var adj = p; adj.extra = -200
        XCTAssertEqual(Energy.dailyGoal(adj, weightKg: 91, avgExercise: 300).kcal, 1900)  // 2300 + 300 − 500 − 200
        adj.extra = -900
        XCTAssertEqual(Energy.dailyGoal(adj, weightKg: 91, avgExercise: 300).kcal, 1800)
        // Piso de segurança.
        XCTAssertEqual(Energy.dailyGoal(adj, weightKg: 91, avgExercise: 0).kcal, 1500)
    }

    func testMacrosAlwaysFitTheGoal() {
        // Pessoa pesada com meta baixa: proteína + gordura não estouram a meta.
        let m = Energy.macros(1330, weightKg: 120, goal: .loseFat)
        XCTAssertLessThanOrEqual(m.protein * 4 + m.fat * 9, 1330)
        XCTAssertGreaterThan(m.carbs, 0)
        // Recalcular com peso novo corrige a TMB.
        let p = Energy.plan(sex: .male, weightKg: 91, heightCm: 178, age: 22, activity: .high, goal: .loseFat)!
        XCTAssertEqual(p.recalculated(weightKg: 85).bmr, p.bmr - 60)
    }
}
