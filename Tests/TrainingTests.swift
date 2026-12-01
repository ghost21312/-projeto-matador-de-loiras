import XCTest
@testable import Core

final class TrainingTests: XCTestCase {
    let start = Date(timeIntervalSince1970: 1_780_000_000)

    func testCaloriesUseCompendiumMET() {
        let end = start.addingTimeInterval(3600)
        XCTAssertEqual(TrainingMath.calories(weightKg: 70, start: start, end: end, vigorous: false), 245)
        XCTAssertEqual(TrainingMath.calories(weightKg: 70, start: start, end: end, vigorous: true), 420)
        XCTAssertNil(TrainingMath.calories(weightKg: nil, start: start, end: end, vigorous: false))
    }
    func testMuscleVolumeCountsOnlyDoneSets() {
        var w = Workout(routine: "A", start: start, exercises: [
            WorkoutExercise(exercise: "x", name: "Supino", primary: [.chest], secondary: [.triceps, .shoulders],
                            sets: [WorkoutSet(reps: 8, done: true), WorkoutSet(reps: 8, done: true), WorkoutSet(reps: 8)])])
        w.exercises[0].sets[0].weight = 60
        let v = TrainingMath.muscleVolume([w], from: start.addingTimeInterval(-10), to: start.addingTimeInterval(10))
        XCTAssertEqual(v[.chest], 2)
        XCTAssertEqual(v[.triceps], 1)
        XCTAssertEqual(w.doneSets, 2)
        XCTAssertEqual(w.volume, 480)
        XCTAssertTrue(TrainingMath.muscleVolume([w], from: start.addingTimeInterval(10), to: start.addingTimeInterval(20)).isEmpty)
    }
    /// Todas as rotinas prontas apontam para exercícios que existem na base embutida.
    func testTemplatesExistInBundledDatabase() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("App/Exercises.json")
        let db = try JSONDecoder().decode([ExerciseInfo].self, from: Data(contentsOf: url))
        XCTAssertGreaterThan(db.count, 800)
        let ids = Set(db.map(\.id))
        for t in SplitTemplate.allCases {
            XCTAssertFalse(t.routines.isEmpty)
            for r in t.routines { for e in r.exercises { XCTAssertTrue(ids.contains(e.exercise), "\(t.title): \(e.exercise)") } }
        }
        XCTAssertGreaterThan(db.filter { $0.pt != nil }.count, 100)
        XCTAssertTrue(db.allSatisfy { !$0.primary.isEmpty || $0.p.isEmpty })
    }
    func testStartCopiesPlannedSets() {
        let r = SplitTemplate.ppl.routines[0]
        let w = TrainingMath.start(r, info: { _ in nil }, at: start)
        XCTAssertEqual(w.exercises.count, r.exercises.count)
        XCTAssertEqual(w.exercises[0].sets.count, r.exercises[0].sets.count)
        XCTAssertEqual(w.doneSets, 0)
    }
}
