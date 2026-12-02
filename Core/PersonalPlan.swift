import Foundation

// MARK: - Ajustes pessoais aplicados uma vez (sem refazer o onboarding)
enum PersonalPlan {
    static func isArthur(_ name: String) -> Bool {
        FoodSearch.normalize(name).split(separator: " ").first == "arthur"
    }

    /// Rotina combinada: acorda 6:00, corrida 6:30–7:30 todo dia, café da manhã 7:45, leitura 8:30 (10 páginas), o resto da manhã a partir de 9:30,
    /// almoço 12:00, academia 15:30 seg a sex,
    /// água todo dia, abdômen na segunda e investir uma vez por semana.
    static func arthur(_ original: LifePlanAnswers) -> LifePlanAnswers {
        var a = original
        a.wake = 6 * 60
        a.weekendWake = nil
        func has(_ title: String, _ key: String) -> Bool { FoodSearch.normalize(title).contains(key) }
        a.activities.removeAll { has($0.title, "corr") || has($0.title, "invest") || has($0.title, "banho") || has($0.title, "leitura") }
        a.activities.append(PlanBlock(title: "Corrida", start: 6 * 60 + 30, duration: 60, days: Array(1...7)))
        // Leitura de 8:30 às 9:30; o que começava entre 6:00 e 9:30 (ex.: trabalho) passa para 9:30, mantendo o fim.
        for i in a.activities.indices where !has(a.activities[i].title, "corr") && (6 * 60..<9 * 60 + 30).contains(a.activities[i].start) {
            let end = a.activities[i].start + a.activities[i].duration
            a.activities[i].start = 9 * 60 + 30
            a.activities[i].duration = max(30, end - a.activities[i].start)
        }
        a.activities.append(PlanBlock(title: "Leitura", start: 8 * 60 + 30, duration: 60, days: Array(1...7)))
        // Academia sempre às 15:30, de segunda a sexta.
        for i in a.activities.indices where has(a.activities[i].title, "academia") || has(a.activities[i].title, "treino") || has(a.activities[i].title, "muscula") {
            a.activities[i].days = Array(2...6); a.activities[i].start = 15 * 60 + 30
        }
        if !a.activities.contains(where: { has($0.title, "academia") || has($0.title, "treino") || has($0.title, "muscula") }) {
            a.activities.append(PlanBlock(title: "Academia", start: 15 * 60 + 30, duration: 90, days: Array(2...6)))
        }
        // Café da manhã depois da corrida.
        for i in a.meals.indices where (has(a.meals[i].title, "cafe") || has(a.meals[i].title, "manha")) && a.meals[i].start < 7 * 60 + 45 {
            a.meals[i].start = 7 * 60 + 45; a.meals[i].duration = min(a.meals[i].duration, 30)
        }
        if let i = a.meals.firstIndex(where: { has($0.title, "almo") }) { a.meals[i].start = 12 * 60 }
        else { a.meals.append(PlanBlock(title: "Almoço", start: 12 * 60, duration: 45, days: Array(1...7))) }

        a.habits.removeAll { has($0.name, "invest") || has($0.name, "agua") || has($0.name, "abdom") || has($0.name, "corr") || has($0.name, "leitura") }
        a.habits.append(HabitChoice(name: "Leitura", symbol: "book.fill", unit: "páginas", goal: 10, area: 2))
        if let i = a.habits.firstIndex(where: { has($0.name, "academia") }) { a.habits[i].days = Array(2...6) }
        else { a.habits.insert(HabitChoice(name: "Academia", symbol: "dumbbell.fill", unit: "treino", goal: 1, area: 1, days: Array(2...6)), at: 0) }
        a.habits.append(HabitChoice(name: "Água", symbol: "drop.fill", unit: "copos", goal: 6, area: 1))
        a.habits.append(HabitChoice(name: "Abdômen", symbol: "figure.core.training", unit: "treino", goal: 1, area: 1, days: [2]))
        a.habits.append(HabitChoice(name: "Investir", symbol: "chart.line.uptrend.xyaxis", unit: "feito", goal: 1, area: 5, days: [7]))
        return a
    }

    /// Hábitos novos do plano mantendo id, peso e áreas dos que já existiam (os registros continuam valendo).
    /// Os antigos que não vêm do plano (ex.: café, autocuidado desativado) ficam como estavam.
    static func merge(old: [Habit], new: [Habit]) -> [Habit] {
        var result: [Habit] = []
        for var h in new {
            if let o = old.first(where: { FoodSearch.normalize($0.name) == FoodSearch.normalize(h.name) }) {
                h.id = o.id; h.weight = o.weight; h.secondaryAreas = o.secondaryAreas; h.originalName = o.originalName
                // Desligado pela pessoa continua desligado quando a rotina é refeita.
                h.enabled = o.enabled
                if h.symbol == "checkmark.circle" { h.symbol = o.symbol }
            }
            result.append(h)
        }
        for o in old where !result.contains(where: { $0.id == o.id || FoodSearch.normalize($0.name) == FoodSearch.normalize(o.name) }) {
            // Atividade antiga "feito" que saiu do plano (ex.: investir diário) não fica duplicada.
            if o.unit == "feito" && o.enabled { continue }
            result.append(o)
        }
        return result
    }

    /// Investir/finanças não é diário: vira uma vez por semana (sábado).
    static func weeklyInvest(_ habits: [Habit]) -> [Habit] {
        habits.map { h in
            var h = h
            if FoodSearch.normalize(h.name).contains("invest") && h.weekdays.count > 1 { h.weekdays = [7] }
            return h
        }
    }

    /// Treino de Push feito em 2 de dezembro de 2026 (cargas informadas pelo Arthur).
    static func arthurPushLog(start: Date, info: (String) -> ExerciseInfo?) -> Workout {
        let push = SplitTemplate.arthurRoutines[0]
        let weights: [String: Double] = ["Incline_Dumbbell_Press": 16, "Seated_Dumbbell_Press": 12, "Machine_Shoulder_Military_Press": 20, "Front_Dumbbell_Raise": 5]
        let done = ["Incline_Dumbbell_Press", "Cable_Crossover", "Low_Cable_Crossover", "Seated_Dumbbell_Press", "Front_Dumbbell_Raise",
                    "Machine_Shoulder_Military_Press", "Triceps_Pushdown", "Cable_Rope_Overhead_Triceps_Extension"]
        var w = TrainingMath.start(push, info: info, at: start)
        w.exercises = w.exercises.filter { done.contains($0.exercise) }.map { e in
            var e = e
            e.sets = (0..<3).map { k in WorkoutSet(weight: weights[e.exercise], reps: 12, done: true, doneAt: start.addingTimeInterval(Double(k) * 120)) }
            return e
        }
        w.end = start.addingTimeInterval(75 * 60)
        return w
    }
}
