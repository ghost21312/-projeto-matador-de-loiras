import SwiftUI
struct Setup: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) var dismiss
    @State var draft = Database()
    @State var step = 0
    let titles = ["Dados pessoais","Objetivo físico","Áreas da vida","Hábitos","Porções"]
    var body: some View {
        NavigationStack {
            Form {
                Section { ProgressView(value:Double(step+1),total:Double(titles.count)) }
                switch step {
                case 0:
                    TextField("Nome",text:$draft.profile.name)
                    TextField("Idade",text:$draft.profile.age).keyboardType(.numberPad)
                    TextField("Altura (cm)",text:$draft.profile.height).keyboardType(.decimalPad)
                    TextField("Peso (kg)",text:$draft.profile.weight).keyboardType(.decimalPad)
                    Picker("Atividade",selection:$draft.profile.activity) { ForEach(["Não informado","Baixa","Moderada","Alta"],id:\.self){Text($0)} }
                case 1:
                    Picker("Objetivo",selection:$draft.profile.objective) { ForEach(["Ganhar massa muscular","Perder gordura","Recomposição corporal","Manter peso","Melhorar condicionamento"],id:\.self){Text($0)} }.pickerStyle(.inline)
                case 2:
                    ForEach(Database.areas.indices,id:\.self) { i in
                        Section(Database.areas[i]) {
                            if store.db.first == nil { Stepper("Inicial: \(Int(draft.baseline[i]))",value:$draft.baseline[i],in:0...10) }
                            Stepper("Meta: \(Int(draft.goals[i]))",value:$draft.goals[i],in:0...10)
                        }
                    }
                case 3:
                    ForEach($draft.habits) { $h in
                        VStack { Toggle(h.name,isOn:$h.enabled)
                            if h.enabled { Stepper("\(h.goal) \(h.unit)",value:$h.goal,in:1...100) }
                        }
                    }
                default:
                    Stepper("Copo: \(draft.profile.glass) ml",value:$draft.profile.glass,in:25...2000,step:25)
                    Stepper("Café: \(draft.profile.coffee) ml",value:$draft.profile.coffee,in:10...1000,step:10)
                    Stepper("Cafeína estimada: \(draft.profile.caffeine) mg/porção",value:$draft.profile.caffeine,in:0...500,step:5)
                }
            }.scrollContentBackground(.hidden).background(paper)
            .safeAreaInset(edge:.bottom) {
                Button(step == 4 ? "Salvar" : "Continuar") {
                    if step < 4 {step += 1} else {
                        store.save { db in
                            db.profile=draft.profile; db.habits=draft.habits; db.goals=draft.goals
                            if db.first == nil {db.first = .now; db.baseline=draft.baseline}
                            let key=Database.key(.now,.current)
                            let revised=db.habits.filter { $0.enabled && $0.weekdays.contains(Calendar.current.component(.weekday,from:.now)) }
                            if var today=db.days[key] {
                                today.plan=revised + today.plan.filter { old in !revised.contains(where:{$0.id==old.id}) && today.count(old)>0 }
                                db.days[key]=today
                            }
                            db.snapshot(through:.now)
                        }
                        if store.issue == nil {dismiss()}
                    }
                }
                .buttonStyle(.borderedProminent).buttonBorderShape(.capsule).controlSize(.large)
                .frame(maxWidth:.infinity).padding(.vertical,8).background(.regularMaterial)

            }.navigationTitle(titles[step]).toolbar { if step>0 {ToolbarItem(placement:.topBarLeading){Button("Voltar"){step -= 1}}} }
        }.onAppear {draft=store.db}
    }
}
struct Settings: View {
    @EnvironmentObject var store: Store
    @State var show=false
    var body: some View {
        List {
            NavigationLink("Financeiro e carreira"){Finance()}
            NavigationLink("Comunicação"){Communication()}
            NavigationLink("Progressão de 90 dias"){ProgressionView()}
            NavigationLink("Aparência e autocuidado"){CareView()}
            Button("Editar perfil, metas e hábitos"){show=true}
            if FileManager.default.fileExists(atPath:store.url.path) { ShareLink(item:store.url){Label("Exportar dados pessoais",systemImage:"square.and.arrow.up")} }
            Section("Armazenamento"){Text("Os registros ficam neste iPhone. O arquivo exportado contém seus dados pessoais.")}
        }.navigationTitle("Configurações").sheet(isPresented:$show){Setup()}
    }
}
