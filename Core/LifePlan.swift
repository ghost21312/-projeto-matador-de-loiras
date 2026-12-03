import Foundation

// MARK: - Respostas do onboarding
// Preenchidas pelo questionário ou pela conversa com a IA. O PlanBuilder transforma em agenda e hábitos.

/// Bloco de tempo na rotina. `start` e `duration` em minutos; `days` usa 1 = domingo … 7 = sábado.
struct PlanBlock: Codable, Equatable, Identifiable {
    var id = UUID()
    var title: String
    var start: Int
    var duration: Int
    var days: [Int]
    /// Horário escolhido pela pessoa (pelo assistente ou editando): fica onde ela pediu, os outros que se ajeitam.
    var pinned: Bool?
    enum CodingKeys: String, CodingKey { case title, start, duration, days, pinned }
    init(title: String, start: Int, duration: Int, days: [Int], pinned: Bool? = nil) {
        self.title = title; self.start = start; self.duration = duration; self.days = days; self.pinned = pinned
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        title = try c.decode(String.self, forKey: .title)
        start = try c.decode(Int.self, forKey: .start)
        duration = try c.decode(Int.self, forKey: .duration)
        days = try c.decodeIfPresent([Int].self, forKey: .days) ?? Array(1...7)
        pinned = try c.decodeIfPresent(Bool.self, forKey: .pinned)
    }
}

/// Meta pessoal numa das seis áreas da vida (índice de `Database.areas`).
struct AreaGoal: Codable, Equatable {
    var area: Int
    var text: String
    var current: Double
    var target: Double
    init(area: Int, text: String, current: Double, target: Double) {
        self.area = area; self.text = text; self.current = current; self.target = target
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        area = max(0, min(try c.decode(Int.self, forKey: .area), 5))
        text = try c.decodeIfPresent(String.self, forKey: .text) ?? ""
        current = max(0, min(try c.decodeIfPresent(Double.self, forKey: .current) ?? 5, 10))
        target = max(0, min(try c.decodeIfPresent(Double.self, forKey: .target) ?? 8, 10))
    }
}

/// Hábito escolhido pela pessoa.
struct HabitChoice: Codable, Equatable, Identifiable {
    var id = UUID()
    var name: String
    var symbol: String
    var unit: String
    var goal: Int
    var area: Int
    var days: [Int]
    var limit: Bool
    var perWeek: Int? = nil
    enum CodingKeys: String, CodingKey { case name, symbol, unit, goal, area, days, limit, perWeek }
    init(name: String, symbol: String = "checkmark.circle", unit: String = "vez", goal: Int = 1, area: Int = 1, days: [Int] = Array(1...7), limit: Bool = false) {
        self.name = name; self.symbol = symbol; self.unit = unit; self.goal = goal; self.area = area; self.days = days; self.limit = limit
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = try c.decode(String.self, forKey: .name)
        symbol = try c.decodeIfPresent(String.self, forKey: .symbol) ?? "checkmark.circle"
        unit = try c.decodeIfPresent(String.self, forKey: .unit) ?? "vez"
        goal = try c.decodeIfPresent(Int.self, forKey: .goal) ?? 1
        area = try c.decodeIfPresent(Int.self, forKey: .area) ?? 1
        days = try c.decodeIfPresent([Int].self, forKey: .days) ?? Array(1...7)
        limit = try c.decodeIfPresent(Bool.self, forKey: .limit) ?? false
        perWeek = (try? c.decodeIfPresent(Int.self, forKey: .perWeek)).flatMap { $0 }.map { max(1, min($0, 7)) }
        // "1x por semana" sem dia fixo: aparece em qualquer dia até cumprir.
        if let n = perWeek, n < 7 { days = Array(1...7); goal = 1 } else { perWeek = nil }
    }
}

struct LifePlanAnswers: Codable, Equatable {
    var wake = 7 * 60
    var sleep = 23 * 60
    /// Horários de sábado e domingo, quando diferentes.
    var weekendWake: Int?
    var weekendSleep: Int?
    var meals: [PlanBlock] = []
    /// Trabalho, estudo, academia e qualquer outra atividade fixa.
    var activities: [PlanBlock] = []
    var goals: [AreaGoal] = []
    var habits: [HabitChoice] = []
    /// Texto livre sobre a rotina e objetivos (usado pela IA e guardado como referência).
    var notes = ""
    init() {}
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        wake = try c.decodeIfPresent(Int.self, forKey: .wake) ?? 7 * 60
        sleep = try c.decodeIfPresent(Int.self, forKey: .sleep) ?? 23 * 60
        weekendWake = try c.decodeIfPresent(Int.self, forKey: .weekendWake)
        weekendSleep = try c.decodeIfPresent(Int.self, forKey: .weekendSleep)
        meals = try c.decodeIfPresent([PlanBlock].self, forKey: .meals) ?? []
        activities = try c.decodeIfPresent([PlanBlock].self, forKey: .activities) ?? []
        goals = try c.decodeIfPresent([AreaGoal].self, forKey: .goals) ?? []
        habits = try c.decodeIfPresent([HabitChoice].self, forKey: .habits) ?? []
        notes = try c.decodeIfPresent(String.self, forKey: .notes) ?? ""
    }
}

// MARK: - Gerador
enum PlanBuilder {
    struct Result {
        var slots: [Slot]
        var habits: [Habit]
        /// Atividades que não couberam no dia (precisam de ajuste manual).
        var conflicts: [String]
    }
    static let weekdays = Array(2...6), weekend = [1, 7]

    static func clamp(_ minute: Int) -> Int { ((minute % 1440) + 1440) % 1440 }

    /// Gera a agenda. Ordem de prioridade: acordar/dormir → refeições → atividades fixas → higiene.
    /// Um bloco que colide é empurrado para o próximo intervalo livre antes da hora de dormir.
    static func build(_ a: LifePlanAnswers) -> Result {
        var placed: [Slot] = []
        var conflicts: [String] = []
        let weekendWake = clamp(a.weekendWake ?? a.wake), weekendSleep = clamp(a.weekendSleep ?? a.sleep)
        let groups: [([Int], Int, Int)] = weekendWake == clamp(a.wake) && weekendSleep == clamp(a.sleep)
            ? [(Array(1...7), clamp(a.wake), clamp(a.sleep))]
            : [(weekdays, clamp(a.wake), clamp(a.sleep)), (weekend, weekendWake, weekendSleep)]

        for (days, wake, sleep) in groups {
            // Dormir pode cair depois da meia-noite: nesse caso o lembrete vale para o dia seguinte.
            let sleepDays = sleep < wake ? days.map { $0 % 7 + 1 }.sorted() : days
            placed.append(Slot(title: "Dormir", start: sleep, duration: max(1, min(10, 1440 - sleep)), days: sleepDays))
            placed.append(Slot(title: "Água e cama", start: wake, duration: 10, days: days))
        }
        func dayEnd(_ day: Int) -> Int {
            guard let g = groups.first(where: { $0.0.contains(day) }) else { return 1440 }
            return g.2 > g.1 ? g.2 : 1440
        }
        func dayStart(_ day: Int) -> Int { groups.first(where: { $0.0.contains(day) })?.1 ?? 0 }

        // Refeições e horários fixados: atividade longa se divide em volta deles em vez de ser empurrada.
        let mealTitles = Set(a.meals.map(\.title) + (a.meals + a.activities).filter { $0.pinned == true }.map(\.title))
        func place(_ block: PlanBlock) {
            let days = Array(Set(block.days.filter { (1...7).contains($0) })).sorted()
            let duration = max(5, min(block.duration, 720))
            guard !days.isEmpty, !block.title.trimmingCharacters(in: .whitespaces).isEmpty else { return }
            let latestEnd = days.map(dayEnd).min() ?? 1440
            let earliest = days.map(dayStart).max() ?? 0
            if block.pinned == true {
                placed.append(Slot(title: block.title, start: clamp(block.start), duration: duration, days: days))
                return
            }
            var start = max(clamp(block.start), earliest)
            // Tenta o horário pedido; se colidir, avança para o fim do bloco que atrapalha.
            for _ in 0..<64 {
                let candidate = Slot(title: block.title, start: start, duration: duration, days: days)
                guard start + duration <= latestEnd else { break }
                if let hit = placed.filter({ $0.title != "Dormir" || $0.start >= earliest }).first(where: { candidate.overlaps($0) }) {
                    // Atividade longa com refeição no meio: divide em antes e depois, mantendo o fim original.
                    if mealTitles.contains(hit.title), duration >= 90, start < hit.start {
                        let end = start + duration, resume = hit.start + hit.duration
                        if hit.start - start >= 15 { place(PlanBlock(title: block.title, start: start, duration: hit.start - start, days: days)) }
                        if end - resume >= 15 { place(PlanBlock(title: block.title, start: resume, duration: end - resume, days: days)) }
                        return
                    }
                    start = hit.start + hit.duration
                    continue
                }
                placed.append(candidate)
                return
            }
            conflicts.append(block.title)
        }

        for (days, wake, _) in groups {
            place(PlanBlock(title: "Banho e higiene", start: wake + 10, duration: 20, days: days))
        }
        // Horários que a pessoa escolheu primeiro (não andam); depois refeições (atividades longas se dividem em volta delas).
        (a.meals + a.activities).filter { $0.pinned == true }.sorted { $0.start < $1.start }.forEach(place)
        a.meals.filter { $0.pinned != true }.sorted { $0.start < $1.start }.forEach(place)
        a.activities.filter { $0.pinned != true }.sorted { $0.start < $1.start }.forEach(place)
        for (days, _, sleep) in groups where sleep > 60 {
            place(PlanBlock(title: "Higiene e revisão", start: sleep - 30, duration: 20, days: days))
        }
        let slots = placed.sorted { ($0.start, $0.title) < ($1.start, $1.title) }
        return Result(slots: slots, habits: habits(a), conflicts: conflicts)
    }

    /// Hábitos derivados das respostas + os escolhidos. Sem nomes repetidos.
    static func habits(_ a: LifePlanAnswers) -> [Habit] {
        var list: [Habit] = [
            Habit(name: "Acordar", symbol: "sunrise.fill", unit: "registro", goal: 1, area: 3, strictTime: true),
            Habit(name: "Sono", symbol: "moon.stars.fill", unit: "registro", goal: 1, area: 1, strictTime: true),
        ]
        if !a.meals.isEmpty {
            list.append(Habit(name: "Alimentação", symbol: "fork.knife", unit: "refeições planejadas", goal: a.meals.count, area: 1))
        }
        // Cada atividade fixa da agenda também vira um card em Hoje (marcar "feito" vale ponto).
        for block in a.activities {
            let name = block.title.trimmingCharacters(in: .whitespaces)
            guard !name.isEmpty, !list.contains(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }),
                  !a.habits.contains(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) else { continue }
            let days = Array(Set(block.days.filter { (1...7).contains($0) })).sorted()
            list.append(Habit(name: name, symbol: activitySymbol(name), unit: "feito", goal: 1, area: activityArea(name), weekdays: days.isEmpty ? Array(1...7) : days))
        }
        for choice in a.habits {
            let name = choice.name.trimmingCharacters(in: .whitespaces)
            guard !name.isEmpty, !list.contains(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) else { continue }
            let days = Array(Set(choice.days.filter { (1...7).contains($0) })).sorted()
            list.append(Habit(name: name, symbol: choice.symbol.isEmpty ? "checkmark.circle" : choice.symbol,
                              unit: choice.unit.isEmpty ? "vez" : choice.unit, goal: max(1, min(choice.goal, 1000)),
                              area: max(0, min(choice.area, 5)), weekdays: days.isEmpty ? Array(1...7) : days, limit: choice.limit, perWeek: choice.perWeek))
        }
        return list
    }

    static func activitySymbol(_ name: String) -> String {
        let n = name.lowercased()
        if n.contains("trabalh") || n.contains("projeto") || n.contains("negócio") || n.contains("freela") || n.contains("estágio") { return "briefcase.fill" }
        if n.contains("estud") || n.contains("faculdade") || n.contains("curso") || n.contains("escola") || n.contains("idioma") || n.contains("inglês") { return "book.closed.fill" }
        if n.contains("corr") || n.contains("academia") || n.contains("treino") || n.contains("esporte") || n.contains("futebol") { return "figure.run" }
        if n.contains("leitura") || n.contains("ler") { return "book.fill" }
        if n.contains("amigo") || n.contains("famíl") || n.contains("sair") || n.contains("igreja") { return "person.2.fill" }
        return "checkmark.circle"
    }
    static func activityArea(_ name: String) -> Int {
        let s = activitySymbol(name)
        switch s { case "briefcase.fill", "book.closed.fill", "book.fill": return 2; case "figure.run": return 1; case "person.2.fill": return 4; default: return 3 }
    }

    /// Converte "07:30" em minutos.
    static func minutes(_ text: String) -> Int? {
        let parts = text.split(separator: ":").compactMap { Int($0) }
        guard parts.count == 2, (0...23).contains(parts[0]), (0...59).contains(parts[1]) else { return nil }
        return parts[0] * 60 + parts[1]
    }
}
