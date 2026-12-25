import Foundation

// MARK: - Treino (rotinas, sessões, calorias e volume por músculo)

/// Exercício da base free-exercise-db (domínio público). Campos curtos para o JSON embutido.
struct ExerciseInfo: Codable, Identifiable, Hashable {
    var id: String
    var n: String
    var pt: String?
    var p: [String]
    var s: [String]
    var e: String
    var c: String
    var i: Int
    var name: String { pt ?? n }
    var primary: [Muscle] { p.compactMap(Muscle.init(rawValue:)) }
    var secondary: [Muscle] { s.compactMap(Muscle.init(rawValue:)) }
    /// Foto do exercício hospedada pelo projeto free-exercise-db.
    func imageURL(_ index: Int = 0) -> URL? {
        URL(string: "https://raw.githubusercontent.com/yuhonas/free-exercise-db/main/exercises/\(id)/\(index).jpg")
    }
}

enum Muscle: String, Codable, CaseIterable, Comparable {
    case chest, shoulders, biceps, triceps, forearms, abdominals, lats, traps, neck
    case quadriceps, hamstrings, glutes, calves, adductors, abductors
    case middleBack = "middle back", lowerBack = "lower back"
    var name: String {
        switch self {
        case .chest: "Peito"; case .shoulders: "Ombros"; case .biceps: "Bíceps"; case .triceps: "Tríceps"
        case .forearms: "Antebraço"; case .abdominals: "Abdômen"; case .lats: "Dorsais"; case .traps: "Trapézio"
        case .neck: "Pescoço"; case .quadriceps: "Quadríceps"; case .hamstrings: "Posteriores"; case .glutes: "Glúteos"
        case .calves: "Panturrilhas"; case .adductors: "Adutores"; case .abductors: "Abdutores"
        case .middleBack: "Meio das costas"; case .lowerBack: "Lombar"
        }
    }
    static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }
}

enum Equipment {
    static let names = ["barbell": "Barra", "dumbbell": "Halteres", "cable": "Polia", "machine": "Máquina", "body only": "Peso corporal",
                        "kettlebells": "Kettlebell", "bands": "Elástico", "e-z curl bar": "Barra W", "medicine ball": "Medicine ball",
                        "exercise ball": "Bola suíça", "foam roll": "Rolo", "other": "Outros"]
    static func name(_ key: String) -> String { names[key] ?? key.capitalized }
}

struct SetPlan: Codable, Equatable, Identifiable {
    var id = UUID()
    var reps = 10
    var weight: Double?
}
struct RoutineExercise: Codable, Equatable, Identifiable {
    var id = UUID()
    var exercise: String
    var name: String
    var sets: [SetPlan]
    var rest = 90
    var notes = ""
    /// Seção da rotina (ex.: "Peito", "Ombro", "Tríceps").
    var group: String?
    /// Exercício sugerido pelo app para completar o treino.
    var suggested: Bool?
}
struct Routine: Codable, Equatable, Identifiable {
    var id = UUID()
    var name: String
    var detail: String
    var exercises: [RoutineExercise]
}

struct WorkoutSet: Codable, Equatable, Identifiable {
    var id = UUID()
    var weight: Double?
    var reps: Int
    var done = false
    var doneAt: Date?
}
struct WorkoutExercise: Codable, Equatable, Identifiable {
    var id = UUID()
    var exercise: String
    var name: String
    var primary: [Muscle]
    var secondary: [Muscle]
    var sets: [WorkoutSet]
    var rest = 90
    var group: String?
    /// Exercício original da rotina quando a pessoa trocou durante o treino (para perguntar se vira padrão).
    var swappedFrom: String? = nil
}
struct Workout: Codable, Equatable, Identifiable {
    var id = UUID()
    var routine: String
    var start: Date
    var end: Date?
    var exercises: [WorkoutExercise]
    var vigorous = false
    var kcal: Int?
    /// Músicas tocadas durante o treino (Spotify).
    var tracks: [MusicTrack]? = nil
    /// Cardio feito dentro do treino (esteira, bike…).
    var cardio: [CardioBlock]? = nil
    var cardioMinutes: Int { (cardio ?? []).reduce(0) { $0 + $1.minutes } }
    var doneSets: Int { exercises.flatMap(\.sets).filter(\.done).count }
    /// Volume = soma de carga × repetições das séries feitas (kg).
    var volume: Double { exercises.flatMap(\.sets).filter(\.done).reduce(0) { $0 + ($1.weight ?? 0) * Double($1.reps) } }
}

/// Bloco de cardio no treino. Velocidade e inclinação valem para esteira.
struct CardioBlock: Codable, Equatable, Identifiable {
    enum Kind: String, Codable, CaseIterable { case esteira, bike, eliptico, escada, corda, outro
        var title: String { ["esteira": "Esteira", "bike": "Bike", "eliptico": "Elíptico", "escada": "Escada", "corda": "Corda", "outro": "Outro cardio"][rawValue] ?? rawValue }
        var symbol: String { ["esteira": "figure.walk.treadmill", "bike": "figure.indoor.cycle", "eliptico": "figure.elliptical", "escada": "figure.stair.stepper", "corda": "figure.jumprope", "outro": "heart.circle"][rawValue] ?? "heart.circle" }
    }
    var id = UUID()
    var kind: Kind = .esteira
    var minutes: Int = 20
    var speed: Double?
    var incline: Double?
    var kcal: Int?
    var summary: String {
        var t = "\(kind.title) · \(minutes) min"
        if let speed { t += " · " + String(format: "%g", speed).replacingOccurrences(of: ".", with: ",") + " km/h" }
        if let incline, incline > 0 { t += " · " + String(format: "%g", incline).replacingOccurrences(of: ".", with: ",") + "%" }
        return t
    }
}

struct TrainingData: Codable, Equatable {
    var split: String?
    var routines: [Routine] = []
    var workouts: [Workout] = []
    var active: Workout?
}

enum TrainingMath {
    /// MET do Compendium of Physical Activities 2024: 02054 (vários exercícios, 8–15 repetições) = 3,5.
    /// "Intenso" = 5,0: o 02050 (6,0) é medido sem os descansos entre séries, que somam metade de uma sessão longa.
    /// Gasto LÍQUIDO: (MET − 1) × kg × horas. O 1 MET de repouso já está na TMB × 1,2 da meta (sem isso contaria duas vezes).
    static func calories(weightKg: Double?, start: Date, end: Date, vigorous: Bool) -> Int? {
        guard let kg = weightKg, (25...350).contains(kg) else { return nil }
        let hours = max(0, end.timeIntervalSince(start)) / 3600
        return (((vigorous ? 5.0 : 3.5) - 1) * kg * min(hours, 3)).roundedDown
    }

    /// MET do cardio. Esteira pelas equações do ACSM (caminhada até 8 km/h, corrida acima), com inclinação;
    /// demais pelo Compendium 2024 (bike moderada 7,0; elíptico 5,0; escada 9,0; corda 11,8; outro 5,0).
    static func cardioMET(_ c: CardioBlock) -> Double {
        switch c.kind {
        case .esteira:
            guard let kmh = c.speed.map({ min($0, 25) }), kmh > 0 else { return 4.5 }
            let mpm = kmh * 1000 / 60, grade = max(0, min(c.incline ?? 0, 30)) / 100
            let vo2 = kmh <= 8 ? 0.1 * mpm + 1.8 * mpm * grade + 3.5 : 0.2 * mpm + 0.9 * mpm * grade + 3.5
            return vo2 / 3.5
        case .bike: return 7.0
        case .eliptico: return 5.0
        case .escada: return 9.0
        case .corda: return 11.8
        case .outro: return 5.0
        }
    }
    static func cardioCalories(_ c: CardioBlock, weightKg: Double?) -> Int? {
        guard let kg = weightKg, (25...350).contains(kg) else { return nil }
        // Líquido: tira o 1 MET de repouso, que a meta já conta.
        return (max(0, cardioMET(c) - 1) * kg * Double(max(0, min(c.minutes, 300))) / 60).roundedDown
    }
    /// Total do treino: musculação no tempo que sobra + cada bloco de cardio (sem contar o mesmo tempo duas vezes).
    static func workoutCalories(_ w: Workout, weightKg: Double?, end: Date) -> Int? {
        // Treino esquecido aberto: conta só até 10 min depois da última série feita.
        var end = end
        if let last = w.exercises.flatMap(\.sets).compactMap(\.doneAt).filter({ $0 > w.start }).max() {
            end = min(end, last.addingTimeInterval(10 * 60 + Double(w.cardioMinutes * 60)))
        }
        let cardioSeconds = Double(w.cardioMinutes * 60)
        let strengthEnd = max(w.start, end.addingTimeInterval(-cardioSeconds))
        guard let strength = calories(weightKg: weightKg, start: w.start, end: strengthEnd, vigorous: w.vigorous) else { return nil }
        return strength + (w.cardio ?? []).compactMap { cardioCalories($0, weightKg: weightKg) }.reduce(0, +)
    }

    /// Séries feitas por músculo (principal = 1, secundário = 0,5) entre `from` e `to`.
    static func muscleVolume(_ workouts: [Workout], from: Date, to: Date) -> [Muscle: Double] {
        var result: [Muscle: Double] = [:]
        for w in workouts where w.start >= from && w.start < to {
            for ex in w.exercises {
                let done = Double(ex.sets.filter(\.done).count)
                guard done > 0 else { continue }
                for m in ex.primary { result[m, default: 0] += done }
                for m in ex.secondary { result[m, default: 0] += done * 0.5 }
            }
        }
        return result
    }

    /// Começa uma sessão a partir da rotina (copia séries planejadas).
    static func start(_ routine: Routine, info: (String) -> ExerciseInfo?, at date: Date) -> Workout {
        Workout(routine: routine.name, start: date, exercises: routine.exercises.map { item in
            let ex = info(item.exercise)
            return WorkoutExercise(exercise: item.exercise, name: item.name, primary: ex?.primary ?? [], secondary: ex?.secondary ?? [],
                                   sets: item.sets.map { WorkoutSet(weight: $0.weight, reps: $0.reps) }, rest: item.rest, group: item.group)
        })
    }

    // MARK: Cargas: última vez, carga "fantasma" e progressão
    /// Séries feitas na última vez em que o exercício apareceu (antes de `before`).
    static func previous(_ exercise: String, in workouts: [Workout], before: Date) -> [WorkoutSet]? {
        for w in workouts.filter({ $0.start < before }).sorted(by: { $0.start > $1.start }) {
            if let ex = w.exercises.first(where: { $0.exercise == exercise }) {
                let done = ex.sets.filter(\.done)
                if !done.isEmpty { return done }
            }
        }
        return nil
    }
    /// Carga sugerida para a série `index`: a já digitada numa série anterior deste treino;
    /// senão o recorde (maior carga já feita no exercício); sem recorde, a da mesma série na última vez.
    static func ghostWeight(sets: [WorkoutSet], index: Int, previous: [WorkoutSet]?, best: Double? = nil) -> Double? {
        if index > 0, let typed = sets.prefix(index).last(where: { $0.weight != nil })?.weight { return typed }
        if let best, best > 0 { return best }
        guard let previous, !previous.isEmpty else { return nil }
        return (index < previous.count ? previous[index] : previous[previous.count - 1]).weight
    }
    /// Maior carga já feita (séries concluídas) no exercício antes de `before`.
    static func bestWeight(_ exercise: String, in workouts: [Workout], before: Date = .distantFuture) -> Double? {
        workouts.filter { $0.start < before }.flatMap { $0.exercises.filter { $0.exercise == exercise }.flatMap(\.sets) }
            .filter(\.done).compactMap(\.weight).filter { $0 > 0 }.max()
    }
    /// 1RM estimado (Epley, 1985): carga × (1 + reps/30).
    static func oneRM(weight: Double, reps: Int) -> Double { reps <= 1 ? weight : weight * (1 + Double(reps) / 30) }

    struct LiftPoint: Equatable { var date: Date; var weight: Double; var reps: Int; var oneRM: Double }
    /// Melhor série (maior 1RM estimado) de cada treino com o exercício, em ordem de data.
    static func progress(_ exercise: String, in workouts: [Workout]) -> [LiftPoint] {
        workouts.sorted { $0.start < $1.start }.compactMap { w in
            let sets = w.exercises.filter { $0.exercise == exercise }.flatMap(\.sets).filter { $0.done && ($0.weight ?? 0) > 0 }
            guard let best = sets.max(by: { oneRM(weight: $0.weight ?? 0, reps: $0.reps) < oneRM(weight: $1.weight ?? 0, reps: $1.reps) }), let kg = best.weight else { return nil }
            return LiftPoint(date: w.start, weight: kg, reps: best.reps, oneRM: oneRM(weight: kg, reps: best.reps))
        }
    }
    struct Tracked: Identifiable, Equatable { var id: String; var name: String; var last: LiftPoint; var change: Double?; var sessions: Int }
    /// Exercícios com carga registrada, do mais recente para o mais antigo, com a variação da carga máxima em relação à vez anterior.
    static func tracked(_ workouts: [Workout]) -> [Tracked] {
        var names: [String: String] = [:]
        var lastDate: [String: Date] = [:]
        for w in workouts { for e in w.exercises where e.sets.contains(where: { $0.done && ($0.weight ?? 0) > 0 }) {
            names[e.exercise] = e.name; lastDate[e.exercise] = max(lastDate[e.exercise] ?? .distantPast, w.start)
        } }
        return names.keys.compactMap { id -> Tracked? in
            let points = progress(id, in: workouts)
            guard let last = points.last else { return nil }
            let change = points.count > 1 ? last.weight - points[points.count - 2].weight : nil
            return Tracked(id: id, name: names[id] ?? id, last: last, change: change, sessions: points.count)
        }.sorted { ($0.last.date, $0.name) > ($1.last.date, $1.name) }
    }

    // MARK: Rodízio e resumo do plano
    /// Próxima rotina do rodízio (depois da última feita). Sem histórico: a primeira.
    static func next(_ routines: [Routine], after workouts: [Workout]) -> Routine? {
        guard !routines.isEmpty else { return nil }
        guard let last = workouts.sorted(by: { $0.start > $1.start }).first(where: { w in routines.contains { $0.name == w.routine } }),
              let i = routines.firstIndex(where: { $0.name == last.routine }) else { return routines[0] }
        return routines[(i + 1) % routines.count]
    }

    struct Brief: Equatable {
        struct Session: Equatable { var name: String; var exercises: Int; var sets: Int; var minutes: Int; var groups: [String] }
        var sessions: [Session]
        /// Séries por semana em cada músculo (principal = 1, secundário = 0,5).
        var weekly: [Muscle: Double]
        var perWeek: Double
        var low: [Muscle] { weekly.filter { $0.value > 0 && $0.value < 10 }.keys.sorted() }
        var high: [Muscle] { weekly.filter { $0.value > 20 }.keys.sorted() }
    }
    /// Resumo para explicar um plano: séries e tempo por sessão e séries semanais por músculo
    /// considerando `days` treinos por semana em rodízio.
    static func brief(_ routines: [Routine], days: Int, info: (String) -> ExerciseInfo?) -> Brief {
        let perWeek = routines.isEmpty ? 0 : Double(days) / Double(routines.count)
        var weekly: [Muscle: Double] = [:]
        let sessions = routines.map { r -> Brief.Session in
            let sets = r.exercises.reduce(0) { $0 + $1.sets.count }
            // Cada série ≈ 40 s de execução + o descanso.
            let seconds = r.exercises.reduce(0) { $0 + $1.sets.count * (40 + $1.rest) }
            for e in r.exercises {
                let ex = info(e.exercise)
                for m in ex?.primary ?? [] { weekly[m, default: 0] += Double(e.sets.count) * perWeek }
                for m in ex?.secondary ?? [] { weekly[m, default: 0] += Double(e.sets.count) * perWeek * 0.5 }
            }
            var groups: [String] = []
            for g in r.exercises.compactMap(\.group) where !groups.contains(g) { groups.append(g) }
            return .init(name: r.name, exercises: r.exercises.count, sets: sets, minutes: Int((Double(seconds) / 60).rounded()), groups: groups)
        }
        return Brief(sessions: sessions, weekly: weekly, perWeek: perWeek)
    }
}

private extension Double { var roundedDown: Int { Int(self.rounded(.down)) } }

// MARK: - Divisões prontas
enum SplitTemplate: String, CaseIterable, Identifiable {
    case abc, ppl, arthur, upperLower
    var id: String { rawValue }
    var title: String {
        switch self { case .abc: "ABC"; case .ppl: "Push / Pull / Legs"; case .arthur: "PPL do Arthur"; case .upperLower: "Upper / Lower" }
    }
    var summary: String {
        switch self {
        case .abc: "A: peito, ombro e tríceps · B: costas e bíceps · C: pernas e abdômen"
        case .ppl: "Push: empurrar (peito, ombro, tríceps) · Pull: puxar (costas, bíceps) · Legs: pernas"
        case .arthur: "Push: peito, ombro e tríceps · Pull: costas e bíceps · Legs: pernas e abdômen · 3x12, em rodízio de segunda a sexta"
        case .upperLower: "Upper: parte de cima · Lower: parte de baixo · alterna 4x por semana"
        }
    }
    var frequency: String {
        switch self { case .abc: "3 a 6x por semana"; case .ppl: "3 a 6x por semana"; case .arthur: "5x por semana (seg a sex)"; case .upperLower: "4x por semana" }
    }
    typealias Item = (String, String, Int, Int)
    private static func items(_ list: [Item]) -> [RoutineExercise] {
        list.map { RoutineExercise(exercise: $0.0, name: $0.1, sets: Array(repeating: SetPlan(reps: $0.3), count: $0.2)) }
    }
    static let chest: [Item] = [("Barbell_Bench_Press_-_Medium_Grip", "Supino reto com barra", 4, 8), ("Incline_Dumbbell_Press", "Supino inclinado com halteres", 3, 10), ("Cable_Crossover", "Crossover na polia", 3, 12)]
    static let shoulders: [Item] = [("Dumbbell_Shoulder_Press", "Desenvolvimento com halteres", 3, 10), ("Side_Lateral_Raise", "Elevação lateral", 3, 12)]
    static let triceps: [Item] = [("Triceps_Pushdown_-_Rope_Attachment", "Tríceps corda", 3, 12), ("Cable_Rope_Overhead_Triceps_Extension", "Tríceps francês na corda", 3, 12)]
    static let back: [Item] = [("Wide-Grip_Lat_Pulldown", "Puxada frontal aberta", 4, 10), ("Bent_Over_Barbell_Row", "Remada curvada com barra", 3, 8), ("Seated_Cable_Rows", "Remada baixa na polia", 3, 10), ("Face_Pull", "Face pull", 3, 15)]
    static let biceps: [Item] = [("Barbell_Curl", "Rosca direta", 3, 10), ("Hammer_Curls", "Rosca martelo", 3, 12)]
    static let legs: [Item] = [("Barbell_Squat", "Agachamento livre", 4, 8), ("Leg_Press", "Leg press", 3, 12), ("Romanian_Deadlift", "Levantamento terra romeno", 3, 10), ("Leg_Extensions", "Cadeira extensora", 3, 12), ("Lying_Leg_Curls", "Mesa flexora", 3, 12), ("Standing_Calf_Raises", "Panturrilha em pé", 4, 15)]
    static let abs: [Item] = [("Hanging_Leg_Raise", "Elevação de pernas na barra", 3, 12), ("Plank", "Prancha", 3, 1)]

    /// Exercício com seção, carga e descanso.
    private static func item(_ id: String, _ name: String, _ group: String, sets: Int = 3, reps: Int = 12, kg: Double? = nil,
                             rest: Int = 90, suggested: Bool = false, notes: String = "") -> RoutineExercise {
        RoutineExercise(exercise: id, name: name, sets: Array(repeating: SetPlan(reps: reps, weight: kg), count: sets), rest: rest,
                        notes: notes, group: group, suggested: suggested ? true : nil)
    }
    /// Treino do Arthur (PPL). Os marcados como sugeridos completam a sessão.
    static let arthurRoutines: [Routine] = [
        Routine(name: "Push", detail: "Peito, ombro e tríceps", exercises: [
            item("Incline_Dumbbell_Press", "Supino inclinado com halteres", "Peito", rest: 120),
            item("Cable_Crossover", "Crossover na polia alta", "Peito"),
            item("Low_Cable_Crossover", "Crossover na polia baixa (peito superior)", "Peito"),
            item("Seated_Dumbbell_Press", "Desenvolvimento sentado com halteres", "Ombro", rest: 120),
            item("Front_Dumbbell_Raise", "Elevação frontal sentado", "Ombro", rest: 60),
            item("Machine_Shoulder_Military_Press", "Desenvolvimento na máquina", "Ombro", notes: "Carga total das anilhas (ex.: 2 de 10 = 20 kg)."),
            item("Side_Lateral_Raise", "Elevação lateral", "Ombro", reps: 15, rest: 60, suggested: true,
                 notes: "Sugestão: os desenvolvimentos e a frontal já pegam a parte da frente do ombro; a lateral dá largura."),
            item("Triceps_Pushdown", "Tríceps na polia com barra W", "Tríceps", rest: 60),
            item("Cable_Rope_Overhead_Triceps_Extension", "Tríceps francês na polia (barra W)", "Tríceps", rest: 60),
            item("Dips_-_Triceps_Version", "Paralelas no Gravitron (tríceps)", "Tríceps", reps: 10, suggested: true,
                 notes: "Sugestão para fechar o tríceps com um exercício composto."),
        ]),
        Routine(name: "Pull", detail: "Costas e bíceps", exercises: [
            item("Pullups", "Barra fixa no Gravitron", "Costas", rest: 120),
            item("Wide-Grip_Lat_Pulldown", "Puxada alta na polia", "Costas"),
            item("Seated_Cable_Rows", "Remada baixa com triângulo", "Costas"),
            item("Face_Pull", "Face pull", "Costas", reps: 15, rest: 60, suggested: true,
                 notes: "Sugestão: posterior de ombro e postura, que o Push não trabalha."),
            item("Machine_Preacher_Curls", "Rosca Scott na máquina", "Bíceps", notes: "Última série até a falha."),
            item("Hammer_Curls", "Rosca martelo", "Bíceps", rest: 60, suggested: true),
            item("Incline_Dumbbell_Curl", "Rosca inclinada com halteres", "Bíceps", rest: 60, suggested: true),
        ]),
        Routine(name: "Legs", detail: "Pernas e abdômen", exercises: [
            item("Smith_Machine_Squat", "Agachamento no Smith", "Quadríceps", reps: 10, rest: 150,
                 notes: "Comece leve para aprender o movimento: desça até a coxa ficar paralela ao chão."),
            item("Leg_Press", "Leg press", "Quadríceps", rest: 120),
            item("Leg_Extensions", "Cadeira extensora", "Quadríceps"),
            item("Romanian_Deadlift", "Stiff (terra romeno)", "Posteriores e glúteos", reps: 10, rest: 120,
                 notes: "Coluna reta, desça a barra rente às pernas até sentir alongar atrás da coxa."),
            item("Seated_Leg_Curl", "Cadeira flexora", "Posteriores e glúteos"),
            item("Standing_Calf_Raises", "Panturrilha em pé", "Panturrilha", reps: 15, rest: 60),
            item("Cable_Crunch", "Abdominal na polia", "Abdômen", reps: 15, rest: 60),
            item("Hanging_Leg_Raise", "Elevação de pernas na barra", "Abdômen", rest: 60),
        ]),
    ]

    var routines: [Routine] {
        let s = Self.self
        switch self {
        case .abc:
            return [Routine(name: "A · Peito, ombro e tríceps", detail: "Empurrar", exercises: s.items(s.chest + s.shoulders + s.triceps)),
                    Routine(name: "B · Costas e bíceps", detail: "Puxar", exercises: s.items(s.back + s.biceps)),
                    Routine(name: "C · Pernas e abdômen", detail: "Pernas", exercises: s.items(s.legs + s.abs))]
        case .ppl:
            return [Routine(name: "Push", detail: "Peito, ombro e tríceps", exercises: s.items(s.chest + s.shoulders + s.triceps)),
                    Routine(name: "Pull", detail: "Costas, bíceps e posterior de ombro", exercises: s.items(s.back + s.biceps)),
                    Routine(name: "Legs", detail: "Quadríceps, posteriores, glúteos e panturrilhas", exercises: s.items(s.legs))]
        case .arthur:
            return Self.arthurRoutines
        case .upperLower:
            return [Routine(name: "Upper A", detail: "Peito, costas, ombros e braços", exercises: s.items([s.chest[0], s.back[1], s.shoulders[0], s.back[0], s.biceps[0], s.triceps[0]])),
                    Routine(name: "Lower A", detail: "Pernas com ênfase em quadríceps", exercises: s.items([s.legs[0], s.legs[1], s.legs[3], s.legs[4], s.legs[5], s.abs[0]])),
                    Routine(name: "Upper B", detail: "Peito, costas, ombros e braços", exercises: s.items([s.chest[1], s.back[2], s.shoulders[1], s.back[3], s.biceps[1], s.triceps[1]])),
                    Routine(name: "Lower B", detail: "Pernas com ênfase em posteriores e glúteos", exercises: s.items([s.legs[2], s.legs[1], s.legs[4], s.legs[5], s.abs[1]]))]
        }
    }
}


/// Trocas de exercício: alternativas que trabalham o mesmo músculo principal.
enum ExerciseSwap {
    /// Até `limit` alternativas: mesmo músculo principal e mesma categoria; pontua músculos secundários em comum,
    /// equipamento de academia comum e nome traduzido. Nunca devolve o próprio exercício.
    static func alternatives(for ex: ExerciseInfo, in all: [ExerciseInfo], exclude: Set<String> = [], limit: Int = 3) -> [ExerciseInfo] {
        guard let main = ex.p.first else { return [] }
        let common: Set<String> = ["barbell", "dumbbell", "cable", "machine", "body only", "e-z curl bar"]
        var scored: [(ExerciseInfo, Int)] = []
        for c in all where c.id != ex.id && !exclude.contains(c.id) && c.c == ex.c && c.p.first == main {
            var score = 10
            if Set(c.p) == Set(ex.p) { score += 4 }
            score += Set(c.s).intersection(ex.s).count * 2
            if c.e == ex.e { score += 1 } else if common.contains(c.e) { score += 3 }
            if c.pt != nil { score += 3 }
            if c.i < 2 { score -= 5 }
            scored.append((c, score))
        }
        // Variedade: no máximo uma alternativa por equipamento antes de repetir.
        let sorted = scored.sorted { $0.1 == $1.1 ? $0.0.name < $1.0.name : $0.1 > $1.1 }.map(\.0)
        var out: [ExerciseInfo] = []
        var seenEquipment: Set<String> = []
        for c in sorted where out.count < limit && !seenEquipment.contains(c.e) { out.append(c); seenEquipment.insert(c.e) }
        for c in sorted where out.count < limit && !out.contains(where: { $0.id == c.id }) { out.append(c) }
        return out
    }
}
