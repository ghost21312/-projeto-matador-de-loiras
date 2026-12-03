import XCTest
@testable import Core

final class StatsTests: XCTestCase {
    private func line(speeds: [(seconds: Double, mps: Double)]) -> [RunPoint] {
        var pts: [RunPoint] = []; var m = 0.0; var t = 0.0
        pts.append(RunPoint(lat: -20, lon: -40, alt: 0, t: 0))
        for s in speeds {
            var left = s.seconds
            while left > 0 { let dt = min(1, left); t += dt; m += s.mps * dt; left -= dt
                pts.append(RunPoint(lat: -20 + m / 111_195, lon: -40, alt: 0, t: t)) }
        }
        return pts
    }
    func testBestEffortFindsFastestStretch() throws {
        // 1 km devagar (2,5 m/s = 400 s), 1 km rápido (4 m/s = 250 s), 1 km devagar.
        let pts = line(speeds: [(400, 2.5), (250, 4), (400, 2.5)])
        XCTAssertEqual(try XCTUnwrap(RunStats.best(pts, meters: 1000)), 250, accuracy: 3)
        XCTAssertNil(RunStats.best(pts, meters: 5000))
    }
    func testWeekStreak() {
        var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "UTC")!
        let now = cal.date(from: DateComponents(year: 2026, month: 12, day: 3, hour: 12))!
        let days = [-1, -8, -15, -29].map { cal.date(byAdding: .day, value: $0, to: now)! }
        XCTAssertEqual(RunStats.weekStreak(days, now: now, calendar: cal), 3)
        XCTAssertEqual(RunStats.weekStreak([], now: now, calendar: cal), 0)
    }
    func testWarmupAndPlates() {
        let w = GymCalc.warmup(work: 100)
        XCTAssertEqual(w.map(\.weight), [20, 50, 70, 85])
        XCTAssertEqual(w.map(\.reps), [10, 5, 3, 1])
        XCTAssertTrue(GymCalc.warmup(work: 20).isEmpty)
        let p = GymCalc.plates(total: 102.5)
        XCTAssertEqual(p.perSide, [25, 15, 1.25])
        XCTAssertEqual(p.leftover, 0)
        XCTAssertEqual(GymCalc.plates(total: 61).leftover, 1)
    }
    func testFasting() {
        let start = Date(timeIntervalSince1970: 0)
        let f = FastingSession(start: start, goalHours: 16)
        XCTAssertFalse(f.reached(at: start.addingTimeInterval(15 * 3600)))
        XCTAssertTrue(f.reached(at: start.addingTimeInterval(16 * 3600)))
    }
}
