import Foundation

/// Executa as mudanças pedidas no chat do assistente (editar, mover, apagar) em tudo que ele pode mexer:
/// agenda, compromissos, hábitos, horários de acordar/dormir, treinos e atividades extras.
enum AssistantEdits {
    static func n(_ s: String?) -> String { FoodSearch.normalize(s ?? "") }
    /// Mesmo nome, ou um contém o outro (ex.: "academia" × "Academia (Push)").
    static func same(_ a: String, _ b: String?) -> Bool {
        let x = n(a), y = n(b)
        guard !x.isEmpty, !y.isEmpty else { return false }
        if x == y { return true }
        // "academia" não é "Ir andando para academia".
        if Slot.isCommute(a) != Slot.isCommute(b ?? "") { return false }
        return x.contains(y) || y.contains(x)
    }
    static func dateFrom(_ s: String?) -> Date? {
        guard let s else { return nil }
        let f = DateFormatter(); f.calendar = Calendar(identifier: .gregorian); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd"
        return f.date(from: s)
    }

    /// Item que já existe na rotina com esse nome (atividade, refeição ou horário semanal). Prefere o nome igual;
    /// "um contém o outro" só vale se for único e não confundir com deslocamento ("Ir andando para academia").
    @MainActor static func existing(_ title: String, in db: Database) -> String? {
        var names = (db.lifePlan?.activities.map(\.title) ?? []) + (db.lifePlan?.meals.map(\.title) ?? [])
        names += db.slots.filter { $0.onlyDate == nil }.map(\.title)
        let t = n(title)
        guard !t.isEmpty else { return nil }
        if let exact = names.first(where: { n($0) == t }) { return exact }
        let commute = Slot.isCommute(title)
        let close = Set(names.filter { Slot.isCommute($0) == commute && (n($0).contains(t) || t.contains(n($0))) })
        return close.count == 1 ? close.first : nil
    }
    /// A frase pede só um dia ("hoje", "amanhã")? Devolve a data; "todo dia", "a partir de hoje" e "sempre" não contam.
    static func singleDay(in text: String) -> Date? {
        let t = n(text)
        if ["todo dia", "todos os dias", "a partir de", "sempre", "toda semana", "de agora em diante", "daqui pra frente", "daqui para frente"].contains(where: t.contains) { return nil }
        let cal = Calendar.current
        if t.contains("amanha") { return cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: .now)) }
        if t.contains("hoje") || t.contains("so agora") { return cal.startOfDay(for: .now) }
        return nil
    }
    /// Horário só neste dia para algo da rotina: cria o compromisso do dia; o horário de sempre some só nessa data.
    @MainActor static func moveOnce(_ target: String, date: Date, start: Int?, duration: Int?, alarm: Bool?, in db: inout Database) -> Bool {
        let cal = Calendar.current
        let base = db.slots.first { $0.onlyDate == nil && n($0.title) == n(target) } ?? db.slots.first { $0.onlyDate == nil && same($0.title, target) && !Slot.isCommute($0.title) }
        let block = (db.lifePlan?.activities ?? []).first { same($0.title, target) } ?? (db.lifePlan?.meals ?? []).first { same($0.title, target) }
        guard base != nil || block != nil else { return false }
        let title = base?.title ?? block?.title ?? target
        db.slots.removeAll { $0.onlyDate.map { cal.isDate($0, inSameDayAs: date) } == true && n($0.title) == n(title) }
        db.slots.append(Slot(title: title, start: start ?? base?.start ?? block?.start ?? 0, duration: duration ?? base?.duration ?? block?.duration ?? 30,
                             days: [cal.component(.weekday, from: date)], remind: true, onlyDate: cal.startOfDay(for: date), alarm: alarm ?? base?.alarm))
        return true
    }

    /// Aplica e devolve o que não encontrou (para avisar no chat).
    @MainActor static func apply(_ ops: [AssistantOp], to db: inout Database) -> [String] {
        var missing: [String] = []
        var plan = db.lifePlan
        var planChanged = false
        // Edições diretas em hábitos, aplicadas depois de refazer a rotina (para não serem desfeitas).
        var habitEdits: [AssistantOp] = []

        for o in ops {
            switch o.op {
            case "move_once":
                guard let d = dateFrom(o.date), let target = o.target, moveOnce(target, date: d, start: o.start, duration: o.duration, alarm: o.alarm, in: &db) else { missing.append(o.target ?? "item"); continue }
            case "edit_block":
                // Data num item da rotina = só aquele dia (não transforma o horário de sempre em compromisso único).
                if let d = dateFrom(o.date), let target = o.target, !db.slots.contains(where: { $0.onlyDate != nil && same($0.title, target) }),
                   moveOnce(target, date: d, start: o.start, duration: o.duration, alarm: o.alarm, in: &db) { continue }
                var found = false
                // 1) Compromisso de um dia só ou bloco fora do plano: mexe direto no horário da agenda.
                for i in db.slots.indices where same(db.slots[i].title, o.target) && (db.slots[i].onlyDate != nil || plan == nil || !planHas(plan!, o.target)) {
                    if let t = o.title, !t.isEmpty { db.slots[i].title = t }
                    if let v = o.start { db.slots[i].start = v }
                    if let v = o.duration { db.slots[i].duration = v }
                    if let d = dateFrom(o.date) { db.slots[i].onlyDate = d; db.slots[i].days = [Calendar.current.component(.weekday, from: d)] }
                    else if let v = o.days, db.slots[i].onlyDate == nil { db.slots[i].days = v }
                    if let a = o.alarm { db.slots[i].alarm = a }
                    found = true
                }
                // 2) Atividade ou refeição da rotina: muda no plano e refaz a agenda.
                if var p = plan {
                    for i in p.activities.indices where same(p.activities[i].title, o.target) {
                        edit(&p.activities[i], o); found = true; planChanged = true
                    }
                    for i in p.meals.indices where same(p.meals[i].title, o.target) {
                        edit(&p.meals[i], o); found = true; planChanged = true
                    }
                    plan = p
                }
                if let t = o.title, !t.isEmpty, found {
                    for i in db.habits.indices where same(db.habits[i].name, o.target) && db.habits[i].unit == "feito" { db.habits[i].name = t }
                }
                if let a = o.alarm, found {
                    for i in db.slots.indices where same(db.slots[i].title, o.title ?? o.target) { db.slots[i].alarm = a }
                }
                if !found { missing.append(o.target ?? "item") }
            case "set_wake", "set_sleep":
                guard var p = plan, let v = o.start else { missing.append(o.op == "set_wake" ? "Acordar" : "Dormir"); continue }
                if o.op == "set_wake" { if o.weekend == true { p.weekendWake = v } else { p.wake = v } }
                else { if o.weekend == true { p.weekendSleep = v } else { p.sleep = v } }
                plan = p; planChanged = true
            case "edit_habit":
                if var p = plan, let i = p.habits.firstIndex(where: { same($0.name, o.target) }) {
                    if let v = o.goal { p.habits[i].goal = v }
                    if let v = o.unit, !v.isEmpty { p.habits[i].unit = v }
                    if let v = o.days { p.habits[i].days = v }
                    if let t = o.title, !t.isEmpty { p.habits[i].name = t }
                    plan = p; planChanged = true
                }
                if db.habits.contains(where: { same($0.name, o.target) }) { habitEdits.append(o) } else { missing.append(o.target ?? "hábito") }
            case "exercise_add", "exercise_edit", "exercise_remove", "routine_remove", "routine_rename":
                if !training(o, &db) { missing.append(o.target ?? o.exercise?.name ?? o.routine ?? "treino") }
            case "extra_remove":
                let before = db.extras?.count ?? 0
                db.extras?.removeAll { Calendar.current.isDateInToday($0.date) && same($0.title, o.target) }
                if (db.extras?.count ?? 0) == before { missing.append(o.target ?? "extra") }
            default:
                if !more(o, &db) { missing.append(o.target ?? o.summary ?? o.op) }
            }
        }
        if planChanged, let plan { PersonalMigration.rebuild(&db, answers: plan) }
        for o in habitEdits {
            for i in db.habits.indices where same(db.habits[i].name, o.target) {
                if let v = o.goal { db.habits[i].goal = v }
                if let v = o.unit, !v.isEmpty { db.habits[i].unit = v }
                if let v = o.days { db.habits[i].weekdays = v }
                if let v = o.enabled { db.habits[i].enabled = v }
                if let t = o.title, !t.isEmpty { db.habits[i].name = t }
            }
        }
        PersonalMigration.refreshToday(&db)
        return missing
    }

    /// Tudo o que a pessoa faz à mão fora da agenda: perfil, dieta, refeições, hábitos, metas, jejum, leitura e lembretes.
    /// Convites e abrir telas são feitos pelo chat (precisam de rede/navegação).
    @MainActor private static func more(_ o: AssistantOp, _ db: inout Database) -> Bool {
        let cal = Calendar.current
        let day = dateFrom(o.date) ?? .now
        switch o.op {
        case "set_profile":
            let field = n(o.target)
            let num = o.value.map { String(format: "%g", $0).replacingOccurrences(of: ".", with: ",") }
            switch field {
            case "peso", "weight":
                guard let v = o.value, (25...350).contains(v) else { return false }
                db.profile.weight = num ?? ""
                // O plano guarda o peso em que a TMB foi calculada; a meta do dia corrige pelo peso novo (updated(weightKg:)).
                db.care.bodyRecords = (db.care.bodyRecords ?? []) + [BodyRecord(weight: v)]
            case "altura", "height":
                guard let v = o.value else { return false }
                let cm = v < 3 ? v * 100 : v
                guard (100...250).contains(cm) else { return false }
                db.profile.height = String(Int(cm.rounded()))
            case "idade", "age":
                guard let v = o.value, (10...100).contains(v) else { return false }
                db.profile.age = String(Int(v))
            case "nome", "name":
                guard let t = o.text, !t.isEmpty else { return false }
                db.profile.name = String(t.prefix(40))
            case "objetivo", "objective":
                guard let t = o.text, !t.isEmpty else { return false }
                db.profile.objective = String(t.prefix(60))
            default: return false
            }
            return true
        case "set_kcal":
            if n(o.text) == "auto" { db.kcalManual = false; return true }
            guard let v = o.value, (1000...6000).contains(v) else { return false }
            db.kcalGoal = v; db.kcalManual = true
            return true
        case "set_pace":
            guard var p = db.nutritionPlan else { return false }
            switch n(o.text) {
            case "slow", "devagar", "lento", "tartaruga": p.pace = .slow
            case "fast", "rapido", "coelho": p.pace = .fast
            default: p.pace = .normal
            }
            db.nutritionPlan = p; db.kcalManual = false
            return true
        case "log_meal":
            guard let m = o.meal, !m.name.isEmpty, (1...3000).contains(m.grams), (0...950).contains(m.kcal) else { return false }
            let groups = ["Café da manhã", "Almoço", "Lanche", "Jantar"]
            let hour = cal.component(.hour, from: .now)
            let group = groups.first { n($0) == n(m.group) } ?? (hour < 11 ? "Café da manhã" : hour < 15 ? "Almoço" : hour < 19 ? "Lanche" : "Jantar")
            // Mesma conferência do registro por foto: valores da TACO quando é claramente o mesmo alimento, kcal × macros, porção.
            let raw = AIFood(name: m.name, grams: m.grams, liquid: false, kcal: m.kcal, protein: max(0, m.protein), carbs: max(0, m.carbs), fat: max(0, m.fat))
            let f = FoodAI.checked(AIMealResult(summary: "", items: [raw]), table: FoodDB.all, typedAmounts: true).items.first ?? raw
            db.meals.append(Meal(name: m.name, group: group, date: day, grams: f.grams, kcal: f.kcal, protein: f.protein, carbs: f.carbs, fat: f.fat, fiber: f.fiber))
            return true
        case "check_habit", "uncheck_habit":
            guard let h = db.habits.first(where: { same($0.name, o.target) }) else { return false }
            let key = Database.key(day, cal)
            var d = db.day(day)
            if !d.plan.contains(where: { $0.id == h.id }) { d.plan.append(h) }
            if o.op == "check_habit" {
                // Hora real em que fez (ex.: "almocei às 11:07"), não a prevista na agenda.
                var at = cal.isDateInToday(day) ? Date.now : day
                if let m = o.start, let t = cal.date(byAdding: .minute, value: m, to: cal.startOfDay(for: day)), t <= .now { at = t }
                d.entries.append(Entry(habit: h.id, time: at, quantity: max(1, min(o.goal ?? 1, 1000)), loggedAt: .now))
            } else if let i = d.entries.lastIndex(where: { $0.habit == h.id }) {
                d.entries.remove(at: i)
            }
            db.days[key] = d
            return true
        case "set_run_goal":
            guard let v = o.value, (0...300).contains(v) else { return false }
            db.weeklyRunKm = v > 0 ? v : nil
            return true
        case "fast_start":
            var list = db.fasts ?? []
            if let i = list.indices.last, list[i].end == nil { list[i].end = .now }
            list.append(FastingSession(start: .now, goalHours: Int(o.value ?? 16)))
            db.fasts = list
            return true
        case "fast_stop":
            guard var list = db.fasts, let i = list.indices.last, list[i].end == nil else { return false }
            list[i].end = .now; db.fasts = list
            return true
        case "log_reading":
            guard let pages = o.goal, pages > 0 else { return false }
            db.readings = (db.readings ?? []) + [ReadingEntry(date: day, book: o.text ?? "Leitura", pages: pages, summary: o.summary ?? "")]
            if let h = db.habits.first(where: { n($0.role).contains("leitura") }) {
                var d = db.day(day)
                if !d.plan.contains(where: { $0.id == h.id }) { d.plan.append(h) }
                d.entries.append(Entry(habit: h.id, time: day, quantity: pages))
                db.days[Database.key(day, cal)] = d
            }
            return true
        case "set_reminder":
            var found = false
            for i in db.slots.indices where same(db.slots[i].title, o.target) && !Slot.isCommute(db.slots[i].title) {
                if let r = o.remind { db.slots[i].remind = r }
                if let l = o.lead { db.slots[i].leadMinutes = max(0, min(l, 240)); db.slots[i].remind = true }
                found = true
            }
            return found
        case "open", "invite":
            return true   // feitos pelo chat
        default:
            return false
        }
    }

    private static func profileLine(_ db: Database) -> String {
        let p = db.profile
        var t = "Perfil: idade \(p.age), altura \(p.height.isEmpty ? "?" : p.height + " cm"), peso \(p.weight.isEmpty ? "?" : p.weight + " kg"), objetivo \(p.objective)"
        if let km = db.weeklyRunKm { t += "; meta de corrida \(String(format: "%g", km)) km/semana" }
        if let f = db.fasts?.last, f.end == nil { t += "; em jejum há \(Int(f.hours(at: .now))) h (meta \(f.goalHours) h)" }
        return t
    }
    private static func nutritionLine(_ db: Database) -> String {
        let meals = db.meals.filter { Calendar.current.isDateInToday($0.date) }
        func sum(_ k: KeyPath<Meal, Double>) -> Int { Int(meals.reduce(0) { $0 + $1[keyPath: k] * $1.grams / 100 }) }
        var t = "Nutrição hoje: comeu \(sum(\.kcal)) kcal, P \(sum(\.protein)) g, C \(sum(\.carbs)) g, G \(sum(\.fat)) g"
        if let g = ExerciseEnergy.goal(db, on: .now) { t += " (meta \(g.kcal) kcal, P \(g.protein) g, C \(g.carbs) g, G \(g.fat) g" + (db.kcalManual == true ? ", meta fixa" : ", meta automática") + ")" }
        if let pace = db.nutritionPlan?.pace { t += "; ritmo \(pace.label)" }
        if !meals.isEmpty { t += "; itens: " + meals.prefix(12).map { "\($0.group): \($0.name) \(Int($0.grams)) g" }.joined(separator: ", ") }
        return t
    }
    /// Amigos (para convites) e ranking do grupo nos últimos 7 dias (para comparar e provocar de leve).
    @MainActor private static func socialLine() -> String {
        let g = GroupService.shared
        let names = Dictionary((g.members + SocialStore.shared.friends).map { ($0.id, $0.name) }, uniquingKeysWith: { a, _ in a })
        var t = "Amigos: " + (names.isEmpty ? "nenhum" : Set(names.values).sorted().joined(separator: ", "))
        let week = Set((0..<7).compactMap { Calendar.current.date(byAdding: .day, value: -$0, to: .now) }.map { Database.key($0, .current) })
        var points: [String: Int] = [:]
        for s in g.scores where week.contains(s.day) { points[s.user_id, default: 0] += s.points }
        if !points.isEmpty {
            let me = g.me?.id
            let ranking = points.sorted { $0.value > $1.value }.enumerated().map { i, e in "\(i + 1)º \(e.key == me ? "você" : names[e.key] ?? "alguém") \(e.value) pts" }
            t += "; ranking do grupo (7 dias): " + ranking.joined(separator: ", ")
        }
        return t
    }

    private static func planHas(_ p: LifePlanAnswers, _ target: String?) -> Bool {
        p.activities.contains { same($0.title, target) } || p.meals.contains { same($0.title, target) }
    }
    private static func edit(_ b: inout PlanBlock, _ o: AssistantOp) {
        if let t = o.title, !t.isEmpty { b.title = t }
        if let v = o.start { b.start = v; b.pinned = true }
        if let v = o.duration { b.duration = v }
        if let v = o.days { b.days = v }
    }

    /// Treinos salvos: adicionar, mudar e tirar exercícios; apagar ou renomear treinos.
    @MainActor private static func training(_ o: AssistantOp, _ db: inout Database) -> Bool {
        guard var t = db.training else { return false }
        defer { db.training = t }
        func routineIndex(_ name: String?) -> Int? {
            t.routines.firstIndex { n($0.name) == n(name) } ?? t.routines.firstIndex { same($0.name, name) }
        }
        switch o.op {
        case "routine_remove":
            guard let r = routineIndex(o.target) else { return false }
            t.routines.remove(at: r)
        case "routine_rename":
            guard let r = routineIndex(o.target), let title = o.title, !title.isEmpty else { return false }
            t.routines[r].name = title
        case "exercise_add":
            guard let r = routineIndex(o.routine), let e = o.exercise else { return false }
            let p = AssistantProposal(type: "workout", routines: [AssistantRoutine(name: t.routines[r].name, detail: nil, exercises: [e])])
            if let item = Assistant.routines(p, db: ExerciseDB.all).first?.exercises.first {
                // Entra depois do último exercício do mesmo grupo (ou no fim).
                let at = (t.routines[r].exercises.lastIndex { $0.group != nil && n($0.group) == n(e.group) }).map { $0 + 1 } ?? t.routines[r].exercises.count
                t.routines[r].exercises.insert(item, at: at)
            }
        case "exercise_edit":
            guard let r = routineIndex(o.routine), let i = t.routines[r].exercises.firstIndex(where: { same($0.name, o.target) }) else { return false }
            if let e = o.exercise {
                var x = t.routines[r].exercises[i]
                if !e.name.isEmpty { x.name = e.name }
                let reps = e.reps > 0 ? e.reps : (x.sets.first?.reps ?? 10)
                let weight = e.weight ?? x.sets.first?.weight
                let count = e.sets > 0 ? e.sets : x.sets.count
                x.sets = (0..<count).map { k in var s = k < x.sets.count ? x.sets[k] : SetPlan(); s.reps = reps; s.weight = weight; return s }
                if let rest = e.rest { x.rest = max(15, min(rest, 600)) }
                if let notes = e.notes { x.notes = notes }
                if let g = e.group, !g.isEmpty { x.group = g }
                t.routines[r].exercises[i] = x
            }
        case "exercise_remove":
            guard let r = routineIndex(o.routine), let i = t.routines[r].exercises.firstIndex(where: { same($0.name, o.target) }) else { return false }
            t.routines[r].exercises.remove(at: i)
        default: return false
        }
        return true
    }

    /// Resumo do que existe hoje, para a IA achar os nomes certos.
    @MainActor static func context(_ db: Database) -> String {
        let cal = Calendar.current
        let clock = { (m: Int) in String(format: "%02d:%02d", m / 60, m % 60) }
        let f = DateFormatter(); f.locale = Locale(identifier: "pt_BR"); f.dateFormat = "yyyy-MM-dd"
        let appointments = db.slots.filter { $0.onlyDate.map { $0 >= cal.startOfDay(for: .now) } ?? false }
            .sorted { ($0.onlyDate ?? .now, $0.start) < ($1.onlyDate ?? .now, $1.start) }.prefix(15)
            .map { "\(f.string(from: $0.onlyDate!)) \(clock($0.start)) \($0.title)" }
        let habits = db.habits.prefix(40).map { h in
            "\(h.name) (\(h.goal) \(h.unit)\(h.weekdays.count == 7 ? "" : "; \(h.weekdays.count)x/sem")\(h.enabled ? "" : "; DESLIGADO")\(h.limit ? "; limite" : ""))"
        }
        let routines = (db.training?.routines ?? []).prefix(8).map { r in
            r.name + ": " + r.exercises.prefix(14).map { e in "\(e.name) \(e.sets.count)x\(e.sets.first?.reps ?? 0)" + (e.sets.first?.weight.map { " \(String(format: "%g", $0))kg" } ?? "") }.joined(separator: ", ")
        }
        let extras = (db.extras ?? []).filter { cal.isDateInToday($0.date) }.map(\.title)
        var lines = ["Hábitos (detalhe): " + (habits.isEmpty ? "nenhum" : habits.joined(separator: "; ")),
                     "Treinos (exercícios): " + (routines.isEmpty ? "nenhum" : routines.joined(separator: " | ")),
                     "Compromissos marcados: " + (appointments.isEmpty ? "nenhum" : appointments.joined(separator: "; ")),
                     "Extras de hoje: " + (extras.isEmpty ? "nenhuma" : extras.joined(separator: ", "))]
        lines.append(profileLine(db))
        lines.append(nutritionLine(db))
        lines.append(socialLine())
        if let run = RunCoachToday.context(db) { lines.append(run) }
        if let p = db.lifePlan {
            lines.append("Acordar \(clock(p.wake))" + (p.weekendWake.map { " (fim de semana \(clock($0)))" } ?? "") + "; dormir \(clock(p.sleep))" + (p.weekendSleep.map { " (fim de semana \(clock($0)))" } ?? ""))
        }
        return lines.joined(separator: "\n")
    }
}
