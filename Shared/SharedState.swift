import Foundation
import ActivityKit
enum SharedState {
    static var group:String { Bundle.main.object(forInfoDictionaryKey:"MDLAppGroup") as? String ?? "group.br.personal.mdl" }
    static var suite:UserDefaults? {UserDefaults(suiteName:group)}
}
struct WidgetRecord:Codable {
    var date:Date
    var completed:Int
    var planned:Int
    var progress:Double
    var pending:[String]
    var water:Int
    var weekly:Double?
    var next:String?
    var nextTime:Date?
}
struct FocusAttributes:ActivityAttributes {
    struct ContentState:Codable,Hashable {var start:Date;var end:Date}
    var sessionID:UUID
}
