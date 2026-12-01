import Foundation
struct Ledger:Codable {
    var opening:Decimal = 0
    var reserve:Decimal = 0
    var monthlyTarget:Decimal = 0
    var salesTarget=10
    var entries:[LedgerEntry]=[]
    var balance:Decimal { entries.reduce(opening){$0+$1.cashChange} }
}
struct LedgerEntry:Codable,Identifiable {
    var id=UUID()
    var date=Date()
    var kind="Despesa"
    var category=""
    var amount:Decimal=0
    var cashChange:Decimal {kind=="Receita" ? amount : (kind=="Despesa" ? -amount : 0)}
}
