import Foundation
struct Meal:Codable,Identifiable {
    var id=UUID()
    var name=""
    var group="Almoço"
    var date=Date()
    var grams=100.0
    var kcal=0.0
    var protein=0.0
    var carbs=0.0
    var fat=0.0
    var fiber:Double?
    var sugar:Double?
    var saturated:Double?
    var sodium:Double?
}
