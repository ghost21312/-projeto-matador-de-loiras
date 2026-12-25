import XCTest
@testable import Core

final class FoodTests: XCTestCase {
    lazy var foods: [FoodItem] = {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("App/Foods.json")
        return (try? JSONDecoder().decode([FoodItem].self, from: Data(contentsOf: url))) ?? []
    }()

    func testDatabaseLoads() {
        XCTAssertGreaterThanOrEqual(foods.count, 598)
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
        XCTAssertEqual(egg.m.first { $0.n == "unidade" }?.g, 50)   // ovo grande cozido sem casca
    }
}

extension FoodTests {
    func testLabelCheckCatchesWrongMilk() throws {
        let milk = try XCTUnwrap(LabelCheck.reference(for: "Leite integral", in: foods))
        XCTAssertEqual(milk.n, "Leite, de vaca, integral")
        // Rótulo errado (112 kcal e 23,6 g de carboidrato por 100 g) não é leite integral.
        XCTAssertNotNil(LabelCheck.warning(kcal: 112, carbs: 23.6, protein: 2.4, fat: 1.2, reference: milk))
        XCTAssertNil(LabelCheck.warning(kcal: 60, carbs: 4.7, protein: 3.2, fat: 3.3, reference: milk))
        // Copo de 240 ml + 2 fatias: café da manhã de ~270 kcal, longe de 790.
        let bread = try XCTUnwrap(LabelCheck.reference(for: "Pão de forma", in: foods))
        XCTAssertTrue(bread.n.hasPrefix("Pão"))
        XCTAssertEqual(Nutrients.per100(milk).scaled(grams: 240).kcal + Nutrients.per100(bread).scaled(grams: 50).kcal, 266, accuracy: 15)
    }
}
