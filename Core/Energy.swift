import Foundation

// MARK: - Gasto energético e metas de nutrição (mesma lógica do MyFitnessPal)
// TMB: Mifflin–St Jeor (Mifflin et al., Am J Clin Nutr 1990) — a mesma equação que o MyFitnessPal usa.
// Base do dia = TMB × 1,2 (dia a dia sem exercício, o "sedentário").
// Objetivo por semana, como no MyFitnessPal: perder 0,5 kg/sem = −550 kcal/dia; recomposição −275 (0,25 kg/sem);
// ganhar 0,25 kg/sem = +275; manter 0. Piso: 1500 kcal (homens/TMB ≥ 1500) ou 1200.
// Exercício registrado no dia SOMA na meta daquele dia (100%), como o MyFitnessPal faz.
// Macros padrão do MyFitnessPal: 50% carboidratos, 20% proteína, 30% gordura (das calorias do dia).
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
    /// Refaz a meta pela regra do MyFitnessPal (base sem exercício + objetivo semanal; macros 50/20/30).
    func recalculated() -> NutritionPlanData {
        let base = Double(bmr) * Energy.restFactor
        let kcal = max(Energy.floor(bmr: bmr), base + Double(goal.kcalDelta))
        let m = Energy.macros(kcal)
        return NutritionPlanData(bmr: bmr, tdee: Energy.round10(base), kcal: Energy.round10(kcal), protein: m.protein, fat: m.fat, carbs: m.carbs, goal: goal)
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
    /// Macros padrão do MyFitnessPal: 50% carboidratos, 20% proteína, 30% gordura.
    static func macros(_ kcal: Double) -> (protein: Int, fat: Int, carbs: Int) {
        (Int((kcal * 0.20 / 4).rounded()), Int((kcal * 0.30 / 9).rounded()), Int((kcal * 0.50 / 4).rounded()))
    }
    /// `activity` fica guardado como informação; o exercício entra no dia em que é feito (dailyGoal).
    static func plan(sex: Sex, weightKg: Double, heightCm: Double, age: Int, activity: ActivityLevel, goal: BodyGoal) -> NutritionPlanData? {
        guard let bmr = bmr(sex: sex, weightKg: weightKg, heightCm: heightCm, age: age) else { return nil }
        let tdee = Double(bmr) * restFactor
        let kcal = max(floor(bmr: bmr), tdee + Double(goal.kcalDelta))
        let m = macros(Double(round10(kcal)))
        return NutritionPlanData(bmr: bmr, tdee: round10(tdee), kcal: round10(kcal), protein: m.protein, fat: m.fat, carbs: m.carbs, goal: goal)
    }
    /// Meta do dia, como no MyFitnessPal: base sem exercício + objetivo semanal + exercício registrado NESSE dia.
    /// Os macros acompanham a meta do dia (50/20/30). Exercício limitado a 1500 kcal/dia contra registros absurdos.
    static func dailyGoal(_ p: NutritionPlanData, exercise: Double) -> (kcal: Int, protein: Int, fat: Int, carbs: Int) {
        let base = max(floor(bmr: p.bmr), Double(p.tdee) + Double(p.goal.kcalDelta))
        let kcal = Double(round10(base + max(0, min(exercise, 1500))))
        let m = macros(kcal)
        return (Int(kcal), m.protein, m.fat, m.carbs)
    }
}
