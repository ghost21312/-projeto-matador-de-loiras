import XCTest
@testable import Core

/// Busca e conferência da IA contra a base REAL (App/Foods.json): os erros que custam centenas de kcal no cutting.
final class FoodBaseTests: XCTestCase {
    static let foods: [FoodItem] = {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("App/Foods.json")
        return (try? JSONDecoder().decode([FoodItem].self, from: Data(contentsOf: url))) ?? []
    }()
    func first(_ q: String) -> String { FoodSearch.search(q, in: Self.foods, limit: 1).first?.n ?? "—" }

    func testBaseLoads() { XCTAssertGreaterThan(Self.foods.count, 550) }

    func testSearchFindsReadyFoodFirst() {
        XCTAssertEqual(first("peito de frango"), "Frango, peito, sem pele, grelhado")
        XCTAssertEqual(first("frango grelhado"), "Frango, peito, sem pele, grelhado")
        XCTAssertEqual(first("feijão carioca"), "Feijão, carioca, cozido")
        XCTAssertEqual(first("arroz branco"), "Arroz, tipo 1, cozido")
        XCTAssertEqual(first("leite"), "Leite, de vaca, integral")
        XCTAssertEqual(first("batata doce"), "Batata, doce, cozida")
        XCTAssertEqual(first("macarrão"), "Macarrão, trigo, cozido (USDA)")
        XCTAssertEqual(first("pão"), "Pão, trigo, francês")
        XCTAssertEqual(first("carne moída"), "Carne, bovina, acém, moído, cozido")
        XCTAssertEqual(first("banana"), "Banana, prata, crua")   // fruta crua é o normal
        XCTAssertEqual(first("whey"), "Whey protein, concentrado (média de rótulos)")
        XCTAssertFalse(first("bife").contains("fígado"))
    }

    func testAIReferenceNeverUsesRawOrPowder() {
        func ref(_ n: String) -> String? { FoodAI.reference(for: n, in: Self.foods)?.n }
        XCTAssertEqual(ref("Feijão carioca"), "Feijão, carioca, cozido")
        XCTAssertEqual(ref("Leite desnatado"), "Leite, de vaca, desnatado, UHT")
        XCTAssertEqual(ref("Batata doce"), "Batata, doce, cozida")
        XCTAssertEqual(ref("Peito de frango grelhado"), "Frango, peito, sem pele, grelhado")
        XCTAssertEqual(ref("Pão de forma"), "Pão, trigo, forma")
        XCTAssertNil(ref("Bife"))            // vários cortes com calorias diferentes: não troca
        XCTAssertNil(ref("Bife grelhado"))
        for n in ["Feijão carioca", "Filé de frango", "Coxa de frango", "Leite integral", "Batata doce", "Pão de queijo"] {
            let r = FoodSearch.normalize(ref(n) ?? "")
            XCTAssertFalse(r.hasSuffix(", cru") || r.hasSuffix(", crua") || r.contains(" po"), "\(n) → \(r)")
        }
    }

    func testCookedChickenFromAIIsNotReplacedByRaw() {
        let ai = AIMealResult(summary: "", items: [AIFood(name: "Filé de frango", grams: 120, kcal: 160, protein: 31, carbs: 0, fat: 3)])
        let r = FoodAI.checked(ai, table: Self.foods, typedAmounts: false)
        XCTAssertGreaterThan(r.items[0].kcal, 150)
        XCTAssertGreaterThan(r.items[0].protein, 30)
    }

    func testAlcoholKeepsItsCalories() {
        // Caipirinha: 150 kcal/100 ml, só 15 g de açúcar nos macros (o resto é álcool, 7 kcal/g).
        let ai = AIMealResult(summary: "", items: [AIFood(name: "Caipirinha", grams: 300, liquid: true, kcal: 150, protein: 0, carbs: 15, fat: 0)])
        XCTAssertEqual(FoodAI.checked(ai, table: Self.foods, typedAmounts: true).items[0].kcal, 150)
        XCTAssertTrue(FoodAI.alcoholic("Cerveja lata"))
        XCTAssertFalse(FoodAI.alcoholic("Água com gás"))
    }

    func testOilsHaveFatAndRealSpoons() {
        let azeite = Self.foods.first { $0.n == "Azeite, de oliva, extra virgem" }
        XCTAssertEqual(azeite?.f, 100)
        XCTAssertEqual(azeite?.m.first { $0.n == "colher de sopa cheia" }?.g, 13)
        XCTAssertFalse(Self.foods.first { $0.n.hasPrefix("Leite, de vaca, integral, pó") }?.liquid ?? true)
    }
}
