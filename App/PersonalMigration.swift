import Foundation

/// Ajustes aplicados uma vez ao abrir a versão nova (sem refazer o onboarding).
enum PersonalMigration {
    /// Devolve true se mudou algo.
    static func run(_ db: inout Database) -> Bool {
        let defaults = UserDefaults.standard
        var changed = false
        // 1.0.8: investir não é diário.
        if !defaults.bool(forKey: "mdl.investWeekly") {
            let fixed = PersonalPlan.weeklyInvest(db.habits)
            if fixed != db.habits { db.habits = fixed; refreshToday(&db); changed = true }
            if var plan = db.lifePlan {
                for i in plan.habits.indices where FoodSearch.normalize(plan.habits[i].name).contains("invest") { plan.habits[i].days = [7] }
                db.lifePlan = plan
            }
            defaults.set(true, forKey: "mdl.investWeekly")
        }
        // 1.0.8: rotina e treino do Arthur.
        if PersonalPlan.isArthur(db.profile.name), !defaults.bool(forKey: "mdl.arthur.v3") {
            let first = !defaults.bool(forKey: "mdl.arthur.v1")
            if let original = db.lifePlan {
                let a = PersonalPlan.arthur(original)
                let built = PlanBuilder.build(a)
                db.lifePlan = a
                let oldSlots = db.slots
                // Compromissos que a pessoa marcou (corte, médico…) nunca são apagados.
                let generated = Set((PlanBuilder.build(original).slots + built.slots).map(\.title))
                let mine = oldSlots.filter { $0.onlyDate != nil || !generated.contains($0.title) }
                db.slots = mine + built.slots.map { s in
                    var s = s
                    let old = oldSlots.first { $0.title == s.title && $0.start == s.start }
                    s.remind = old?.remind ?? (s.title != "Banho e higiene")
                    s.leadMinutes = old?.leadMinutes
                    if FoodSearch.normalize(s.title).contains("corr") { s.alarm = true; s.remind = true }
                    else { s.alarm = old?.alarm }
                    return s
                }
                db.habits = PersonalPlan.merge(old: db.habits, new: built.habits)
                var notify = db.notify ?? NotifyPrefs()
                notify.wakeAlarm = true
                db.notify = notify
                refreshToday(&db)
            }
            if first {
            var t = db.training ?? TrainingData()
            t.split = SplitTemplate.arthur.title
            t.routines = SplitTemplate.arthurRoutines
            var c = DateComponents(); c.year = 2026; c.month = 12; c.day = 2; c.hour = 18
            if let start = Calendar.current.date(from: c), start < .now,
               !t.workouts.contains(where: { Calendar.current.isDate($0.start, inSameDayAs: start) && $0.routine == "Push" }) {
                t.workouts.append(PersonalPlan.arthurPushLog(start: start, info: ExerciseDB.info))
            }
            db.training = t
            }
            defaults.set(true, forKey: "mdl.arthur.v1")
            defaults.set(true, forKey: "mdl.arthur.v2")
            defaults.set(true, forKey: "mdl.arthur.v3")
            changed = true
        }
        // 1.0.21: meta automática que acompanha o exercício. Só fica fixa quem digitou um valor bem diferente do plano.
        if !defaults.bool(forKey: "mdl.energy.v3") {
            if let k = db.kcalGoal, let p = db.nutritionPlan, abs(Int(k) - p.kcal) > 300 { db.kcalManual = true }
            // Regra nova: déficit ≈ 0,5% do peso/semana sobre o gasto real e macros por kg (ACSM).
            if let p = db.nutritionPlan {
                let kg = Double(db.profile.weight.replacingOccurrences(of: ",", with: "."))
                db.nutritionPlan = p.recalculated(weightKg: kg)
                if db.kcalManual != true { db.kcalGoal = Double(db.nutritionPlan?.kcal ?? p.kcal) }
            }
            defaults.set(true, forKey: "mdl.energy.v3")
            changed = true
        }
        // 1.0.20: tira o que o Arthur pediu (deslocamentos da academia e o "Teste") e horários repetidos iguais.
        if !defaults.bool(forKey: "mdl.cleanup.v1") {
            let names = ["Ir andando para academia", "Voltar da academia", "Teste"]
            let present = names.filter { name in db.slots.contains { FoodSearch.normalize($0.title) == FoodSearch.normalize(name) } || db.habits.contains { FoodSearch.normalize($0.name) == FoodSearch.normalize(name) } }
            if !present.isEmpty { remove(present, from: &db) }
            var seen = Set<String>()
            db.slots = db.slots.filter { s in seen.insert(s.stableKey + "|" + s.days.map(String.init).joined(separator: ",") + "|" + (s.onlyDate.map { Database.key($0, .current) } ?? "")).inserted }
            defaults.set(true, forKey: "mdl.cleanup.v1")
            changed = true
        }
        // 1.0.20: meta da dieta = gasto sem exercício + ajuste do objetivo (exercício vira gasto extra).
        if !defaults.bool(forKey: "mdl.energy.v2"), let old = db.nutritionPlan {
            let new = old.recalculated()
            let custom = Int(db.kcalGoal ?? Double(old.kcal)) - old.kcal
            db.nutritionPlan = new
            db.kcalGoal = Double(max(1200, new.kcal + max(-300, min(300, custom))))
            defaults.set(true, forKey: "mdl.energy.v2")
            changed = true
        }
        // 1.0.19: compromissos de um dia só (corte, médico…) que o assistente salvou como rotina semanal
        // viram compromisso da data certa: hoje, se cair hoje, senão o próximo dia marcado.
        if !defaults.bool(forKey: "mdl.oneOff.v1"), var plan = db.lifePlan {
            let words = ["cabelo", "corte", "barbeir", "medic", "dentist", "consulta", "exame", "davin"]
            let oneOff = plan.activities.filter { b in let t = FoodSearch.normalize(b.title); return words.contains { t.contains($0) } }
            if !oneOff.isEmpty {
                let cal = Calendar.current
                let titles = Set(oneOff.map { FoodSearch.normalize($0.title) })
                plan.activities.removeAll { titles.contains(FoodSearch.normalize($0.title)) }
                db.lifePlan = plan
                db.slots.removeAll { $0.onlyDate == nil && titles.contains(FoodSearch.normalize($0.title)) }
                db.habits.removeAll { titles.contains(FoodSearch.normalize($0.name)) }
                for b in oneOff {
                    let day = (0..<7).compactMap { cal.date(byAdding: .day, value: $0, to: cal.startOfDay(for: .now)) }
                        .first { b.days.isEmpty || b.days.contains(cal.component(.weekday, from: $0)) } ?? .now
                    db.slots.append(Slot(title: b.title, start: b.start, duration: b.duration, days: [cal.component(.weekday, from: day)], remind: true, onlyDate: day))
                }
                refreshToday(&db)
                changed = true
            }
            defaults.set(true, forKey: "mdl.oneOff.v1")
        }
        return changed
    }

    /// Refaz agenda e hábitos a partir das respostas, mantendo lembretes, alarmes e ids dos hábitos.
    static func rebuild(_ db: inout Database, answers a: LifePlanAnswers, alarms: Set<String> = []) {
        let built = PlanBuilder.build(a)
        // O que o plano antigo gerava; o resto foi a pessoa que marcou (barbeiro, médico…) e fica.
        let generated = Set((db.lifePlan.map { PlanBuilder.build($0).slots } ?? []).map(\.title) + built.slots.map(\.title))
        db.lifePlan = a
        let oldSlots = db.slots
        let mine = oldSlots.filter { $0.onlyDate != nil || !generated.contains($0.title) }
        db.slots = mine + built.slots.map { s in
            var s = s
            let old = oldSlots.first { $0.title == s.title && $0.start == s.start } ?? oldSlots.first { $0.title == s.title }
            s.remind = old?.remind ?? (s.title != "Banho e higiene")
            s.leadMinutes = old?.leadMinutes
            s.alarm = alarms.contains(FoodSearch.normalize(s.title)) ? true : old?.alarm
            return s
        }
        db.habits = PersonalPlan.merge(old: db.habits, new: built.habits)
        refreshToday(&db)
    }

    /// Tira atividades/hábitos da rotina (agenda, hábitos, respostas do plano e o dia de hoje). Dias passados ficam como estão.
    static func remove(_ names: [String], from db: inout Database) {
        let gone = Set(names.map(FoodSearch.normalize))
        guard !gone.isEmpty else { return }
        if var plan = db.lifePlan {
            plan.activities.removeAll { gone.contains(FoodSearch.normalize($0.title)) }
            plan.meals.removeAll { gone.contains(FoodSearch.normalize($0.title)) }
            plan.habits.removeAll { gone.contains(FoodSearch.normalize($0.name)) }
            db.lifePlan = plan
        }
        db.slots.removeAll { gone.contains(FoodSearch.normalize($0.title)) }
        let ids = Set(db.habits.filter { gone.contains(FoodSearch.normalize($0.name)) }.map(\.id))
        db.habits.removeAll { ids.contains($0.id) }
        let key = Database.key(.now, .current)
        if var day = db.days[key] {
            day.plan.removeAll { ids.contains($0.id) }
            day.entries.removeAll { ids.contains($0.habit) }
            db.days[key] = day
        }
    }

    /// Plano de hoje = hábitos ativos do dia + os que já têm registro.
    static func refreshToday(_ db: inout Database) {
        let key = Database.key(.now, .current)
        guard var day = db.days[key] else { return }
        let weekday = Calendar.current.component(.weekday, from: .now)
        let current = day
        day.plan = db.habits.filter { h in (h.enabled && h.weekdays.contains(weekday)) || current.count(h) > 0 }
        db.days[key] = day
    }
}
