import XCTest
@testable import Core

final class FoodAITests: XCTestCase {
    func testLenientDecodeAndSanity() throws {
        let json = """
        {"summary":"Arroz, feijão e bife","items":[
         {"name":"Arroz branco cozido","grams":"150 g","kcal":128,"protein":2.5,"carbs":28.1,"fat":0.2,"measures":[{"n":"colher de servir","g":45}]},
         {"name":"Café com leite","grams":300,"liquid":true,"kcal":"45,5","protein":2.2,"carbs":4.1,"fat":2.1,"sodium":40},
         {"name":"Errado","grams":100,"kcal":5000,"protein":1,"carbs":1,"fat":1}]}
        """
        let r = try JSONDecoder().decode(AIMealResult.self, from: Data(json.utf8))
        XCTAssertEqual(r.items.count, 2)
        XCTAssertEqual(r.items[0].grams, 150)
        XCTAssertEqual(r.items[1].kcal, 45.5)
        XCTAssertTrue(r.items[1].liquid)
        XCTAssertEqual(r.kcal, 128 * 1.5 + 45.5 * 3, accuracy: 0.01)
        XCTAssertTrue(r.items[1].item.liquid)
        XCTAssertEqual(r.items[1].item.na, 40)
    }
    func testHistoryRememberAndSearch() {
        let a = AIFood(name: "Café com leite", grams: 300, liquid: true, kcal: 45, protein: 2, carbs: 4, fat: 2).item
        var list = FoodAI.remember(a, in: [])
        list = FoodAI.remember(a, in: list)
        XCTAssertEqual(list.count, 1)
        XCTAssertEqual(FoodAI.saved("cafe com leite", in: list).first?.n, "Café com leite")
        XCTAssertTrue(FoodAI.request(description: "café", correction: "é sem açúcar", previous: nil).contains("Correção"))
    }
}
