import SwiftUI

enum NutritionRecalc {
    /// Marcado quando a pessoa refaz o cálculo (ou já fez o onboarding com a regra nova).
    static let apologyKey = "mdl.nutritionApology.v1"
}

/// Escolha do ritmo para perder gordura: 🐢 400 · 🐕 500 · 🐇 600 kcal de déficit por dia.
struct PacePicker: View {
    @Binding var pace: LossPace
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Em que ritmo?").font(.headline)
            HStack(spacing: 10) {
                ForEach(LossPace.allCases, id: \.self) { p in
                    Button { pace = p } label: {
                        VStack(spacing: 4) {
                            Text(p.emoji).font(.system(size: 34))
                            Text(p.label).font(.subheadline.weight(.semibold)).foregroundStyle(ink)
                            Text("−\(p.kcal) kcal").font(.caption.weight(.medium)).foregroundStyle(accent)
                            Text("≈ " + String(format: "%.2f", p.kgPerWeek).replacingOccurrences(of: ".", with: ",") + " kg/sem").font(.caption2).foregroundStyle(muted)
                        }
                        .frame(maxWidth: .infinity).padding(.vertical, 12)
                        .background(pace == p ? mint.opacity(0.6) : .white, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(pace == p ? accent : .black.opacity(0.06), lineWidth: pace == p ? 2 : 1))
                    }
                    .buttonStyle(PressScale())
                    .sensoryFeedback(.selection, trigger: pace == p)
                    .accessibilityIdentifier("pace." + p.rawValue)
                }
            }
            Text("Os três são seguros: perder 0,5–1% do peso por semana preserva músculo (Helms et al., 2014). O app nunca deixa a meta abaixo de 1500 kcal (1200 para corpos menores).")
                .font(.caption2).foregroundStyle(muted)
        }
    }
}

/// Aviso do erro da meta antiga + botão para refazer.
struct NutritionApologyCard: View {
    var redo: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Desculpa, errei sua meta", systemImage: "exclamationmark.bubble.fill").font(.headline).foregroundStyle(.orange)
            Text("A meta anterior ficou baixa demais e com pouco carboidrato para quem treina. Refiz as contas com base em estudos — confirme seus dados para corrigir.")
                .font(.subheadline).foregroundStyle(ink).lineLimit(3).fixedSize(horizontal: false, vertical: true)
            Button(action: redo) { Text("Refazer cálculo").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 6) }
                .buttonStyle(.borderedProminent).tint(accent)
                .accessibilityIdentifier("nutrition.redo")
        }.panel(Color.orange.opacity(0.10))
    }
}

/// Mini-onboarding só da nutrição: sexo, idade, altura, peso, objetivo e ritmo.
struct NutritionRecalcSheet: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var sex: Sex = .male
    @State private var age = ""
    @State private var height = ""
    @State private var weight = ""
    @State private var goal: BodyGoal = .loseFat
    @State private var pace: LossPace = .normal
    private func num(_ s: String) -> Double? { Double(s.replacingOccurrences(of: ",", with: ".")) }
    private var plan: NutritionPlanData? {
        guard let a = Int(age), let h = num(height), let w = num(weight) else { return nil }
        return Energy.plan(sex: sex, weightKg: w, heightCm: h, age: a, activity: .moderate, goal: goal, pace: pace)
    }
    private var avgExercise: Double { ExerciseEnergy.dailyAverage(store.db, before: .now) }
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    QuestionHeader(title: "Vamos refazer sua meta", subtitle: "Leva 20 segundos. Usamos a mesma fórmula do MyFitnessPal (Mifflin–St Jeor) com o seu exercício real.")
                    HStack { ForEach(Sex.allCases, id: \.self) { s in Chip(title: s.label, selected: sex == s) { sex = s } } }
                    HStack(spacing: 10) {
                        field("Idade", $age, "anos", .numberPad)
                        field("Altura", $height, "cm", .numberPad)
                        field("Peso", $weight, "kg", .decimalPad)
                    }
                    Text("Objetivo").font(.headline)
                    ForEach(BodyGoal.allCases, id: \.self) { g in
                        OptionCard(title: g.label, detail: g.planDetail, selected: goal == g) { goal = g }
                    }
                    if goal == .loseFat { PacePicker(pace: $pace) }
                    if let plan { result(plan) }
                }.padding()
            }
            .background(paper)
            .navigationTitle("Refazer cálculo").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Agora não") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Salvar") { save() }.disabled(plan == nil).accessibilityIdentifier("nutrition.save") }
            }
        }
        .onAppear(perform: load)
    }
    private func field(_ title: String, _ text: Binding<String>, _ unit: String, _ kb: UIKeyboardType) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption).foregroundStyle(muted)
            HStack(spacing: 4) { TextField(title, text: text).keyboardType(kb).font(.title3.weight(.semibold)); Text(unit).font(.caption).foregroundStyle(muted) }
        }.padding(12).background(.white, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
    @ViewBuilder private func result(_ p: NutritionPlanData) -> some View {
        let kg = p.weight ?? 70
        let rest = Energy.dailyGoal(p, weightKg: kg, avgExercise: 0)
        let week = Energy.dailyGoal(p, weightKg: kg, avgExercise: avgExercise)
        VStack(alignment: .leading, spacing: 8) {
            Text("Sua nova meta").font(.headline)
            row("Metabolismo basal", "\(p.bmr) kcal")
            row("Gasto só existindo (×1,2)", "\(p.tdee) kcal")
            if avgExercise >= 50 { row("+ média de exercício da semana", "\(Int(avgExercise.rounded())) kcal") }
            Divider()
            row("Meta de hoje", "\(week.kcal) kcal", bold: true)
            if avgExercise >= 50 { row("Em semana sem treino", "\(rest.kcal) kcal") }
            Text("Proteína \(week.protein) g · Carbo \(week.carbs) g · Gordura \(week.fat) g")
                .font(.subheadline.weight(.medium)).foregroundStyle(accent)
            Text("Proteína 1,6–1,8 g/kg (ISSN; Morton et al., 2018), gordura ≥ 0,8 g/kg e o resto em carboidrato, dentro dos 3–5 g/kg do ACSM para quem treina. É estimativa: se o peso não mudar em 2–3 semanas, ajuste.")
                .font(.caption2).foregroundStyle(muted)
        }.panel()
    }
    private func row(_ l: String, _ v: String, bold: Bool = false) -> some View {
        HStack { Text(l).foregroundStyle(bold ? ink : muted); Spacer(); Text(v).fontWeight(bold ? .bold : .regular) }.font(.subheadline)
    }
    private func load() {
        let pr = store.db.profile
        age = pr.age; height = pr.height; weight = pr.weight
        if let g = store.db.nutritionPlan?.goal ?? BodyGoal(label: pr.objective) { goal = g }
        if let p = store.db.nutritionPlan?.pace { pace = p }
        // Sexo não é salvo: deduz pela TMB do plano antigo quando possível.
        if let p = store.db.nutritionPlan, let a = Int(age), let h = num(height), let w = num(weight),
           let f = Energy.bmr(sex: .female, weightKg: w, heightCm: h, age: a), let m = Energy.bmr(sex: .male, weightKg: w, heightCm: h, age: a) {
            sex = abs(p.bmr - f) < abs(p.bmr - m) ? .female : .male
        }
    }
    private func save() {
        guard let p = plan else { return }
        store.save { db in
            db.profile.age = age; db.profile.height = height; db.profile.weight = weight
            db.profile.objective = goal.label
            var p = p
            // Mantém o ajuste fino que a pessoa tinha escolhido.
            if let extra = db.nutritionPlan?.extra { p.extra = extra; p.kcal += extra }
            db.nutritionPlan = p
            db.kcalGoal = Double(p.kcal)
            db.kcalManual = nil
        }
        guard store.issue == nil else { return }
        UserDefaults.standard.set(true, forKey: NutritionRecalc.apologyKey)
        dismiss()
    }
}
