import Foundation

// MARK: - Dados do relógio/pulseira que chegam pelo Apple Saúde (Amazfit/Zepp, Apple Watch, Garmin…)

/// Uma noite de sono (a data é a do dia em que a pessoa acordou).
struct SleepNight: Codable, Equatable, Identifiable {
    var id: String { day }
    /// "aaaa-mm-dd" do dia em que acordou.
    var day: String
    var bed: Date
    var wake: Date
    /// Minutos dormindo de fato (sem os acordados no meio).
    var asleep: Int
    var deep: Int?
    var rem: Int?
    var awake: Int?
    var source: String?
}

/// Treino feito com o relógio fora do app (musculação, bike, natação…). Corridas viram RunRecord.
struct WatchWorkout: Codable, Equatable, Identifiable {
    var id: String
    var kind: String
    var start: Date
    var end: Date
    var kcal: Int?
    var distance: Double?
    var avgHeartRate: Int?
    var source: String?
    var minutes: Int { max(0, Int(end.timeIntervalSince(start) / 60)) }
}

enum HealthMerge {
    /// Dois registros são o mesmo treino se se sobrepõem por pelo menos metade do menor.
    static func overlaps(_ a: (Date, Date), _ b: (Date, Date)) -> Bool {
        let inter = min(a.1, b.1).timeIntervalSince(max(a.0, b.0))
        let shortest = min(a.1.timeIntervalSince(a.0), b.1.timeIntervalSince(b.0))
        return inter > 0 && inter >= max(60, shortest * 0.5)
    }
    /// Junta noites novas às antigas (a mais nova de cada dia vence) e guarda só 60 dias.
    static func merge(_ old: [SleepNight], _ new: [SleepNight]) -> [SleepNight] {
        var byDay = Dictionary(old.map { ($0.day, $0) }, uniquingKeysWith: { a, _ in a })
        for n in new { byDay[n.day] = n }
        return Array(byDay.values.sorted { $0.day < $1.day }.suffix(60))
    }
    /// Junta sessões de sono (pedaços da noite) numa noite: começa no primeiro, termina no último.
    /// `parts`: (início, fim, estágio) com estágio "deep", "rem", "core", "asleep", "awake" ou "inBed".
    static func night(day: String, parts: [(Date, Date, String)], source: String?) -> SleepNight? {
        let sleep = parts.filter { $0.2 != "inBed" }
        guard let bed = sleep.map(\.0).min(), let wake = sleep.map(\.1).max() else { return nil }
        func minutes(_ stages: Set<String>) -> Int { Int(sleep.filter { stages.contains($0.2) }.reduce(0) { $0 + $1.1.timeIntervalSince($1.0) } / 60) }
        let asleep = minutes(["deep", "rem", "core", "asleep"])
        guard asleep >= 60 else { return nil }
        let deep = minutes(["deep"]), rem = minutes(["rem"]), awake = minutes(["awake"])
        return SleepNight(day: day, bed: bed, wake: wake, asleep: asleep, deep: deep > 0 ? deep : nil, rem: rem > 0 ? rem : nil, awake: awake > 0 ? awake : nil, source: source)
    }
}
