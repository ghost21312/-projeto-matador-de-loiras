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

    func testChickenFromPhotoIsCheckedAgainstTACO() {
        let table = [
            FoodItem(id: 1, n: "Frango, peito, sem pele, grelhado", c: "Carnes e derivados", k: 159, p: 32, cb: 0, f: 2.5, fb: nil, m: []),
            FoodItem(id: 2, n: "Frango, peito, com pele, assado", c: "Carnes e derivados", k: 212, p: 33.4, cb: 0, f: 7.6, fb: nil, m: []),
        ]
        // IA exagerou a proteína por 100 g e a porção (como o "filé com 50 g de proteína").
        let ai = AIMealResult(summary: "Filé de frango", items: [AIFood(name: "Filé de frango grelhado", grams: 220, kcal: 190, protein: 40, carbs: 0, fat: 4)])
        let r = FoodAI.checked(ai, table: table, typedAmounts: false)
        XCTAssertEqual(r.items[0].protein, 32)   // valor da TACO (sem pele)
        XCTAssertEqual(r.items[0].kcal, 159)
        XCTAssertNotNil(r.items[0].note)          // porção de 220 g pede conferência
        XCTAssertEqual(r.items[0].grams, 220)     // mas não é cortada (esconder comida atrapalha o cutting)
        // Quantidade digitada pela pessoa não é questionada; valor certo não é trocado.
        let ok = FoodAI.checked(AIMealResult(summary: "", items: [AIFood(name: "Peito de frango grelhado", grams: 120, kcal: 160, protein: 31.5, carbs: 0, fat: 2.6)]), table: table, typedAmounts: true)
        XCTAssertEqual(ok.items[0].protein, 31.5)
        XCTAssertNil(ok.items[0].note)
    }
    func testCaloriesFollowMacros() {
        let ai = AIMealResult(summary: "", items: [AIFood(name: "Arroz branco cozido", grams: 100, kcal: 400, protein: 2.5, carbs: 28, fat: 0.2)])
        let r = FoodAI.checked(ai, table: [], typedAmounts: true)
        XCTAssertEqual(r.items[0].kcal, 124)      // 4×2,5 + 4×28 + 9×0,2 = 123,8
    }
}
