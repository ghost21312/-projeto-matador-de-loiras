import XCTest
@testable import Core

final class RunTests: XCTestCase {
    /// Linha reta para o norte: 0,001° de latitude ≈ 111,19 m, um ponto a cada 30 s (ritmo ≈ 4:30/km).
    func line(_ n: Int, alt: (Int) -> Double = { _ in 10 }) -> [RunPoint] {
        (0..<n).map { RunPoint(lat: -23.0 + Double($0) * 0.001, lon: -46.0, alt: alt($0), t: Double($0) * 30) }
    }
    func testDistanceAndSplits() {
        let pts = line(20)                                    // 19 trechos ≈ 2.112,7 m
        XCTAssertEqual(RunMath.distance(pts), 19 * 111.19, accuracy: 2)
        let splits = RunMath.splits(pts)
        XCTAssertEqual(splits.count, 2)
        XCTAssertEqual(splits[0], 1000 / 111.195 * 30, accuracy: 1)   // ≈ 269,8 s
        XCTAssertEqual(RunMath.pace(splits[0]), "4:30")
    }
    func testElevationIgnoresNoise() {
        let noisy = line(10) { $0 % 2 == 0 ? 10 : 11 }       // oscila 1 m: não conta
        XCTAssertEqual(RunMath.elevationGain(noisy), 0)
        let climb = line(10) { 10 + Double($0) * 3 }          // sobe 27 m em degraus de 3 m
        XCTAssertEqual(RunMath.elevationGain(climb), 27, accuracy: 0.01)
    }
    func testCaloriesACSM() {
        // 5 km em 25 min, plano, 70 kg: VO₂ líquido = 0,2·200 = 40 → 40·70/1000·5·25 = 350 kcal (sem o repouso).
        XCTAssertEqual(RunMath.calories(distance: 5000, duration: 1500, elevationGain: 0, weightKg: 70), 350)
        XCTAssertNil(RunMath.calories(distance: 5000, duration: 1500, elevationGain: 0, weightKg: nil))
    }
    func testBuildAndFormatting() {
        let r = RunMath.build(start: .now, end: .now, duration: 570, points: line(20), weightKg: 72)
        XCTAssertEqual(r.splits.count, 2)
        XCTAssertNotNil(r.paceSecondsPerKm)
        XCTAssertEqual(RunMath.clock(3725), "1:02:05")
        XCTAssertEqual(RunMath.clock(65), "1:05")
        XCTAssertEqual(RunMath.pace(nil), "–:––")
    }

    func testRunWalkBreakdown() {
        // Corre 2 min a 3 m/s, caminha 1 min a 1,4 m/s, corre mais 2 min: um ponto a cada 2 s, andando para o norte.
        var points: [RunPoint] = []
        var meters = 0.0
        for t in stride(from: 0.0, through: 300, by: 2) {
            points.append(RunPoint(lat: -20 + meters / 111_195, lon: -40, alt: 0, t: t))
            meters += (t >= 120 && t < 180 ? 1.4 : 3.0) * 2
        }
        let b = RunMath.breakdown(points)
        XCTAssertEqual(b.segments.map(\.kind), [.run, .walk, .run])
        XCTAssertEqual(b.breaks, 1)
        XCTAssertEqual(b.total(.walk).duration, 60, accuracy: 16)
        XCTAssertEqual(try XCTUnwrap(b.runPace), 333, accuracy: 15)   // 3 m/s ≈ 5:33/km
        XCTAssertGreaterThan(b.runShare, 0.7)
        XCTAssertTrue(RunMath.breakdown(Array(points.prefix(2))).segments.isEmpty)
    }
}
