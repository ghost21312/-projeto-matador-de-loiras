import XCTest
@testable import Core

final class ExerciseSwapTests: XCTestCase {
    func ex(_ id: String, _ p: [String], _ s: [String] = [], e: String = "barbell", c: String = "strength", pt: String? = "pt", i: Int = 2) -> ExerciseInfo {
        ExerciseInfo(id: id, n: id, pt: pt, p: p, s: s, e: e, c: c, i: i)
    }
    func testSameMainMuscleAndVariedEquipment() {
        let bench = ex("Bench", ["chest"], ["triceps", "shoulders"])
        let all = [bench,
                   ex("DBPress", ["chest"], ["triceps", "shoulders"], e: "dumbbell"),
                   ex("Machine", ["chest"], ["triceps"], e: "machine"),
                   ex("Fly", ["chest"], [], e: "cable"),
                   ex("Incline", ["chest"], ["shoulders"], e: "barbell"),
                   ex("Squat", ["quadriceps"], ["glutes"]),
                   ex("Stretch", ["chest"], [], e: "body only", c: "stretching")]
        let alt = ExerciseSwap.alternatives(for: bench, in: all)
        XCTAssertEqual(alt.count, 3)
        XCTAssertFalse(alt.contains { $0.id == "Bench" || $0.id == "Squat" || $0.id == "Stretch" })
        XCTAssertEqual(Set(alt.map(\.e)).count, 3)   // equipamentos diferentes
    }
}
