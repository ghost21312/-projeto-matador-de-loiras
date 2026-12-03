import Foundation

/// Estatísticas de corrida (estilo Strava): melhores marcas, totais e sequência de semanas.
enum RunStats {
    static let effortDistances: [(meters: Double, label: String)] = [(400, "400 m"), (1000, "1 km"), (1609.34, "1 milha"), (5000, "5 km"), (10000, "10 km"), (21097.5, "Meia maratona")]

    /// Menor tempo (s) para cobrir `target` metros em qualquer trecho da corrida (interpolando o início exato).
    static func best(_ points: [RunPoint], meters target: Double) -> Double? {
        let pts = points.sorted { $0.t < $1.t }
        guard pts.count > 1 else { return nil }
        var cum = [0.0]
        for (a, b) in zip(pts, pts.dropFirst()) { cum.append(cum[cum.count - 1] + RunMath.meters(a, b)) }
        guard let total = cum.last, total >= target else { return nil }
        var best: Double?
        var j = 0
        for i in 1..<pts.count where cum[i] >= target {
            while j + 1 < i && cum[i] - cum[j + 1] >= target { j += 1 }
            let need = cum[i] - target
            let seg = cum[j + 1] - cum[j]
            let frac = seg > 0 ? max(0, min(1, (need - cum[j]) / seg)) : 0
            let start = pts[j].t + frac * (pts[j + 1].t - pts[j].t)
            let dur = pts[i].t - start
            if dur > 0, best.map({ dur < $0 }) ?? true { best = dur }
        }
        return best
    }

    struct Effort: Equatable { var label: String; var meters: Double; var seconds: Double; var date: Date }
    /// Recordes pessoais em todas as corridas.
    static func bestEfforts(_ runs: [RunRecord]) -> [Effort] {
        effortDistances.compactMap { d in
            runs.compactMap { r in best(r.points, meters: d.meters).map { Effort(label: d.label, meters: d.meters, seconds: $0, date: r.start) } }
                .min { $0.seconds < $1.seconds }
        }
    }

    struct Totals: Equatable { var count = 0; var distance = 0.0; var duration = 0.0; var elevation = 0.0 }
    static func totals(_ runs: [RunRecord], from: Date, to: Date) -> Totals {
        runs.filter { $0.start >= from && $0.start < to }.reduce(into: Totals()) { t, r in
            t.count += 1; t.distance += r.distance; t.duration += r.duration; t.elevation += r.elevationGain
        }
    }

    /// Semanas seguidas com pelo menos uma atividade (a semana atual conta se já tiver uma; senão começa da anterior).
    static func weekStreak(_ dates: [Date], now: Date, calendar: Calendar = .current) -> Int {
        func week(_ d: Date) -> Date { calendar.dateInterval(of: .weekOfYear, for: d)?.start ?? calendar.startOfDay(for: d) }
        let weeks = Set(dates.map(week))
        var cursor = week(now)
        if !weeks.contains(cursor) { cursor = calendar.date(byAdding: .weekOfYear, value: -1, to: cursor) ?? cursor }
        var n = 0
        while weeks.contains(cursor) {
            n += 1
            guard let prev = calendar.date(byAdding: .weekOfYear, value: -1, to: cursor) else { break }
            cursor = prev
        }
        return n
    }
}

/// Calculadoras do treino (estilo Hevy).
enum GymCalc {
    static func round(_ kg: Double, to step: Double = 2.5) -> Double { (kg / step).rounded() * step }

    /// Séries de aquecimento até a carga de trabalho: barra vazia ×10, 50% ×5, 70% ×3, 85% ×1 (repetidas ou ≤ barra saem).
    static func warmup(work: Double, bar: Double = 20) -> [(weight: Double, reps: Int)] {
        guard work > bar else { return [] }
        var out: [(Double, Int)] = [(bar, 10)]
        for (pct, reps) in [(0.5, 5), (0.7, 3), (0.85, 1)] {
            let w = round(work * pct)
            if w > (out.last?.0 ?? 0), w < work { out.append((w, reps)) }
        }
        return out.map { (weight: $0.0, reps: $0.1) }
    }

    /// Anilhas por lado da barra (guloso com as anilhas comuns de academia). Sobra = o que não fecha.
    static func plates(total: Double, bar: Double = 20, available: [Double] = [25, 20, 15, 10, 5, 2.5, 1.25]) -> (perSide: [Double], leftover: Double) {
        var side = max(0, (total - bar) / 2)
        var out: [Double] = []
        for p in available.sorted(by: >) {
            while side + 1e-9 >= p { out.append(p); side -= p }
        }
        return (out, (side * 2 * 100).rounded() / 100)
    }
}

/// Jejum intermitente (estilo MyFitnessPal Premium).
struct FastingSession: Codable, Equatable, Identifiable {
    var id = UUID()
    var start: Date
    var end: Date?
    var goalHours: Int
    func hours(at now: Date) -> Double { (end ?? now).timeIntervalSince(start) / 3600 }
    func reached(at now: Date) -> Bool { hours(at: now) >= Double(goalHours) }
}
