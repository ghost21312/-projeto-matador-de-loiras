import Foundation
struct Care:Codable {
    struct Visit:Codable,Identifiable {
        var id=UUID()
        var date:Date
        var trim:Bool
    }
    var visits:[Visit]=[]
    var toTrim=14
    var toCut=15
    var remind=false
    func next(_ first:Date,calendar:Calendar = .current)->Date {
        guard let last=visits.last else{return first}
        return calendar.date(byAdding:.day,value:last.trim ? toCut : toTrim,to:last.date) ?? last.date
    }
}
