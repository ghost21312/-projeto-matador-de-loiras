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
}
struct Workout: Codable, Equatable, Identifiable {
    var id = UUID()
    var routine: String
    var start: Date
    var end: Date?
    var exercises: [WorkoutExercise]
    var vigorous = false
    var kcal: Int?
    var doneSets: Int { exercises.flatMap(\.sets).filter(\.done).count }
    /// Volume = soma de carga × repetições das séries feitas (kg).
    var volume: Double { exercises.flatMap(\.sets).filter(\.done).reduce(0) { $0 + ($1.weight ?? 0) * Double($1.reps) } }
}

struct TrainingData: Codable, Equatable {
    var split: String?
    var routines: [Routine] = []
    var workouts: [Workout] = []
    var active: Workout?
}

enum TrainingMath {
    /// MET do Compendium of Physical Activities 2024: 02054 (vários exercícios, 8–15 repetições) = 3,5;
    /// 02050 (musculação vigorosa) = 6,0. kcal = MET × kg × horas.
    static func calories(weightKg: Double?, start: Date, end: Date, vigorous: Bool) -> Int? {
        guard let kg = weightKg, (25...350).contains(kg) else { return nil }
        let hours = max(0, end.timeIntervalSince(start)) / 3600
        return ((vigorous ? 6.0 : 3.5) * kg * min(hours, 5)).roundedDown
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
                                   sets: item.sets.map { WorkoutSet(weight: $0.weight, reps: $0.reps) }, rest: item.rest)
        })
    }
}

private extension Double { var roundedDown: Int { Int(self.rounded(.down)) } }

// MARK: - Divisões prontas
enum SplitTemplate: String, CaseIterable, Identifiable {
    case abc, ppl, upperLower
    var id: String { rawValue }
    var title: String {
        switch self { case .abc: "ABC"; case .ppl: "Push / Pull / Legs"; case .upperLower: "Upper / Lower" }
    }
    var summary: String {
        switch self {
        case .abc: "A: peito, ombro e tríceps · B: costas e bíceps · C: pernas e abdômen"
        case .ppl: "Push: empurrar (peito, ombro, tríceps) · Pull: puxar (costas, bíceps) · Legs: pernas"
        case .upperLower: "Upper: parte de cima · Lower: parte de baixo · alterna 4x por semana"
        }
    }
    var frequency: String {
        switch self { case .abc: "3 a 6x por semana"; case .ppl: "3 a 6x por semana"; case .upperLower: "4x por semana" }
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
        case .upperLower:
            return [Routine(name: "Upper A", detail: "Peito, costas, ombros e braços", exercises: s.items([s.chest[0], s.back[1], s.shoulders[0], s.back[0], s.biceps[0], s.triceps[0]])),
                    Routine(name: "Lower A", detail: "Pernas com ênfase em quadríceps", exercises: s.items([s.legs[0], s.legs[1], s.legs[3], s.legs[4], s.legs[5], s.abs[0]])),
                    Routine(name: "Upper B", detail: "Peito, costas, ombros e braços", exercises: s.items([s.chest[1], s.back[2], s.shoulders[1], s.back[3], s.biceps[1], s.triceps[1]])),
                    Routine(name: "Lower B", detail: "Pernas com ênfase em posteriores e glúteos", exercises: s.items([s.legs[2], s.legs[1], s.legs[4], s.legs[5], s.abs[1]]))]
        }
    }
}
