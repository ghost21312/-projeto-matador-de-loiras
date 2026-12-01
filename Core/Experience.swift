import Foundation
struct ExperienceAnalysis:Codable {
    var areas:[String]
    var benefits:[String]
    var risks:[String]
    var records:[String]
    var valid:Bool{Set(areas).isSubset(of:Set(Database.areas)) && [areas,benefits,risks,records].allSatisfy{$0.count<=20 && $0.allSatisfy{$0.count<=1000}}}
}
struct Experience:Codable,Identifiable{
    var id=UUID()
    var date=Date()
    var text:String
    var analysis:ExperienceAnalysis?
}
