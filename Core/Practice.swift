import Foundation
struct Practice:Codable,Identifiable {
    var id=UUID()
    var date=Date()
    var skill="Dicção"
    var minutes=5
    var confidence=5
    var satisfaction=5
    var level=1
    var note=""
    var audio:String?
}
struct Progression:Codable {
    var threshold=80
    var energy=3
    var availability=3
    var difficulty=3
    var recovered=true
    var stage=0
    var postponedUntil:Date?
    static let stages=[(5,2,5),(10,3,10),(15,4,10),(20,4,10),(25,4,10)]
    func suggested(day:Int,consistency:Double?,now:Date)->Int? {
        guard stage<4,day >= [8,15,31,61][stage],let consistency,
              consistency*100>=Double(threshold),energy>=3,availability>=3,difficulty<=3,recovered,
              postponedUntil.map({$0<=now}) ?? true else{return nil}
        return stage+1
    }
}
