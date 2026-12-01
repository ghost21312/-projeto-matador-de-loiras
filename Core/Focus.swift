import Foundation
struct FocusSession: Codable,Identifiable {
    var id=UUID()
    var start:Date
    var minutes:Int
    var stopped:Date?
    var end:Date { start.addingTimeInterval(Double(minutes)*60) }
    func elapsed(at now:Date)->TimeInterval { max(0,min(stopped ?? now,now,end).timeIntervalSince(start)) }
    func active(at now:Date)->Bool {stopped == nil && now < end}
}
struct AlarmRecord:Codable,Identifiable {
    var id=UUID()
    var title:String
    var time:Date
}
