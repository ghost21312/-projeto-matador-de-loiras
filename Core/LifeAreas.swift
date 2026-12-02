import Foundation

// MARK: - Atividades extras (fora da rotina) e nota 0–10 das áreas da vida medida pelo que a pessoa faz

/// Algo feito fora do cronograma (ex.: surfar, sair com a família). Registrado pelo assistente.
struct ExtraActivity: Codable, Identifiable, Equatable {
    var id = UUID()
    var date: Date
    var title: String
    var emoji: String?
    var minutes: Int
    /// "leve", "moderada" ou "intensa".
    var intensity: String?
    var kcal: Int?
    /// Pontos extras na competição do dia (0 a 15).
    var points: Int
    /// Efeito em cada uma das 6 áreas (−1 a +1), na ordem de `Database.areas`.
    var effects: [Double]
    var why: String?
    var sources: [String]?
}

enum LifeAreas {
    /// Bônus máximo de atividades extras por dia (somado aos 100 da rotina).
    static let maxBonus = 20
    static let speed = 0.03, maxDailyStep = 0.12, extraWeight = 0.3, reviewBlend = 0.4

    static func bonus(_ extras: [ExtraActivity], on date: Date, calendar: Calendar = .current) -> Int {
        min(maxBonus, extras.filter { calendar.isDate($0.date, inSameDayAs: date) }.reduce(0) { $0 + max(0, min($1.points, 15)) })
    }

    /// Conclusão (0…1) das metas de cada área num dia; nil = área sem metas naquele dia.
    static func completion(_ day: Day) -> [Double?] {
        var earned = Array(repeating: 0.0, count: 6), possible = Array(repeating: 0.0, count: 6)
        for h in day.scored {
            let f = min(1, Double(day.count(h)) / Double(max(1, day.target(h))))
            for (a, share) in [(h.area, 1.0)] + (h.secondaryAreas ?? []).map({ ($0, 0.5) }) where (0..<6).contains(a) {
                earned[a] += f * share * max(0.1, h.weight); possible[a] += share * max(0.1, h.weight)
            }
        }
        return (0..<6).map { possible[$0] > 0 ? earned[$0] / possible[$0] : nil }
    }

    /// Nota que o app mede, dia a dia, desde o início:
    /// - parte da nota inicial que a pessoa deu;
    /// - cada dia puxa a nota da área devagar em direção a 3 + 7 × (quanto cumpriu das metas da área), no máximo ±0,12 por dia;
    /// - atividades extras somam ou tiram direto (efeito × 0,3);
    /// - cada autoavaliação aproxima a nota do que a pessoa sente (40%).
    /// Assim ninguém chega a 10 em poucos dias, e furar a rotina por muito tempo derruba a nota.
    static func measured(_ db: Database, until end: Date = Date(), calendar: Calendar = .current) -> [Double] {
        var v = db.baseline.count == 6 ? db.baseline : Array(repeating: 5, count: 6)
        guard let first = db.first else { return v }
        let extras = db.extras ?? []
        var cursor = calendar.startOfDay(for: max(first, calendar.date(byAdding: .day, value: -400, to: end) ?? first))
        let stop = calendar.startOfDay(for: end)
        while cursor <= stop {
            let day = db.day(cursor, calendar: calendar)
            for (a, c) in completion(day).enumerated() {
                guard let c else { continue }
                // Hoje só conta o que já foi feito (não pune o dia em andamento).
                if cursor == stop && c < 1 { continue }
                let step = speed * ((3 + 7 * c) - v[a])
                v[a] += max(-maxDailyStep, min(maxDailyStep, step))
            }
            for e in extras where calendar.isDate(e.date, inSameDayAs: cursor) {
                for a in 0..<min(6, e.effects.count) { v[a] += max(-1, min(1, e.effects[a])) * extraWeight }
            }
            for r in db.reviews where calendar.isDate(r.date, inSameDayAs: cursor) && r.answers.count == 6 {
                for a in 0..<6 { v[a] = v[a] * (1 - reviewBlend) + r.answers[a] * reviewBlend }
            }
            v = v.map { max(0, min(10, $0)) }
            guard let next = calendar.date(byAdding: .day, value: 1, to: cursor) else { break }
            cursor = next
        }
        return v
    }

    /// Como a pessoa se sente agora: última autoavaliação, ou a nota inicial.
    static func felt(_ db: Database) -> [Double] {
        db.reviews.sorted { $0.date < $1.date }.last.map(\.answers).flatMap { $0.count == 6 ? $0 : nil } ?? (db.baseline.count == 6 ? db.baseline : Array(repeating: 5, count: 6))
    }
}
