import XCTest
@testable import Core

final class PersonalPlanTests: XCTestCase {
    let day = Date(timeIntervalSince1970: 1_796_000_000)

    func testGhostWeightUsesEarlierSetThenLastTime() {
        let previous = [WorkoutSet(weight: 14, reps: 12, done: true), WorkoutSet(weight: 16, reps: 10, done: true)]
        var sets = [WorkoutSet(reps: 12), WorkoutSet(reps: 12), WorkoutSet(reps: 12)]
        XCTAssertEqual(TrainingMath.ghostWeight(sets: sets, index: 0, previous: previous), 14)
        XCTAssertEqual(TrainingMath.ghostWeight(sets: sets, index: 1, previous: previous), 16)
        XCTAssertEqual(TrainingMath.ghostWeight(sets: sets, index: 2, previous: previous), 16)
        sets[0].weight = 18
        XCTAssertEqual(TrainingMath.ghostWeight(sets: sets, index: 1, previous: previous), 18)
        XCTAssertEqual(TrainingMath.ghostWeight(sets: sets, index: 2, previous: nil), 18)
        XCTAssertNil(TrainingMath.ghostWeight(sets: [WorkoutSet(reps: 1)], index: 0, previous: nil))
    }

    func testPreviousProgressAndTracked() {
        let push = PersonalPlan.arthurPushLog(start: day, info: { _ in nil })
        var later = push
        later.id = UUID(); later.start = day.addingTimeInterval(7 * 86400)
        later.exercises[0].sets = later.exercises[0].sets.map { var s = $0; s.weight = 18; return s }
        let all = [push, later]
        XCTAssertEqual(TrainingMath.previous("Incline_Dumbbell_Press", in: all, before: later.start)?.first?.weight, 16)
        XCTAssertEqual(TrainingMath.previous("Incline_Dumbbell_Press", in: all, before: .distantFuture)?.first?.weight, 18)
        let p = TrainingMath.progress("Incline_Dumbbell_Press", in: all)
        XCTAssertEqual(p.map(\.weight), [16, 18])
        XCTAssertEqual(p[0].oneRM, 16 * 1.4, accuracy: 0.001)
        let t = TrainingMath.tracked(all).first { $0.id == "Incline_Dumbbell_Press" }
        XCTAssertEqual(t?.change, 2)
        XCTAssertNil(TrainingMath.tracked(all).first { $0.id == "Cable_Crossover" }, "sem carga não entra")
    }

    func testRotationAndBrief() {
        let r = SplitTemplate.arthurRoutines
        XCTAssertEqual(TrainingMath.next(r, after: [])?.name, "Push")
        let push = PersonalPlan.arthurPushLog(start: day, info: { _ in nil })
        XCTAssertEqual(TrainingMath.next(r, after: [push])?.name, "Pull")
        var legs = push; legs.routine = "Legs"; legs.start = day.addingTimeInterval(86400)
        XCTAssertEqual(TrainingMath.next(r, after: [push, legs])?.name, "Push")
        let info: (String) -> ExerciseInfo? = { id in
            ExerciseInfo(id: id, n: id, pt: nil, p: id.contains("Crossover") || id.contains("Incline_Dumbbell_Press") ? ["chest"] : [], s: [], e: "", c: "", i: 0)
        }
        let b = TrainingMath.brief(r, days: 5, info: info)
        XCTAssertEqual(b.sessions.map(\.name), ["Push", "Pull", "Legs"])
        XCTAssertEqual(b.sessions[0].groups, ["Peito", "Ombro", "Tríceps"])
        XCTAssertEqual(b.weekly[.chest] ?? 0, 9 * 5 / 3, accuracy: 0.01)
        XCTAssertTrue(b.sessions.allSatisfy { $0.minutes > 20 && $0.minutes < 120 })
    }

    func testArthurRoutine() {
        var a = LifePlanAnswers()
        a.wake = 7 * 60; a.sleep = 23 * 60
        a.meals = [PlanBlock(title: "Café da manhã", start: 6 * 60 + 30, duration: 30, days: Array(1...7)),
                   PlanBlock(title: "Almoço", start: 13 * 60, duration: 45, days: Array(1...7))]
        a.activities = [PlanBlock(title: "Trabalho", start: 8 * 60, duration: 240, days: Array(2...6)),
                        PlanBlock(title: "Leitura e estudo", start: 8 * 60 + 30, duration: 210, days: Array(2...6)),
                        PlanBlock(title: "Investir", start: 20 * 60, duration: 30, days: Array(1...7)),
                        PlanBlock(title: "Academia", start: 18 * 60, duration: 90, days: [2, 4, 6])]
        let out = PersonalPlan.arthur(a)
        XCTAssertEqual(out.wake, 360)
        let plan = PlanBuilder.build(out)
        let run = plan.slots.first { $0.title == "Corrida" }
        XCTAssertEqual(run?.start, 390); XCTAssertEqual(run?.duration, 60); XCTAssertEqual(run?.days, Array(1...7))
        XCTAssertNil(plan.slots.first { $0.title == "Leitura e estudo" })
        XCTAssertEqual(plan.slots.first { $0.title == "Leitura" }?.start, 510)
        XCTAssertEqual(plan.slots.first { $0.title == "Academia" }?.start, 930)
        XCTAssertEqual(plan.habits.first { $0.name == "Leitura" }?.unit, "páginas")
        XCTAssertEqual(plan.slots.first { $0.title == "Café da manhã" }?.start, 465)
        let work = plan.slots.filter { $0.title == "Trabalho" }.sorted { $0.start < $1.start }
        XCTAssertEqual(work.first?.start, 570)
        let again = PersonalPlan.arthur(out)
        XCTAssertEqual(again.activities.map { "\($0.title)@\($0.start)" }.sorted(), out.activities.map { "\($0.title)@\($0.start)" }.sorted(), "aplicar de novo não muda nada")
        XCTAssertEqual(again.meals.map(\.start), out.meals.map(\.start))
        XCTAssertEqual(plan.slots.first { $0.title == "Almoço" }?.start, 720)
        XCTAssertTrue(plan.conflicts.isEmpty, "\(plan.conflicts)")
        let invest = plan.habits.first { $0.name == "Investir" }
        XCTAssertEqual(invest?.weekdays, [7])
        XCTAssertEqual(plan.habits.first { $0.name == "Academia" }?.weekdays, Array(2...6))
        XCTAssertEqual(plan.habits.first { $0.name == "Água" }?.goal, 6)
        XCTAssertEqual(plan.habits.first { $0.name == "Abdômen" }?.weekdays, [2])
        XCTAssertEqual(plan.habits.filter { $0.name == "Investir" }.count, 1)
        XCTAssertTrue(PersonalPlan.isArthur("Arthur Lamberti")); XCTAssertFalse(PersonalPlan.isArthur("Theo"))
    }

    func testMergeKeepsIdsAndDropsOldDailyActivity() {
        let old = [Habit(name: "Acordar", symbol: "sunrise.fill", unit: "registro", goal: 1, area: 3),
                   Habit(name: "Investimento", symbol: "x", unit: "feito", goal: 1, area: 5),
                   Habit(name: "Café", symbol: "cup", unit: "porções", goal: 4, area: 1, limit: true),
                   Habit(name: "Cuidados com a pele", symbol: "sparkles", unit: "vez", goal: 1, area: 1, enabled: false)]
        let new = [Habit(name: "Acordar", symbol: "sunrise.fill", unit: "registro", goal: 1, area: 3, strictTime: true),
                   Habit(name: "Investir", symbol: "chart", unit: "feito", goal: 1, area: 5, weekdays: [7])]
        let m = PersonalPlan.merge(old: old, new: new)
        XCTAssertEqual(m.first { $0.name == "Acordar" }?.id, old[0].id)
        XCTAssertNil(m.first { $0.name == "Investimento" })
        XCTAssertNotNil(m.first { $0.name == "Café" })
        XCTAssertNotNil(m.first { $0.name == "Cuidados com a pele" })
        XCTAssertEqual(PersonalPlan.weeklyInvest([old[1]]).first?.weekdays, [7])
    }
}

final class GhostRecordTests: XCTestCase {
    func testGhostUsesPersonalRecord() {
        let old = Workout(routine: "A", start: .now.addingTimeInterval(-86400 * 9), exercises: [WorkoutExercise(exercise: "x", name: "X", primary: [], secondary: [], sets: [WorkoutSet(weight: 30, reps: 8, done: true)])])
        let last = Workout(routine: "A", start: .now.addingTimeInterval(-86400 * 2), exercises: [WorkoutExercise(exercise: "x", name: "X", primary: [], secondary: [], sets: [WorkoutSet(weight: 24, reps: 10, done: true)])])
        let best = TrainingMath.bestWeight("x", in: [old, last], before: .now)
        XCTAssertEqual(best, 30)
        XCTAssertEqual(TrainingMath.ghostWeight(sets: [WorkoutSet(reps: 10)], index: 0, previous: [WorkoutSet(weight: 24, reps: 10, done: true)], best: best), 30)
    }
}
