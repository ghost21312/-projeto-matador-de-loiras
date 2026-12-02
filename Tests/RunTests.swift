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
        // 5 km em 25 min, plano, 70 kg: VO₂ = 3,5 + 0,2·200 = 43,5 → 43,5·70/1000·5·25 ≈ 381 kcal.
        XCTAssertEqual(RunMath.calories(distance: 5000, duration: 1500, elevationGain: 0, weightKg: 70), 381)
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
}
