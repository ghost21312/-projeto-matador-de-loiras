import SwiftUI
struct ProgressionView:View {
    @EnvironmentObject var store:Store
    @State var plan=Progression()
    var day:Int{Calendar.current.dateComponents([.day],from:Calendar.current.startOfDay(for:store.db.first ?? .now),to:Calendar.current.startOfDay(for:.now)).day!+1}
    var body:some View{
        Form {
            Section("Dia \(day) · etapa \(plan.stage+1)"){
                Stepper("Consistência mínima: \(plan.threshold)%",value:$plan.threshold,in:50...100,step:5)
                Stepper("Energia: \(plan.energy)/5",value:$plan.energy,in:1...5)
                Stepper("Disponibilidade: \(plan.availability)/5",value:$plan.availability,in:1...5)
                Stepper("Dificuldade: \(plan.difficulty)/5",value:$plan.difficulty,in:1...5)
                Toggle("Descanso suficiente",isOn:$plan.recovered)
                Button("Salvar avaliação"){store.save{$0.progression=plan}}
            }
            if let previous=Calendar.current.date(byAdding:.day,value:-1,to:.now),let next=plan.suggested(day:day,consistency:store.db.consistency(7,ending:previous),now:.now){
                let targets=Progression.stages[next]
                Section("Sugestão para os próximos dias"){
                    Text("Leitura: \(targets.0) páginas · Trabalho: \(targets.1) h · Comunicação: \(targets.2) min")
                    Button("Aceitar"){apply(next)}
                    Button("Adiar por uma semana"){plan.postponedUntil=Calendar.current.date(byAdding:.day,value:7,to:.now);store.save{$0.progression=plan}}
                }
            }else{Text("Manter metas atuais")}
            if plan.stage>0{Button("Reduzir uma etapa"){apply(plan.stage-1)}}
        }.navigationTitle("Progressão").onAppear{plan=store.db.progression ?? Progression()}
    }
    func apply(_ stage:Int){
        plan.stage=stage;plan.postponedUntil=nil
        let t=Progression.stages[stage]
        store.save{db in db.progression=plan
            for i in db.habits.indices{switch db.habits[i].name{case "Leitura":db.habits[i].goal=t.0;case "Trabalho":db.habits[i].goal=t.1;case "Comunicação":db.habits[i].goal=t.2;default:break}}
        }
    }
}
