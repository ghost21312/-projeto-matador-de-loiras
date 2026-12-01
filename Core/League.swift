import Foundation

// MARK: - Modo competição (motor de pontuação)
// Função pura: mesmas regras + mesmo plano + mesmos eventos => mesmo placar em qualquer aparelho.
// Não lê relógio nem rede. Detalhes e justificativas em COMPETICAO.md.

/// Áreas usadas para equilibrar planos diferentes. A intensidade converte minutos em "carga".
enum LeagueArea: String, Codable, CaseIterable, Comparable {
    case corpo, mente, trabalho, social, cuidado
    var intensity: Double {
        switch self { case .corpo: 1.5; case .mente: 1.0; case .trabalho: 1.0; case .social: 1.25; case .cuidado: 0.5 }
    }
    static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }
}

struct LeagueRules: Codable, Equatable {
    var version = 1
    /// Carga semanal de referência: abaixo dela o teto de pontos cai proporcionalmente.
    var referenceLoad = 1000.0
    /// Parte máxima da referência que uma única área pode ocupar (exige ao menos 3 áreas para 1000).
    var areaShare = 0.40
    /// Registros de um dia valem até este horário do dia seguinte.
    var graceHours = 12
    var maxPoints = 1000
    var timeZone = "America/Sao_Paulo"
    /// Limites contra estimativas infladas.
    var maxMinutesPerUnit = 180.0
    var maxWeeklyTarget = 500
}

struct LeagueTask: Codable, Identifiable, Equatable {
    var id = UUID()
    var title: String
    var area: LeagueArea
    /// Minutos que uma unidade representa (1 treino = 90; 1 página = 2; 1 hora = 60).
    var minutesPerUnit: Double
    var unit: String
    var weeklyTarget: Int
    func unitLoad(_ rules: LeagueRules) -> Double {
        max(0, min(minutesPerUnit, rules.maxMinutesPerUnit)) * area.intensity
    }
    func target(_ rules: LeagueRules) -> Int { max(0, min(weeklyTarget, rules.maxWeeklyTarget)) }
}

/// Plano semanal de uma pessoa. Fica travado durante a rodada.
struct LeaguePlan: Codable, Equatable {
    var member: UUID
    /// Segunda-feira da rodada, "aaaa-mm-dd".
    var weekStart: String
    var tasks: [LeagueTask]
}

struct LeagueEvent: Codable, Identifiable, Equatable {
    var id = UUID()
    var member: UUID
    var task: UUID
    /// Dia lógico do registro, "aaaa-mm-dd".
    var day: String
    /// +n registra, -n desfaz.
    var amount: Int
    /// Horário do servidor ao receber o registro.
    var recordedAt: Date
    /// Anulado por contestação aceita.
    var voided = false
}

struct LeagueScore: Equatable {
    var points: Int
    /// Máximo possível com este plano (mostra se o plano está fraco ou desequilibrado).
    var ceiling: Int
    var plannedLoad: Double
    var done: [UUID: Int]
}

enum LeagueEngine {
    static func calendar(_ rules: LeagueRules) -> Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: rules.timeZone) ?? TimeZone(secondsFromGMT: -3 * 3600)!
        cal.firstWeekday = 2
        return cal
    }
    static func date(_ key: String, _ cal: Calendar) -> Date? {
        let parts = key.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return cal.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
    }
    static func key(_ date: Date, _ cal: Calendar) -> String {
        let c = cal.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }
    /// Os 7 dias da rodada.
    static func days(weekStart: String, rules: LeagueRules) -> [String] {
        let cal = calendar(rules)
        guard let start = date(weekStart, cal) else { return [] }
        return (0..<7).compactMap { cal.date(byAdding: .day, value: $0, to: start) }.map { key($0, cal) }
    }
    /// Prazo final para registrar algo no dia `day`.
    static func deadline(day: String, rules: LeagueRules) -> Date? {
        let cal = calendar(rules)
        guard let start = date(day, cal), let next = cal.date(byAdding: .day, value: 1, to: start) else { return nil }
        return cal.date(byAdding: .hour, value: rules.graceHours, to: next)
    }
    static func isValid(_ e: LeagueEvent, plan: LeaguePlan, week: Set<String>, rules: LeagueRules) -> Bool {
        guard !e.voided, e.member == plan.member, week.contains(e.day), let limit = deadline(day: e.day, rules: rules) else { return false }
        return e.recordedAt <= limit
    }

    static func score(plan: LeaguePlan, events: [LeagueEvent], rules: LeagueRules = .init()) -> LeagueScore {
        let week = Set(days(weekStart: plan.weekStart, rules: rules))
        var sums: [UUID: Int] = [:]
        for e in events where isValid(e, plan: plan, week: week, rules: rules) { sums[e.task, default: 0] += e.amount }
        var done: [UUID: Int] = [:]
        var planned: [LeagueArea: Double] = [:], earned: [LeagueArea: Double] = [:]
        for task in plan.tasks {
            let target = task.target(rules), unit = task.unitLoad(rules)
            let count = max(0, min(sums[task.id] ?? 0, target))
            done[task.id] = count
            planned[task.area, default: 0] += unit * Double(target)
            earned[task.area, default: 0] += unit * Double(count)
        }
        let areaCap = rules.areaShare * rules.referenceLoad
        var P = 0.0, E = 0.0
        for area in LeagueArea.allCases.sorted() {
            let p = planned[area] ?? 0
            guard p > 0 else { continue }
            let q = min(p, areaCap)
            P += q
            E += (earned[area] ?? 0) * q / p
        }
        let denominator = max(P, rules.referenceLoad)
        func points(_ x: Double) -> Int {
            guard denominator > 0 else { return 0 }
            return min(rules.maxPoints, Int((Double(rules.maxPoints) * x / denominator).rounded(.toNearestOrAwayFromZero)))
        }
        return LeagueScore(points: points(E), ceiling: points(P), plannedLoad: P, done: done)
    }

    struct Standing: Equatable { var member: UUID; var points: Int; var rank: Int }
    /// Ranking com empates dividindo a posição (1, 1, 3).
    static func ranking(_ points: [UUID: Int]) -> [Standing] {
        let sorted = points.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key.uuidString < $1.key.uuidString }
        var result: [Standing] = []
        for (i, row) in sorted.enumerated() {
            let rank = i > 0 && result[i - 1].points == row.value ? result[i - 1].rank : i + 1
            result.append(Standing(member: row.key, points: row.value, rank: rank))
        }
        return result
    }

    /// Nível pelo XP acumulado (soma das rodadas). Nível n começa em 250·(n−1)² XP.
    static func level(xp: Int) -> (level: Int, progress: Double) {
        let x = max(0, xp)
        var n = 1
        while 250 * n * n <= x { n += 1 }
        let start = 250 * (n - 1) * (n - 1), end = 250 * n * n
        return (n, Double(x - start) / Double(end - start))
    }
}
