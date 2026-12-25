import Foundation

// MARK: - Gasto energético e metas de nutrição (base científica, em g/kg e pela carga de treino)
// TMB: Mifflin–St Jeor (Mifflin et al., Am J Clin Nutr 1990; a mais precisa para adultos segundo Frankenfield et al., JADA 2005).
// Gasto total = TMB × 1,2 (dia a dia) + média diária do exercício dos últimos 7 dias (estável; não muda no meio do dia).
// Déficit para perder gordura: ≈ 0,5% do peso por semana (5,5 kcal × kg por dia), entre 300 e 750 kcal e no máximo 25% do gasto.
//   Perder 0,5–1%/sem preserva massa magra; mais rápido aumenta a perda de músculo (Helms et al., JISSN 2014; Garthe et al., IJSNEM 2011).
//   Piso fixo 1500/1200 kcal. Recomposição: metade do déficit. Ganhar massa: +275 kcal (≈0,25 kg/sem; Iraki et al., Sports 2019).
// Macros por kg de peso (consenso ACSM/AND/DC, Thomas et al., Med Sci Sports Exerc 2016; Morton et al., BJSM 2018):
//   proteína 1,8 g/kg em déficit/recomposição e 1,6 g/kg nos demais (faixa eficaz 1,6–2,2);
//   gordura 0,8 g/kg, nunca abaixo de 20% das calorias (hormônios e vitaminas lipossolúveis);
//   carboidrato completa o resto — com treino diário costuma ficar em 3–5 g/kg, a faixa indicada para treino moderado.
enum Sex: String, Codable, CaseIterable { case male, female
    var label: String { self == .male ? "Masculino" : "Feminino" }
    var constant: Double { self == .male ? 5 : -161 }
}

enum ActivityLevel: String, Codable, CaseIterable {
    case sedentary, light, moderate, high, veryHigh
    var factor: Double {
        switch self { case .sedentary: 1.2; case .light: 1.375; case .moderate: 1.55; case .high: 1.725; case .veryHigh: 1.9 }
    }
    var label: String {
        switch self {
        case .sedentary: "Sedentário"; case .light: "Leve (1–3 treinos/sem)"; case .moderate: "Moderado (3–5 treinos/sem)"
        case .high: "Alto (6–7 treinos/sem)"; case .veryHigh: "Muito alto (treino + trabalho físico)"
        }
    }
}

enum BodyGoal: String, Codable, CaseIterable {
    case loseFat, gainMuscle, recomposition, maintain, conditioning
    var label: String {
        switch self {
        case .loseFat: "Perder gordura"; case .gainMuscle: "Ganhar massa muscular"; case .recomposition: "Recomposição corporal"
        case .maintain: "Manter peso"; case .conditioning: "Melhorar condicionamento"
        }
    }
    var adjustment: Double {
        switch self { case .loseFat: -0.20; case .gainMuscle: 0.10; case .recomposition: -0.10; case .maintain, .conditioning: 0 }
    }
    /// Ajuste em kcal sobre o gasto sem exercício (0,5 kg/semana ≈ 550 kcal/dia, como no MyFitnessPal).
    var kcalDelta: Int {
        switch self { case .loseFat: -550; case .gainMuscle: 275; case .recomposition: -275; case .maintain, .conditioning: 0 }
    }
    /// Texto curto do que o objetivo faz com as calorias.
    var planDetail: String {
        switch self {
        case .loseFat: "Déficit de 400 a 600 kcal/dia (você escolhe o ritmo)"
        case .gainMuscle: "Superávit de ≈ 275 kcal/dia (≈ 0,25 kg/semana)"
        case .recomposition: "Déficit leve de 250 kcal/dia"
        case .maintain, .conditioning: "Calorias de manutenção"
        }
    }
    var proteinPerKg: Double { self == .loseFat || self == .recomposition ? 1.8 : 1.6 }
    init?(label: String) { guard let g = Self.allCases.first(where: { $0.label == label }) else { return nil }; self = g }
}

/// Ritmo para perder gordura (déficit diário sobre o gasto). 500 kcal/dia ≈ 0,45 kg/semana (MyFitnessPal);
/// para quem pesa 60–120 kg, 400–600 fica dentro de 0,5–1% do peso por semana (Helms et al., 2014).
enum LossPace: String, Codable, CaseIterable {
    case slow, normal, fast
    var kcal: Int { switch self { case .slow: 400; case .normal: 500; case .fast: 600 } }
    var emoji: String { switch self { case .slow: "🐢"; case .normal: "🐕"; case .fast: "🐇" } }
    var label: String { switch self { case .slow: "Leve"; case .normal: "Normal"; case .fast: "Rápido" } }
    /// kg por semana: 7700 kcal ≈ 1 kg de gordura.
    var kgPerWeek: Double { Double(kcal) * 7 / 7700 }
}

struct NutritionPlanData: Codable, Equatable {
    var bmr: Int
    var tdee: Int
    var kcal: Int
    var protein: Int
    var fat: Int
    var carbs: Int
    var goal: BodyGoal
    /// Peso usado no cálculo (kg). Planos antigos não têm: o app usa o peso do perfil.
    var weight: Double? = nil
    /// Ritmo escolhido para perder gordura (planos antigos: normal).
    var pace: LossPace? = nil
    /// Ajuste fino da pessoa (−300…+300 kcal), somado à meta de todo dia.
    var extra: Int? = nil
    var adjustment: Int { kcal - tdee }
}

extension NutritionPlanData {
    /// Mesmo plano com o peso de hoje: a TMB de Mifflin muda 10 kcal por kg, e o gasto sem exercício acompanha.
    func updated(weightKg kg: Double) -> NutritionPlanData {
        guard let w = weight, (25...350).contains(kg), abs(kg - w) >= 0.1 else { return self }
        var p = self
        p.bmr = max(800, bmr + Int((10 * (kg - w)).rounded()))
        p.tdee = Energy.round10(Double(p.bmr) * Energy.restFactor)
        p.weight = kg
        return p
    }
    /// Refaz o plano pela regra atual (sem exercício; o exercício entra na meta do dia).
    func recalculated(weightKg: Double? = nil) -> NutritionPlanData {
        let kg = weightKg ?? weight ?? Double(protein) / 2.0
        let base = updated(weightKg: kg)
        let d = Energy.dailyGoal(base, weightKg: kg, avgExercise: 0)
        return NutritionPlanData(bmr: base.bmr, tdee: base.tdee, kcal: d.kcal, protein: d.protein, fat: d.fat, carbs: d.carbs, goal: goal, weight: kg, pace: pace, extra: extra)
    }
}

enum Energy {
    static func bmr(sex: Sex, weightKg: Double, heightCm: Double, age: Int) -> Int? {
        guard (25...350).contains(weightKg), (100...250).contains(heightCm), (14...100).contains(age) else { return nil }
        return Int((10 * weightKg + 6.25 * heightCm - 5 * Double(age) + sex.constant).rounded())
    }
    /// Gasto "só existindo": TMB + movimento do dia a dia, sem exercício.
    static let restFactor = 1.2
    static func floor(bmr: Int) -> Double { bmr >= 1500 ? 1500 : 1200 }
    static func round10(_ x: Double) -> Int { Int((x / 10).rounded()) * 10 }
    /// Macros por kg: proteína 1,8 (déficit) ou 1,6 g/kg; gordura 0,8 g/kg (mín. 20% das kcal); carboidrato = resto.
    static func macros(_ kcal: Double, weightKg kg: Double, goal: BodyGoal) -> (protein: Int, fat: Int, carbs: Int) {
        // Proteína e gordura nunca passam juntas de 80% das kcal (pessoas pesadas com meta baixa): sobra carbo e os macros fecham.
        let protein = min(goal.proteinPerKg * kg, kcal * 0.45 / 4)
        let fat = min(max(0.8 * kg, kcal * 0.20 / 9), kcal * 0.35 / 9)
        let carbs = max(0, (kcal - protein * 4 - fat * 9) / 4)
        return (Int(protein.rounded()), Int(fat.rounded()), Int(carbs.rounded()))
    }
    /// Déficit (negativo) ou superávit do objetivo para este gasto total e peso.
    /// Déficit do ritmo escolhido, limitado a 25% do gasto (pessoas pequenas não passam de ~1%/semana).
    static func adjustment(_ goal: BodyGoal, pace: LossPace? = nil, weightKg kg: Double, total: Double) -> Double {
        let cut = min(Double((pace ?? .normal).kcal), total * 0.25)
        switch goal {
        case .loseFat: return -cut
        case .recomposition: return -min(250, cut)
        case .gainMuscle: return 275
        case .maintain, .conditioning: return 0
        }
    }
    static func plan(sex: Sex, weightKg: Double, heightCm: Double, age: Int, activity: ActivityLevel, goal: BodyGoal, pace: LossPace? = nil) -> NutritionPlanData? {
        guard let bmr = bmr(sex: sex, weightKg: weightKg, heightCm: heightCm, age: age) else { return nil }
        let base = NutritionPlanData(bmr: bmr, tdee: round10(Double(bmr) * restFactor), kcal: 0, protein: 0, fat: 0, carbs: 0, goal: goal, weight: weightKg, pace: goal == .loseFat ? (pace ?? .normal) : nil)
        let d = dailyGoal(base, weightKg: weightKg, avgExercise: 0)
        return NutritionPlanData(bmr: bmr, tdee: base.tdee, kcal: d.kcal, protein: d.protein, fat: d.fat, carbs: d.carbs, goal: goal, weight: weightKg, pace: base.pace)
    }
    /// Meta do dia: gasto sem exercício + média diária de exercício dos últimos 7 dias + ajuste do objetivo + ajuste fino da pessoa.
    /// Piso fixo de segurança (1500 se a TMB passa de 1500, senão 1200). Ficar abaixo da TMB com o déficit é normal e esperado:
    /// a TMB é só o repouso, o gasto real é maior. O antigo piso na TMB comia o déficit (−500 virava −390).
    static func dailyGoal(_ p: NutritionPlanData, weightKg kg: Double, avgExercise: Double) -> (kcal: Int, protein: Int, fat: Int, carbs: Int) {
        let total = Double(p.tdee) + max(0, min(avgExercise, 1200))
        let target = total + adjustment(p.goal, pace: p.pace, weightKg: kg, total: total) + Double(max(-300, min(p.extra ?? 0, 300)))
        let kcal = Double(round10(max(floor(bmr: p.bmr), target)))
        let m = macros(kcal, weightKg: kg, goal: p.goal)
        return (Int(kcal), m.protein, m.fat, m.carbs)
    }
}
