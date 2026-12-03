import Foundation

// MARK: - Gasto energético e metas de nutrição
// TMB: Mifflin–St Jeor (Mifflin et al., Am J Clin Nutr 1990), apontada como a equação mais precisa para
// adultos na revisão de Frankenfield et al. (J Am Diet Assoc 2005).
// Base: gasto "só existindo" = TMB × 1,2. Meta do dia (1.0.21): base + 75% da média de exercício dos 7 dias − déficit (ver dailyGoal).
// Nunca abaixo da TMB.
// Perder gordura: −600 kcal (≈0,5 kg/semana, faixa usual de 500–750; NIH/NIDDK);
// recomposição −300; ganhar massa +300 (superávit moderado; Iraki et al. 2019); manter = base.
// Piso de segurança: 1500 kcal (TMB ≥ 1500) ou 1200 kcal.
// Proteína 1,6–2,2 g/kg (Morton et al., Br J Sports Med 2018); usamos 2,0 em déficit e 1,8 nos demais.
// Gordura 25% das calorias; carboidratos completam o restante.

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
    /// Ajuste em kcal sobre o gasto sem exercício.
    var kcalDelta: Int {
        switch self { case .loseFat: -600; case .gainMuscle: 300; case .recomposition: -300; case .maintain, .conditioning: 0 }
    }
    var proteinPerKg: Double { self == .loseFat || self == .recomposition ? 2.0 : 1.8 }
    init?(label: String) { guard let g = Self.allCases.first(where: { $0.label == label }) else { return nil }; self = g }
}

struct NutritionPlanData: Codable, Equatable {
    var bmr: Int
    var tdee: Int
    var kcal: Int
    var protein: Int
    var fat: Int
    var carbs: Int
    var goal: BodyGoal
    var adjustment: Int { kcal - tdee }
}

extension NutritionPlanData {
    /// Refaz a meta pela regra nova (gasto sem exercício + ajuste do objetivo). Proteína em g fica igual.
    func recalculated() -> NutritionPlanData {
        let base = Double(bmr) * Energy.restFactor
        let kcal = max(Energy.floor(bmr: bmr), base + Double(goal.kcalDelta))
        let fat = kcal * 0.25 / 9
        let carbs = max(0, (kcal - Double(protein) * 4 - fat * 9) / 4)
        return NutritionPlanData(bmr: bmr, tdee: Energy.round10(base), kcal: Energy.round10(kcal), protein: protein, fat: Int(fat.rounded()), carbs: Int(carbs.rounded()), goal: goal)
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
    /// `activity` fica guardado como informação, mas não muda a meta: o exercício é contado à parte.
    static func plan(sex: Sex, weightKg: Double, heightCm: Double, age: Int, activity: ActivityLevel, goal: BodyGoal) -> NutritionPlanData? {
        guard let bmr = bmr(sex: sex, weightKg: weightKg, heightCm: heightCm, age: age) else { return nil }
        let tdee = Double(bmr) * restFactor
        let kcal = max(floor(bmr: bmr), tdee + Double(goal.kcalDelta))
        let protein = goal.proteinPerKg * weightKg
        let fat = kcal * 0.25 / 9
        let carbs = max(0, (kcal - protein * 4 - fat * 9) / 4)
        return NutritionPlanData(bmr: bmr, tdee: round10(tdee), kcal: round10(kcal), protein: Int(protein.rounded()),
                                 fat: Int(fat.rounded()), carbs: Int(carbs.rounded()), goal: goal)
    }

    /// Meta do dia (1.0.21): gasto sem exercício + 75% da média diária de exercício dos últimos 7 dias + ajuste do objetivo.
    /// Por quê: com treino quase todo dia, ignorar o exercício deixava o déficit real em 1.200+ kcal (abaixo da TMB),
    /// rápido demais para manter massa magra (perda segura ≈ 0,5–1% do peso por semana; Helms et al., JISSN 2014).
    /// Só 75% do exercício conta porque relógios e fórmulas costumam superestimar o gasto. Média de 7 dias deixa a meta estável.
    /// Nunca abaixo da TMB.
    static func dailyGoal(_ p: NutritionPlanData, avgExercise: Double) -> (kcal: Int, protein: Int, fat: Int, carbs: Int) {
        let exercise = 0.75 * max(0, min(avgExercise, 1200))
        let kcal = max(Double(p.bmr), Swift.max(floor(bmr: p.bmr), Double(p.tdee) + exercise + Double(p.goal.kcalDelta)))
        let fat = kcal * 0.25 / 9
        let carbs = max(0, (kcal - Double(p.protein) * 4 - fat * 9) / 4)
        return (round10(kcal), p.protein, Int(fat.rounded()), Int(carbs.rounded()))
    }
}
