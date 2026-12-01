import Foundation

// MARK: - Pontuação diária (competição entre amigos)
// Cada pessoa pode fazer no máximo 100 pontos por dia, medidos contra o PRÓPRIO plano.
// Rotinas diferentes, mesmo teto: quem cumpre tudo o que se propôs faz 100.
// Decisão de produto documentada em COMPETICAO.md.

struct ScoreRules: Codable, Equatable {
    var version = 1
    var maxPerDay = 100
    /// Hábito de horário rígido: cheio até `grace` min depois do horário; metade até `late`; depois, bloqueado.
    var graceMinutes = 30
    var lateMinutes = 90
    var lateFactor = 0.5
    /// Registros de dias anteriores valem até este horário do dia seguinte.
    var nextDayDeadlineHours = 12
    /// Modo reduzido limita o dia (evita usar metas pela metade para empatar com quem fez o plano cheio).
    var reducedCap = 70
}

enum Punctuality: Equatable { case onTime, late, blocked }

enum DailyScore {
    /// Atividade da agenda ligada a um hábito (mesmo nome, ou os pares padrão).
    static func slotTitle(for habit: Habit) -> String {
        ["Acordar": "Água e cama", "Sono": "Dormir", "Higiene": "Banho e higiene"][habit.role] ?? habit.role
    }
    /// Minuto do dia em que o hábito deveria acontecer nesta data (nil = sem horário).
    static func scheduledMinute(_ habit: Habit, slots: [Slot], date: Date, calendar: Calendar = .current) -> Int? {
        let title = slotTitle(for: habit)
        return slots.filter { $0.title.caseInsensitiveCompare(title) == .orderedSame && $0.applies(date, calendar: calendar) }.map(\.start).min()
    }

    /// Classifica um registro feito em `at` para o hábito de horário rígido no dia `day`.
    static func punctuality(_ habit: Habit, day: Date, at: Date, slots: [Slot], rules: ScoreRules = .init(), calendar: Calendar = .current) -> Punctuality {
        guard habit.strictTime == true, let minute = scheduledMinute(habit, slots: slots, date: day, calendar: calendar),
              let scheduled = calendar.date(byAdding: .minute, value: minute, to: calendar.startOfDay(for: day)) else { return .onTime }
        let delay = at.timeIntervalSince(scheduled) / 60
        if delay <= Double(rules.graceMinutes) { return .onTime }
        if delay <= Double(rules.lateMinutes) { return .late }
        return .blocked
    }

    /// Pode registrar agora? Bloqueia horário rígido muito atrasado e dias antigos após o prazo.
    static func canRegister(_ habit: Habit, day: Date, now: Date, slots: [Slot], rules: ScoreRules = .init(), calendar: Calendar = .current) -> Bool {
        let start = calendar.startOfDay(for: day)
        guard let next = calendar.date(byAdding: .day, value: 1, to: start),
              let deadline = calendar.date(byAdding: .hour, value: rules.nextDayDeadlineHours, to: next), now <= deadline, now >= start else { return false }
        return punctuality(habit, day: day, at: now, slots: slots, rules: rules, calendar: calendar) != .blocked
    }

    struct Line: Equatable { var habit: UUID; var fraction: Double; var factor: Double }
    struct Result: Equatable { var points: Int; var possible: Int; var lines: [Line] }

    /// Pontos de um dia. Hábitos de limite (ex.: café) não entram: não premiam consumo.
    static func score(day: Day, date: Date, slots: [Slot], rules: ScoreRules = .init(), calendar: Calendar = .current) -> Result {
        let start = calendar.startOfDay(for: date)
        let deadline = calendar.date(byAdding: .day, value: 1, to: start).flatMap { calendar.date(byAdding: .hour, value: rules.nextDayDeadlineHours, to: $0) } ?? start
        var lines: [Line] = []
        var earned = 0.0, total = 0.0
        for habit in day.scored.sorted(by: { $0.id.uuidString < $1.id.uuidString }) {
            let weight = max(0, habit.weight)
            guard weight > 0 else { continue }
            let entries = day.entries.filter { $0.habit == habit.id }
                .filter { ($0.loggedAt ?? $0.time) <= deadline }
                .sorted { ($0.loggedAt ?? $0.time) < ($1.loggedAt ?? $1.time) }
            var factor = 1.0
            if habit.strictTime == true, let first = entries.first {
                switch punctuality(habit, day: date, at: first.loggedAt ?? first.time, slots: slots, rules: rules, calendar: calendar) {
                case .onTime: factor = 1
                case .late: factor = rules.lateFactor
                case .blocked: factor = 0
                }
            }
            let count = entries.map(\.quantity).reduce(0, +)
            let fraction = min(1, Double(max(0, count)) / Double(max(1, day.target(habit))))
            lines.append(Line(habit: habit.id, fraction: fraction, factor: factor))
            earned += weight * fraction * factor
            total += weight
        }
        guard total > 0 else { return Result(points: 0, possible: 0, lines: lines) }
        let cap = day.reduced ? min(rules.reducedCap, rules.maxPerDay) : rules.maxPerDay
        let points = Int((Double(rules.maxPerDay) * earned / total).rounded(.toNearestOrAwayFromZero))
        return Result(points: min(points, cap), possible: cap, lines: lines)
    }

    /// Semana de domingo a sábado que contém `date`.
    static func week(containing date: Date, calendar: Calendar = .current) -> [Date] {
        var cal = calendar
        cal.firstWeekday = 1
        guard let interval = cal.dateInterval(of: .weekOfYear, for: date) else { return [] }
        return (0..<7).compactMap { cal.date(byAdding: .day, value: $0, to: interval.start) }
    }

    /// Vencedores (empate: todos os empatados vencem). Sem pontos, ninguém vence.
    static func winners(_ totals: [String: Int]) -> [String] {
        guard let best = totals.values.max(), best > 0 else { return [] }
        return totals.filter { $0.value == best }.map(\.key).sorted()
    }
}
