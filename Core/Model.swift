import Foundation

struct Habit: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var symbol: String
    var originalName:String?
    var role:String{originalName ?? name}
    var unit: String
    var goal: Int
    var area: Int
    var secondaryAreas:[Int]?
    var weight = 1.0
    var weekdays = Array(1...7)
    var limit = false
    var enabled = true
    /// Horário rígido: só pontua cheio se marcado perto do horário da agenda (ex.: acordar, dormir).
    var strictTime: Bool?
    /// "N vezes por semana, qualquer dia" (ex.: sair com amigos 1x/semana). Aparece até bater a meta da semana
    /// e só conta ponto no dia em que é feito (não tira ponto nos outros dias).
    var perWeek: Int?
}
struct Entry: Codable, Identifiable {
    var id = UUID()
    var habit: UUID
    var time: Date
    var quantity = 1
    var volumeML:Int?
    var caffeineMG:Int?
    /// Quando o registro foi feito de fato (não editável). Usado na pontuação.
    var loggedAt: Date?
}
struct Day: Codable {
    var plan: [Habit]
    var entries: [Entry] = []
    var reduced = false
    func count(_ h: Habit) -> Int { entries.filter { $0.habit == h.id }.map(\.quantity).reduce(0,+) }
    func target(_ h: Habit) -> Int { reduced && !h.limit ? max(1,h.goal/2) : h.goal }
    var scored: [Habit] { plan.filter { !$0.limit && ($0.perWeek == nil || count($0) > 0) } }
    var earned: Double { scored.reduce(0) { $0 + $1.weight * min(1,Double(count($1))/Double(max(1,target($1)))) } }
    var possible: Double { scored.map(\.weight).reduce(0,+) }
}
struct ReadingEntry: Codable, Identifiable, Equatable {
    var id = UUID()
    var date: Date
    var book: String
    var pages: Int
    var summary: String
}
struct Review: Codable, Identifiable {
    var id = UUID()
    var date: Date
    var answers: [Double]
    var evidence: String
}
struct Slot: Codable, Identifiable {
    var id = UUID()
    var title: String
    var start: Int
    var duration: Int
    var days: [Int]
    var remind = false
    var onlyDate:Date?
    var leadMinutes:Int?
    /// Tocar como alarme (AlarmKit, iOS 26) no horário da atividade.
    var alarm:Bool?
    func applies(_ date:Date,calendar:Calendar = .current)->Bool{
        if let onlyDate{return calendar.isDate(onlyDate,inSameDayAs:date)}
        return days.contains(calendar.component(.weekday,from:date))
    }
    func overlaps(_ other: Slot) -> Bool {
        guard id != other.id,start < other.start + other.duration,other.start < start + duration else{return false}
        if let onlyDate{return other.applies(onlyDate)}
        if let date=other.onlyDate{return applies(date)}
        return !Set(days).isDisjoint(with:other.days)
    }
    var clock: String { String(format:"%02d:%02d",start/60,start%60) }
}
struct NotifyPrefs: Codable, Equatable {
    var enabled = true
    var leadMinutes = 10
    var wakeAlarm = false
    var faceLock = false
}
struct Profile: Codable {
    var name = ""
    var age = "19"
    var height = ""
    var weight = ""
    var objective = "Ganhar massa muscular"
    var activity = "Não informado"
    var glass = 350
    var coffee = 80
    var caffeine = 0
}
struct Database: Codable {
    var version = 1
    /// Respostas do onboarding personalizado (para reeditar o plano).
    var lifePlan: LifePlanAnswers?
    var notify: NotifyPrefs?
    var training: TrainingData?
    var runs: [RunRecord]?
    /// Alimentos montados pela IA (histórico: na próxima busca aparecem sem gastar IA).
    var customFoods: [FoodItem]?
    /// Diário de leitura: livro, páginas e resumo de cada registro.
    var readings: [ReadingEntry]?
    /// Atividades fora da rotina registradas pelo assistente.
    var extras: [ExtraActivity]?
    /// Check-ins com o assistente: como a pessoa está se sentindo ao longo do tempo.
    var checkins: [CheckIn]?
    /// Jejuns intermitentes (o último sem fim é o atual).
    var fasts: [FastingSession]?
    /// Meta semanal de corrida (km).
    var weeklyRunKm: Double?
    /// Do Apple Saúde (relógio/pulseira): noites de sono e treinos que não foram feitos pelo app.
    var sleepNights: [SleepNight]?
    var watchWorkouts: [WatchWorkout]?
    /// Plano do treinador de corrida.
    var runCoach: RunCoachPlan?
    /// Metas de nutrição calculadas no onboarding (kcal e macros).
    var nutritionPlan: NutritionPlanData?
    var focusSessions: [FocusSession]?
    var alarms:[AlarmRecord]?
    var ledger:Ledger?
    var experiences:[Experience]?
    var practices:[Practice]?
    var progression:Progression?
    var care = Care()
    var meals: [Meal] = []
    var favorites:[Meal]?
    var kcalGoal: Double?
    /// true = a pessoa digitou a meta (fixa). Sem isso, a meta é automática e acompanha o exercício.
    var kcalManual: Bool?
    var first: Date?
    var profile = Profile()
    var habits = Seeds.habits
    var slots = Seeds.slots
    var baseline = [4.0,4,4,3,5,2]
    var goals = [8.0,8,8,8,8,6]
    var reviews: [Review] = []
    var days: [String:Day] = [:]
    static let areas = ["Felicidade","Saúde física e mental","Propósito","Caráter e disciplina","Relacionamentos","Financeiro"]
    static func key(_ date: Date, _ cal: Calendar) -> String {
        let c = cal.dateComponents([.year,.month,.day], from: date)
        return String(format:"%04d-%02d-%02d",c.year!,c.month!,c.day!)
    }
    func day(_ date: Date, calendar: Calendar = .current) -> Day {
        let key = Self.key(date,calendar)
        if let stored = days[key] { return stored }
        guard let first, key >= Self.key(first,calendar) else { return Day(plan:[]) }
        let weekday = calendar.component(.weekday,from:date)
        return Day(plan:habits.filter { $0.enabled && $0.weekdays.contains(weekday) })
    }
    mutating func snapshot(through date: Date, calendar: Calendar = .current) {
        guard let first else { return }
        var cursor = calendar.startOfDay(for:first)
        while cursor <= date {
            let key = Self.key(cursor,calendar)
            if days[key] == nil { days[key] = day(cursor,calendar:calendar) }
            guard let next = calendar.date(byAdding:.day,value:1,to:cursor), next > cursor else { break }
            cursor = next
        }
    }
    func consistency(_ n: Int, ending date: Date, calendar: Calendar = .current) -> Double? {
        let window = (0..<n).compactMap { calendar.date(byAdding:.day,value: -$0,to:date) }.map { day($0,calendar:calendar) }
        let maxScore = window.map(\.possible).reduce(0,+)
        return maxScore > 0 ? window.map(\.earned).reduce(0,+)/maxScore : nil
    }
    static func smooth(_ previous: [Double], _ answers: [Double]) -> [Double] {
        guard answers.count == previous.count, answers.allSatisfy({ (0...10).contains($0) }) else { return previous }
        return zip(previous,answers).map { 0.7*$0.0 + 0.3*$0.1 }
    }
    var scores: [Double] { reviews.reduce(baseline) { Self.smooth($0,$1.answers) } }
}

// MARK: - Agenda: chaves estáveis, remarcação de um dia só e deslocamentos
extension Slot {
    static func norm(_ s: String) -> String { s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).trimmingCharacters(in: .whitespaces) }
    /// Identifica o horário mesmo quando a rotina é refeita (o id muda a cada reconstrução).
    var stableKey: String { Slot.norm(title) + "@" + String(start) }
    /// Deslocamento ("Ir andando para academia", "Voltar da academia"): não é a atividade em si.
    static func isCommute(_ title: String) -> Bool {
        let t = norm(title)
        return t.hasPrefix("ir ") || t.hasPrefix("ida ") || t.hasPrefix("voltar") || t.hasPrefix("volta ") || t.contains("andando para") || t.contains("caminho d")
    }
}
extension Database {
    /// Bloco da rotina que foi remarcado só neste dia (existe um compromisso com o mesmo nome na data).
    func overridden(_ slot: Slot, on day: Date, calendar: Calendar = .current) -> Bool {
        guard slot.onlyDate == nil else { return false }
        let t = Slot.norm(slot.title)
        return slots.contains { $0.onlyDate.map { calendar.isDate($0, inSameDayAs: day) } == true && Slot.norm($0.title) == t }
    }
}


/// Resumo de um check-in com o assistente (humor, energia e motivação de 1 a 5).
struct CheckIn: Codable, Equatable, Identifiable {
    var id = UUID()
    var date: Date
    var mood: Int
    var energy: Int?
    var motivation: Int?
    var summary: String
    var struggle: String?
}


extension Database {
    /// Quantas vezes o hábito foi feito na semana da data.
    func weekCount(_ h: Habit, on date: Date, calendar: Calendar = .current) -> Int {
        guard let week = calendar.dateInterval(of: .weekOfYear, for: date) else { return 0 }
        var n = 0
        var d = week.start
        while d < week.end {
            if let stored = days[Database.key(d, calendar)] { n += stored.entries.filter { $0.habit == h.id }.map(\.quantity).reduce(0, +) }
            guard let next = calendar.date(byAdding: .day, value: 1, to: d) else { break }
            d = next
        }
        return n
    }
    /// Hábito semanal já cumprido em outro dia da semana some de Hoje.
    func visible(_ h: Habit, on date: Date, calendar: Calendar = .current) -> Bool {
        guard let n = h.perWeek else { return true }
        return day(date, calendar: calendar).count(h) > 0 || weekCount(h, on: date, calendar: calendar) < n
    }
}
