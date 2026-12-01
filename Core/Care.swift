import Foundation
struct Care:Codable {
    struct Visit:Codable,Identifiable {
        var id=UUID()
        var date:Date
        var trim:Bool
    }
    var visits:[Visit]=[]
    var bodyRecords:[BodyRecord]?
    var photoInterval:Int?
    var toTrim=14
    var toCut=15
    var remind=false
    func next(_ first:Date,calendar:Calendar = .current)->Date {
        guard let last=visits.last else{return first}
        return calendar.date(byAdding:.day,value:last.trim ? toCut : toTrim,to:last.date) ?? last.date
    }
}
struct BodyRecord:Codable,Identifiable {
    var id=UUID()
    var date=Date()
    var weight:Double?
    var waist:Double?
    var photo:String?
    /// "rosto" ou "corpo" (fotos obrigatórias de acompanhamento).
    var kind:String?
    /// Comentário da IA, quando a pessoa pediu análise.
    var analysis:String?
}
extension Care {
    static let photoKinds=["rosto","corpo"]
    /// Data em que a próxima foto de cada tipo vence (nil = nunca enviada).
    func photoDue(_ kind:String,calendar:Calendar = .current)->Date? {
        guard let last=(bodyRecords ?? []).filter({$0.kind==kind && $0.photo != nil}).map(\.date).max() else{return nil}
        return calendar.date(byAdding:.day,value:photoInterval ?? 15,to:calendar.startOfDay(for:last))
    }
    /// Verdadeiro quando falta foto de algum tipo ou alguma venceu.
    func photosPending(at date:Date)->Bool {
        Self.photoKinds.contains{kind in photoDue(kind).map{$0 <= date} ?? true}
    }
}
