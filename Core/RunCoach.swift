import Foundation

/// Treinador de corrida (estilo planos guiados): objetivo, dias da semana, ritmos pelo seu 5 km
/// e treinos com etapas (aquecimento, tiros, recuperação, desaquecimento).
/// Pensado para quem também faz academia (atleta híbrido): nada de treino forte de corrida no dia
/// seguinte ao treino de perna, e o longão longe dos treinos de qualidade.
enum RunCoach {
    enum Goal: String, Codable, CaseIterable, Identifiable {
        case start = "comecar", k5 = "5k", k10 = "10k", k21 = "21k", hybrid = "hibrido"
        var id: String { rawValue }
        var title: String {
            switch self {
            case .start: "Começar a correr"
            case .k5: "5 km"
            case .k10: "10 km"
            case .k21: "Meia maratona (21 km)"
            case .hybrid: "Híbrido: academia + corrida"
            }
        }
        var detail: String {
            switch self {
            case .start: "Do caminhar e correr até 30 min sem parar."
            case .k5: "Mais rápido nos 5 km."
            case .k10: "Correr 10 km bem, com ritmo."
            case .k21: "Resistência para 21 km."
            case .hybrid: "Melhorar o fôlego sem atrapalhar o ganho de força."
            }
        }
        var defaultWeeks: Int {
            switch self { case .start: 8; case .k5: 8; case .k10: 10; case .k21: 12; case .hybrid: 8 }
        }
    }

    enum Kind: String, Codable { case easy, recovery, intervals, tempo, long, runWalk, test, rest
        var title: String {
            switch self {
            case .easy: "Corrida leve"; case .recovery: "Regenerativo"; case .intervals: "Tiros"; case .tempo: "Ritmo forte (tempo run)"
            case .long: "Longão"; case .runWalk: "Corre e caminha"; case .test: "Teste de ritmo"; case .rest: "Descanso"
            }
        }
        var symbol: String {
            switch self {
            case .easy, .recovery: "figure.run"; case .intervals: "bolt.fill"; case .tempo: "speedometer"; case .long: "road.lanes"
            case .runWalk: "figure.walk"; case .test: "flag.checkered"; case .rest: "bed.double.fill"
            }
        }
        /// Treino de qualidade (forte): nunca no dia seguinte ao treino de perna.
        var hard: Bool { [.intervals, .tempo, .test].contains(self) }
    }

    struct Segment: Codable, Equatable {
        enum Part: String, Codable { case warmup, work, recover, cooldown, steady, walk }
        var part: Part
        /// Distância em metros (ou nil quando é por tempo).
        var meters: Double?
        /// Duração em segundos (quando não é por distância).
        var seconds: Double?
        /// Ritmo alvo (s/km); nil = caminhada/livre.
        var pace: Double?
        var label: String {
            switch part {
            case .warmup: "Aquecimento"; case .work: "Forte"; case .recover: "Recupera"; case .cooldown: "Desaquecimento"; case .steady: "Corrida"; case .walk: "Caminhada"
            }
        }
    }

    struct Session: Codable, Equatable, Identifiable {
        var id: String { key }
        /// "aaaa-mm-dd"
        var key: String
        var date: Date
        var week: Int
        var kind: Kind
        var title: String
        var detail: String
        var segments: [Segment]
        /// Distância estimada (km).
        var km: Double
        /// Por que o treino mudou (ex.: ontem foi perna).
        var note: String?
    }

    struct Paces: Equatable {
        var fiveK: Double      // s/km no 5 km
        var easy: Double { fiveK * 1.25 }
        var recovery: Double { fiveK * 1.33 }
        var long: Double { fiveK * 1.22 }
        var tempo: Double { fiveK * 1.07 }
        var interval: Double { fiveK * 0.98 }
        init(fiveKSeconds: Double) { fiveK = fiveKSeconds / 5 }
    }

    /// Estimativa do tempo de 5 km pelas corridas recentes (melhor esforço de 3 km ou mais, fórmula de Riegel).
    static func estimate5K(_ runs: [RunRecord], now: Date = Date(), days: Int = 45) -> Double? {
        let since = now.addingTimeInterval(-Double(days) * 86400)
        var best: Double?
        for r in runs where r.start >= since && r.distance >= 3000 && r.duration > 0 {
            let ratio: Double = 5000.0 / r.distance
            let t: Double = r.duration * pow(ratio, 1.06)
            guard t > 720, t < 3600 else { continue }
            if best == nil || t < best! { best = t }
        }
        return best
    }

    static func clock(_ secondsPerKm: Double?) -> String {
        guard let s = secondsPerKm, s.isFinite, s > 0 else { return "–:––" }
        let v = Int(s.rounded())
        return String(format: "%d:%02d", v / 60, v % 60)
    }
    static func dayKey(_ d: Date, _ cal: Calendar) -> String {
        let c = cal.dateComponents([.year, .month, .day], from: d)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    // MARK: - Semana

    /// Distância circular entre dois dias da semana (1 = domingo … 7 = sábado).
    static func gap(_ a: Int, _ b: Int) -> Int { let d = abs(a - b); return min(d, 7 - d) }

    /// Tipo de treino de cada dia escolhido. Longão no dia pedido; tiros e ritmo forte o mais longe
    /// possível do longão e um do outro; o resto é leve (e regenerativo quando são 6–7 dias).
    static func layout(runDays: [Int], longDay: Int, goal: Goal) -> [Int: Kind] {
        let days = Array(Set(runDays)).filter { (1...7).contains($0) }.sorted()
        guard !days.isEmpty else { return [:] }
        if goal == .start { return Dictionary(uniqueKeysWithValues: days.map { ($0, Kind.runWalk) }) }
        var out: [Int: Kind] = [:]
        let long = days.contains(longDay) ? longDay : days.last!
        out[long] = .long
        func pick(avoiding taken: [Int]) -> Int? {
            days.filter { out[$0] == nil }.max { a, b in
                let ga = taken.map { gap(a, $0) }.min() ?? 7, gb = taken.map { gap(b, $0) }.min() ?? 7
                return ga == gb ? abs(a - 3) > abs(b - 3) : ga < gb   // empate: perto de terça
            }
        }
        let quality = days.count >= 4 ? 2 : (days.count >= 2 ? 1 : 0)
        if quality >= 1, let d = pick(avoiding: [long]) { out[d] = .intervals }
        if quality >= 2, let d = pick(avoiding: out.keys.sorted()) { out[d] = .tempo }
        var easyLeft = days.filter { out[$0] == nil }
        // Com 6–7 corridas: o dia depois do longão vira regenerativo.
        if days.count >= 6, let after = easyLeft.first(where: { $0 == long % 7 + 1 }) { out[after] = .recovery; easyLeft.removeAll { $0 == after } }
        for d in easyLeft { out[d] = .easy }
        return out
    }

    // MARK: - Treinos

    /// Fator de progressão da semana (0 → 1), com semana leve a cada 4 e polimento na última.
    static func load(week: Int, of weeks: Int) -> Double {
        let build = max(1, weeks - 1)
        var f = Double(min(week, build) - 1) / Double(max(1, build - 1))
        // Semana leve: 70% da semana anterior.
        if week % 4 == 0 && week < weeks { f = Double(week - 2) / Double(max(1, build - 1)) * 0.7 }
        if week == weeks && weeks > 3 { f = 0.45 }
        return max(0, min(1, f))
    }

    static func session(kind: Kind, goal: Goal, week: Int, weeks: Int, paces p: Paces, date: Date, calendar cal: Calendar) -> Session {
        let f = load(week: week, of: weeks)
        func lerp(_ a: Double, _ b: Double) -> Double { a + (b - a) * f }
        let (easyKm, longStart, longEnd): (Double, Double, Double) = {
            switch goal {
            case .start, .k5: return (4, 5, 8)
            case .hybrid: return (5, 6, 11)
            case .k10: return (5.5, 8, 14)
            case .k21: return (7, 10, 19)
            }
        }()
        let warm = Segment(part: .warmup, meters: 1500, pace: p.easy), cool = Segment(part: .cooldown, meters: 1000, pace: p.easy)
        var segs: [Segment] = []
        var title = kind.title, detail = ""
        switch kind {
        case .rest:
            detail = "Descanso da corrida. Sono e alimentação contam como treino."
        case .easy:
            let km = (lerp(easyKm, easyKm * 1.35) * 2).rounded() / 2
            segs = [Segment(part: .steady, meters: km * 1000, pace: p.easy)]
            detail = "\(fmt(km)) km bem confortável (\(clock(p.easy))/km). Dá pra conversar correndo."
        case .recovery:
            let km = max(3, (easyKm * 0.7 * 2).rounded() / 2)
            segs = [Segment(part: .steady, meters: km * 1000, pace: p.recovery)]
            detail = "\(fmt(km)) km bem devagar (\(clock(p.recovery))/km) só pra soltar as pernas."
        case .long:
            let km = (lerp(longStart, longEnd) * 2).rounded() / 2
            segs = [Segment(part: .steady, meters: km * 1000, pace: p.long)]
            title = "Longão de \(fmt(km)) km"
            detail = "Constante e tranquilo (\(clock(p.long))/km). O objetivo é tempo em pé, não velocidade."
        case .intervals:
            let (reps, meters, rest): (Int, Double, Double) = {
                switch goal {
                case .k5, .hybrid, .start: return (Int(lerp(6, 10).rounded()), 400, 90)
                case .k10: return (Int(lerp(5, 7).rounded()), 800, 120)
                case .k21: return (Int(lerp(4, 6).rounded()), 1000, 120)
                }
            }()
            segs.append(warm)
            for i in 0..<reps {
                segs.append(Segment(part: .work, meters: meters, pace: p.interval))
                if i < reps - 1 { segs.append(Segment(part: .recover, seconds: rest, pace: nil)) }
            }
            segs.append(cool)
            title = "Tiros \(reps)× \(Int(meters)) m"
            detail = "\(reps) tiros de \(Int(meters)) m a \(clock(p.interval))/km com \(Int(rest)) s andando/trotando entre eles."
        case .tempo:
            let lo: Double = goal == .k21 ? 20 : 15
            let hi: Double = goal == .k21 ? 40 : (goal == .k10 ? 30 : 24)
            let raw: Double = lerp(lo, hi) / 2
            let minutes: Double = raw.rounded() * 2
            segs = [warm, Segment(part: .work, seconds: minutes * 60, pace: p.tempo), cool]
            title = "Ritmo forte \(Int(minutes)) min"
            detail = "\(Int(minutes)) min a \(clock(p.tempo))/km: forte mas controlado, frases curtas."
        case .runWalk:
            let run: Double = lerp(60, 600)
            let walk: Double = lerp(90, 60)
            let reps = Int(lerp(8, 3).rounded())
            for i in 0..<reps {
                segs.append(Segment(part: .steady, seconds: (run / 30).rounded() * 30, pace: p.easy))
                if i < reps - 1 { segs.append(Segment(part: .walk, seconds: (walk / 30).rounded() * 30, pace: nil)) }
            }
            if week == weeks { segs = [Segment(part: .steady, seconds: 30 * 60, pace: p.easy)] }
            let r = Int((run / 30).rounded() * 30)
            title = week == weeks ? "30 min sem parar" : "Corre \(r >= 60 ? "\(r / 60) min" : "\(r) s") / caminha"
            detail = week == weeks ? "O grande dia: 30 minutos correndo leve." : "\(reps) blocos de corrida leve com caminhada entre eles."
        case .test:
            segs = [warm, Segment(part: .work, meters: 5000, pace: p.fiveK), cool]
            title = "Teste de 5 km"
            detail = "Dê o seu melhor nos 5 km. O resultado recalcula seus ritmos."
        }
        var meters = 0.0
        for seg in segs {
            if let m = seg.meters { meters += m; continue }
            let secs: Double = seg.seconds ?? 0
            let pace: Double = seg.pace ?? (p.recovery * 1.6)
            meters += secs / pace * 1000
        }
        let km = meters / 1000
        return Session(key: dayKey(date, cal), date: date, week: week, kind: kind, title: title, detail: detail, segments: segs, km: (km * 10).rounded() / 10)
    }
    private static func fmt(_ km: Double) -> String { km == km.rounded() ? String(Int(km)) : String(format: "%.1f", km).replacingOccurrences(of: ".", with: ",") }

    /// Plano completo, semana a semana, a partir da segunda-feira da semana de início.
    static func plan(_ p: RunCoachPlan, fiveK: Double, calendar cal: Calendar = .current) -> [Session] {
        let paces = Paces(fiveKSeconds: fiveK)
        let kinds = layout(runDays: p.runDays, longDay: p.longDay, goal: p.goal)
        var out: [Session] = []
        let start = cal.startOfDay(for: p.start)
        for offset in 0..<(p.weeks * 7) {
            guard let date = cal.date(byAdding: .day, value: offset, to: start) else { continue }
            let week = offset / 7 + 1
            let wd = cal.component(.weekday, from: date)
            guard var kind = kinds[wd] else { continue }
            // Última semana de 5 km/10 km: teste no lugar dos tiros.
            if week == p.weeks && kind == .intervals && [.k5, .k10, .hybrid].contains(p.goal) { kind = .test }
            out.append(session(kind: kind, goal: p.goal, week: week, weeks: p.weeks, paces: paces, date: date, calendar: cal))
        }
        return out
    }

    /// Ajuste do dia: treino forte depois de perna (ou com a pessoa "não 100%") vira leve.
    static func adapt(_ s: Session, legsYesterday: Bool, notFeelingWell: Bool, fiveK: Double, goal: Goal, weeks: Int, calendar cal: Calendar = .current) -> Session {
        let paces = Paces(fiveKSeconds: fiveK)
        if notFeelingWell {
            var r = session(kind: s.kind == .rest ? .rest : .recovery, goal: goal, week: s.week, weeks: weeks, paces: paces, date: s.date, calendar: cal)
            r.note = "Você disse que não está 100%: hoje é só soltar (ou descansar, se doer)."
            return r
        }
        if legsYesterday && s.kind.hard {
            var r = session(kind: .easy, goal: goal, week: s.week, weeks: weeks, paces: paces, date: s.date, calendar: cal)
            r.note = "Ontem foi treino de perna: o treino forte virou leve para não acumular fadiga."
            return r
        }
        return s
    }
}

/// Plano de corrida salvo da pessoa.
struct RunCoachPlan: Codable, Equatable {
    var goal: RunCoach.Goal
    var start: Date
    var weeks: Int
    /// Dias de corrida (1 = domingo … 7 = sábado).
    var runDays: [Int]
    var longDay: Int
    /// Tempo de 5 km informado/estimado (s). Recalculado quando você corre mais rápido.
    var fiveK: Double
    /// Dias marcados como "não estou 100%".
    var unwell: [String]? = nil
    /// Dias em que o treino foi concluído → id da corrida.
    var done: [String: UUID]? = nil
}
