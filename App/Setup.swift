import SwiftUI
struct Setup: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) var dismiss
    @State var draft = Database()
    @State var step = 0
    @State private var welcome=true
    @State private var conflict=""
    let titles = ["Dados pessoais","Objetivo físico","Áreas da vida","Rotina inicial","Hábitos","Porções","Permissões"]
    var body: some View {
        NavigationStack {
            if welcome && store.db.first==nil {
                VStack(spacing:24){
                    Spacer()
                    Image(systemName:"checkmark").font(.system(size:44,weight:.bold)).foregroundStyle(.white).frame(width:92,height:92).background(LinearGradient(colors:[Color(red:0.50,green:0.85,blue:0.60),accent],startPoint:.topLeading,endPoint:.bottomTrailing),in:RoundedRectangle(cornerRadius:28,style:.continuous)).shadow(color:accent.opacity(0.25),radius:16,y:8)
                    Text("Configurar o app").font(.largeTitle.bold()).foregroundStyle(ink)
                    Text("Defina seus dados, metas e rotina inicial.").font(.subheadline).foregroundStyle(muted)
                    VStack(alignment:.leading,spacing:12){ForEach(Array(zip(["Seus dados","Objetivo físico","Áreas da vida","Rotina","Hábitos"],[("person.fill",Tone.blue),("scope",.rose),("chart.bar.fill",.lilac),("calendar",.sand),("checkmark",.green)])),id:\.0){item in HStack(spacing:14){IconBadge(symbol:item.1.0,tone:item.1.1,size:34);Text(item.0).font(.body.weight(.medium)).foregroundStyle(ink)}}}.panel()
                    Spacer()
                    Button("Começar"){welcome=false}.buttonStyle(SoftButtonStyle()).padding(.horizontal,4)
                }.padding().frame(maxWidth:.infinity).background(paper)
            }else{Form {
                Section { ProgressView(value:Double(step+1),total:Double(titles.count)).tint(accent).animation(.spring(duration:0.4),value:step) }.listRowBackground(Color.clear)
                switch step {
                case 0:
                    LabeledContent("Nome"){TextField("Informar",text:$draft.profile.name).multilineTextAlignment(.trailing).accessibilityLabel("Nome")}
                    LabeledContent("Idade"){TextField("Informar",text:$draft.profile.age).keyboardType(.numberPad).multilineTextAlignment(.trailing).accessibilityLabel("Idade")}
                    LabeledContent("Altura (cm)"){TextField("Informar",text:$draft.profile.height).keyboardType(.decimalPad).multilineTextAlignment(.trailing).accessibilityLabel("Altura (cm)")}
                    LabeledContent("Peso (kg)"){TextField("Informar",text:$draft.profile.weight).keyboardType(.decimalPad).multilineTextAlignment(.trailing).accessibilityLabel("Peso (kg)")}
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
                    if store.db.first != nil {Text("Edite os horários e lembretes diretamente na Agenda.")} else {ForEach($draft.slots){$slot in
                        DatePicker(slot.title,selection:Binding(get:{Calendar.current.date(bySettingHour:slot.start/60,minute:slot.start%60,second:0,of:.now) ?? .now},set:{slot.start=Calendar.current.component(.hour,from:$0)*60+Calendar.current.component(.minute,from:$0)}),displayedComponents:.hourAndMinute)
                    }
                    if !conflict.isEmpty{Text(conflict)}}
                case 4:
                    ForEach($draft.habits) { $h in
                        VStack { Toggle(h.name,isOn:$h.enabled)
                            if h.enabled { Stepper("\(h.goal) \(h.unit)",value:$h.goal,in:1...100) }
                        }
                    }
                case 5:
                    Stepper("Copo: \(draft.profile.glass) ml",value:$draft.profile.glass,in:25...2000,step:25)
                    Stepper("Café: \(draft.profile.coffee) ml",value:$draft.profile.coffee,in:10...1000,step:10)
                    Stepper("Cafeína estimada: \(draft.profile.caffeine) mg/porção",value:$draft.profile.caffeine,in:0...500,step:5)
                default:
                    Label("Notificações",systemImage:"bell")
                    Text("Escolha os lembretes ao editar uma atividade na Agenda.")
                    Label("Saúde, Face ID e Tempo de Uso",systemImage:"hand.raised")
                    Text("O iPhone solicitará acesso quando você usar cada recurso.")
                }
            }.scrollContentBackground(.hidden).background(paper)
            .safeAreaInset(edge:.bottom) {
                Button(step == 6 ? "Salvar" : "Continuar") {
                    if step==3 && draft.slots.contains(where:{s in s.start+s.duration>1440 || draft.slots.contains(where:s.overlaps)}){conflict="Há horários sobrepostos. Ajuste a rotina antes de continuar."}
                    else if step < 6 {step += 1} else {
                        store.save { db in
                            if db.first == nil {db.slots=draft.slots};db.profile=draft.profile; db.habits=draft.habits; db.goals=draft.goals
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
                .buttonStyle(SetupButtonStyle())
                .padding(.horizontal,20).padding(.vertical,8).background(paper)

            }.navigationTitle(titles[step]).toolbar { if step>0 {ToolbarItem(placement:.topBarLeading){Button("Voltar"){step -= 1}}} }
            }
        }.onAppear {draft=store.db}
    }
}
struct Settings: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var updates: UpdateCenter
    @State var show=false
    @State private var redo=false
    var body: some View {
        List {
            Section("Minha rotina") {
                NavigationLink{HabitManager()}label:{Label("Meu plano: hábitos e metas",systemImage:"checklist")}
                Button{show=true}label:{Label("Editar perfil, metas e áreas",systemImage:"person.crop.circle")}
                NavigationLink{HabitReminders()}label:{Label("Lembretes",systemImage:"bell.badge")}
                NavigationLink{ProgressionView()}label:{Label("Progressão de 90 dias",systemImage:"stairs")}
                NavigationLink{Evolution()}label:{Label("Evolução e avaliações",systemImage:"chart.bar")}
            }
            Section("Cuidados e vida") {
                NavigationLink{CareView()}label:{Label("Aparência e autocuidado (pele, cabelo…)",systemImage:"sparkles")}
                NavigationLink{Finance()}label:{Label("Financeiro e carreira",systemImage:"banknote")}
                NavigationLink{Communication()}label:{Label("Comunicação",systemImage:"waveform")}
                NavigationLink{Control()}label:{Label("Controle digital e foco",systemImage:"iphone.slash")}
                if !updates.isDisabled("experiencia") {NavigationLink{ExperienceView()}label:{Label("Registrar experiência",systemImage:"star")}}
            }
            Section("App") {
                NavigationLink{UpdatesView()}label:{LabeledContent{if updates.available{Text("Nova versão").foregroundStyle(accentInk)}}label:{Label("Atualizações",systemImage:"arrow.down.circle")}}
                NavigationLink{NotificationSettings()}label:{Label("Notificações e alarmes",systemImage:"bell")}
                NavigationLink{LiveActivitySettings()}label:{Label("Atividades ao vivo",systemImage:"bolt.horizontal.circle")}
                NavigationLink{PushDiagnosticsView()}label:{Label("Diagnóstico de push",systemImage:"antenna.radiowaves.left.and.right")}
                #if canImport(AlarmKit)
                if #available(iOS 26.0,*){NavigationLink{Alarms()}label:{Label("Alarmes",systemImage:"alarm")}}
                #endif
                NavigationLink{AISettings()}label:{Label("Inteligência artificial",systemImage:"sparkle")}
                NavigationLink{CloudAccountView()}label:{LabeledContent{Text(CloudAccount.shared.signedIn ? "@"+CloudAccount.shared.username : "Criar")}label:{Label("Conta e backup na nuvem",systemImage:"person.crop.circle.badge.checkmark")}}
                NavigationLink{IntegrationsView()}label:{Label("Integrações",systemImage:"square.grid.2x2")}
                NavigationLink{BackupView()}label:{Label("Backup em arquivo",systemImage:"externaldrive")}
                CSVExportButton()
                Button{redo=true}label:{Label("Refazer configuração inicial",systemImage:"arrow.counterclockwise")}
                if FileManager.default.fileExists(atPath:store.url.path) { ShareLink(item:store.url){Label("Exportar dados pessoais",systemImage:"square.and.arrow.up")} }
            }
            Section("Armazenamento"){Text("Os registros ficam neste iPhone. O arquivo exportado contém seus dados pessoais.")}
        }.softBackground().navigationTitle("Configurações").sheet(isPresented:$show){Setup()}.fullScreenCover(isPresented:$redo){Onboarding(redoing:true).environmentObject(store).environmentObject(updates)}
    }
}
private struct SetupButtonStyle:ButtonStyle{
    @Environment(\.accessibilityReduceMotion) var reduce
    func makeBody(configuration:Configuration)->some View{
        configuration.label.font(.headline).foregroundStyle(.white).frame(maxWidth:.infinity,minHeight:52).background(accent,in:Capsule()).shadow(color:accent.opacity(0.22),radius:10,y:4).opacity(configuration.isPressed ? 0.82:1).scaleEffect(configuration.isPressed && !reduce ? 0.985:1)
    }
}
