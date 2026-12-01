import SwiftUI
struct Finance:View {
    @EnvironmentObject var store:Store
    @State private var row=LedgerEntry()
    @State private var targets=false
    @State private var draft=Ledger()
    var ledger:Ledger{store.db.ledger ?? Ledger()}
    var body:some View{
        List{
            Section("Saldo"){Text(ledger.balance,format:.currency(code:"BRL")).font(.largeTitle.bold())
                LabeledContent("Reserva"){Text(ledger.reserve,format:.currency(code:"BRL"))}
                LabeledContent("Meta mensal"){Text(ledger.monthlyTarget,format:.currency(code:"BRL"))}
                Button("Editar valores e metas"){draft=ledger;targets=true}
            }
            Section("Nexus Company"){
                let monthly=ledger.entries.filter{Calendar.current.isDate($0.date,equalTo:.now,toGranularity:.month)}
                Text("Prospecções: \(monthly.filter{$0.kind=="Prospecção"}.count) / \(ledger.salesTarget)")
                LabeledContent("Receita recebida"){Text(monthly.filter{$0.kind=="Receita"}.reduce(Decimal.zero){$0+$1.amount},format:.currency(code:"BRL"))}
            }
            Section("Novo registro"){
                Picker("Tipo",selection:$row.kind){ForEach(["Despesa","Receita","Prospecção","Follow-up","Reunião","Proposta","Cliente fechado","Candidatura"],id:\.self){Text($0)}}
                TextField("Categoria ou descrição",text:$row.category)
                if ["Despesa","Receita"].contains(row.kind){TextField("Valor (R$)",value:$row.amount,format:.number).keyboardType(.decimalPad)}
                Button("Registrar"){store.save{db in var l=db.ledger ?? Ledger();l.entries.append(row);db.ledger=l};if store.issue==nil{row=LedgerEntry()}}
                    .disabled(row.category.isEmpty || (["Despesa","Receita"].contains(row.kind) && row.amount<=0))
            }
            Section("Histórico"){ForEach(ledger.entries.reversed()){r in VStack(alignment:.leading){Text(r.kind+" · "+r.category);Text(r.date,style:.date).font(.caption);if r.cashChange != 0{Text(r.cashChange,format:.currency(code:"BRL"))}}.swipeActions{Button("Excluir",role:.destructive){store.save{$0.ledger?.entries.removeAll{$0.id==r.id}}}}}}
        }.navigationTitle("Financeiro").sheet(isPresented:$targets){
            NavigationStack{Form{
                ForEach(["Saldo inicial","Reserva","Meta mensal"],id:\.self){name in LabeledContent(name){TextField(name,value:name=="Reserva" ? $draft.reserve : (name=="Saldo inicial" ? $draft.opening:$draft.monthlyTarget),format:.number).keyboardType(.numbersAndPunctuation)}}
                Stepper("Prospecções: \(draft.salesTarget)",value:$draft.salesTarget,in:1...1000)
                Button("Salvar"){store.save{$0.ledger=draft};if store.issue==nil{targets=false}}
            }.navigationTitle("Metas")}
        }
    }
}
