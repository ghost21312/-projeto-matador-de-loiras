import Foundation

// MARK: - Gasto energético e metas de nutrição
// TMB: Mifflin–St Jeor (Mifflin et al., Am J Clin Nutr 1990), apontada como a equação mais precisa para
// adultos na revisão de Frankenfield et al. (J Am Diet Assoc 2005).
// Gasto total (TDEE) = TMB × fator de atividade (valores usuais 1,2 a 1,9).
// Objetivo: perder gordura −20% (déficit moderado, perda gradual preserva massa magra; Helms et al. 2014);
// ganhar massa +10% (superávit moderado para limitar ganho de gordura; Iraki et al. 2019);
// recomposição −10%; manter/condicionamento = TDEE. Nunca abaixo da TMB.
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

enum Energy {
    static func bmr(sex: Sex, weightKg: Double, heightCm: Double, age: Int) -> Int? {
        guard (25...350).contains(weightKg), (100...250).contains(heightCm), (14...100).contains(age) else { return nil }
        return Int((10 * weightKg + 6.25 * heightCm - 5 * Double(age) + sex.constant).rounded())
    }
    static func plan(sex: Sex, weightKg: Double, heightCm: Double, age: Int, activity: ActivityLevel, goal: BodyGoal) -> NutritionPlanData? {
        guard let bmr = bmr(sex: sex, weightKg: weightKg, heightCm: heightCm, age: age) else { return nil }
        let tdee = Double(bmr) * activity.factor
        let kcal = max(Double(bmr), tdee * (1 + goal.adjustment))
        let protein = goal.proteinPerKg * weightKg
        let fat = kcal * 0.25 / 9
        let carbs = max(0, (kcal - protein * 4 - fat * 9) / 4)
        func round10(_ x: Double) -> Int { Int((x / 10).rounded()) * 10 }
        return NutritionPlanData(bmr: bmr, tdee: round10(tdee), kcal: round10(kcal), protein: Int(protein.rounded()),
                                 fat: Int(fat.rounded()), carbs: Int(carbs.rounded()), goal: goal)
    }
}
