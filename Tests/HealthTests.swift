import XCTest
@testable import Core

final class HealthTests: XCTestCase {
    func testNightFromStagesAndMerge() throws {
        let t0 = Date(timeIntervalSince1970: 1_800_000_000)
        func at(_ h: Double) -> Date { t0.addingTimeInterval(h * 3600) }
        let parts: [(Date, Date, String)] = [(at(0), at(8), "inBed"), (at(0.2), at(2), "core"), (at(2), at(3), "deep"),
                                             (at(3), at(3.25), "awake"), (at(3.25), at(5), "rem"), (at(5), at(7.5), "core")]
        let n = try XCTUnwrap(HealthMerge.night(day: "2027-01-15", parts: parts, source: "Zepp"))
        XCTAssertEqual(n.asleep, 423)             // 1,8 + 1 + 1,75 + 2,5 h dormindo (os 15 min acordado não contam)
        XCTAssertEqual(n.deep, 60)
        XCTAssertEqual(n.awake, 15)
        XCTAssertEqual(n.bed, at(0.2))
        let merged = HealthMerge.merge([SleepNight(day: "2027-01-15", bed: at(0), wake: at(6), asleep: 300)], [n])
        XCTAssertEqual(merged.count, 1)
        XCTAssertEqual(merged[0].asleep, n.asleep)
        XCTAssertNil(HealthMerge.night(day: "x", parts: [(at(0), at(0.5), "core")], source: nil))   // cochilo curto não é noite
    }
    func testWorkoutOverlap() {
        let s = Date(timeIntervalSince1970: 1_800_000_000)
        XCTAssertTrue(HealthMerge.overlaps((s, s.addingTimeInterval(3600)), (s.addingTimeInterval(300), s.addingTimeInterval(3500))))
        XCTAssertFalse(HealthMerge.overlaps((s, s.addingTimeInterval(3600)), (s.addingTimeInterval(3500), s.addingTimeInterval(7200))))
    }
}
