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
                missing.append(o.summary ?? o.op)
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
        if let p = db.lifePlan {
            lines.append("Acordar \(clock(p.wake))" + (p.weekendWake.map { " (fim de semana \(clock($0)))" } ?? "") + "; dormir \(clock(p.sleep))" + (p.weekendSleep.map { " (fim de semana \(clock($0)))" } ?? ""))
        }
        return lines.joined(separator: "\n")
    }
}
