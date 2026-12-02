import XCTest
@testable import Core

final class FoodTests: XCTestCase {
    lazy var foods: [FoodItem] = {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("App/Foods.json")
        return (try? JSONDecoder().decode([FoodItem].self, from: Data(contentsOf: url))) ?? []
    }()

    func testDatabaseLoads() {
        XCTAssertEqual(foods.count, 597)
        XCTAssertGreaterThan(foods.filter { !$0.m.isEmpty }.count, 200)
    }
    func testSearchIgnoresAccentsAndRanksPrefix() {
        let rice = FoodSearch.search("arroz", in: foods)
        XCTAssertFalse(rice.isEmpty)
        XCTAssertTrue(rice[0].n.hasPrefix("Arroz"))
        XCTAssertTrue(FoodSearch.search("cafe", in: foods).contains { $0.n.hasPrefix("Café") })
        XCTAssertTrue(FoodSearch.search("frango peito", in: foods).allSatisfy { FoodSearch.normalize($0.n).contains("frango") && FoodSearch.normalize($0.n).contains("peito") })
        XCTAssertTrue(FoodSearch.search("   ", in: foods).isEmpty)
        XCTAssertTrue(FoodSearch.search("leite", in: foods).allSatisfy(\.usable))
    }
    func testPortionScaling() throws {
        let rice = try XCTUnwrap(foods.first { $0.n == "Arroz, tipo 1, cozido" })
        let spoon = try XCTUnwrap(rice.m.first { $0.n == "colher de sopa" })
        let two = Nutrients.per100(rice).scaled(grams: spoon.g * 2)   // 2 colheres de sopa = 50 g
        XCTAssertEqual(two.kcal, 64, accuracy: 0.01)                  // 128 kcal/100 g
        XCTAssertEqual(two.carbs, 14.05, accuracy: 0.01)
        XCTAssertEqual(rice.defaultMeasure.n, "porção (Guia Alimentar)")
        let egg = try XCTUnwrap(foods.first { $0.n.hasPrefix("Ovo, de galinha, inteiro, cozido") })
        XCTAssertEqual(egg.m.first { $0.n == "unidade" }?.g, 45)
    }
}
