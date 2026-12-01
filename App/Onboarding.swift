import SwiftUI

/// Configuração inicial por perguntas. Tudo vira `LifePlanAnswers` → `PlanBuilder` monta agenda e hábitos.
struct Onboarding: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var updates: UpdateCenter
    @Environment(\.accessibilityReduceMotion) var reduce
    @Environment(\.dismiss) var dismiss
    /// Refazendo a configuração (o histórico é mantido; agenda e hábitos são substituídos).
    var redoing = false
    @StateObject private var permissions = PermissionCenter()
    @State private var step = 0
    @State private var forward = true
    @State private var profile = Profile(age:"")
    @State private var answers = Onboarding.starter
    @State private var prefs = NotifyPrefs()
    @State private var face: String?
    @State private var bodyPhoto: String?
    @State private var chat = false
    @State private var customActivity = ""
    @State private var customHabit = ""

    static let lastStep = 9
    static var starter: LifePlanAnswers {
        var a = LifePlanAnswers()
        a.goals = (0..<6).map { AreaGoal(area:$0, text:"", current:5, target:8) }
        return a
    }

    var body: some View {
        VStack(spacing:0){
            if step > 0 {
                HStack(spacing:12){
                    Button{ go(step == 6 && answers.notes.hasPrefix("[IA]") ? 0 : step-1) }label:{
                        Image(systemName:"chevron.left").font(.headline).foregroundStyle(ink).frame(width:40,height:40).background(.white,in:Circle()).shadow(color:.black.opacity(0.05),radius:6,y:2)
                    }.accessibilityLabel("Voltar")
                    ProgressView(value:Double(step),total:Double(Self.lastStep)).tint(accent)
                        .animation(reduce ? nil : .spring(duration:0.4),value:step)
                }.padding(.horizontal,20).padding(.top,8).padding(.bottom,4)
            }
            ZStack{
                ScrollView{
                    VStack(alignment:.leading,spacing:16){ page }
                        .frame(maxWidth:.infinity,alignment:.leading)
                        .padding(20).padding(.bottom,90)
                }
                .scrollDismissesKeyboard(.interactively)
                .id(step)
                .transition(.asymmetric(insertion:.move(edge:forward ? .trailing:.leading),removal:.move(edge:forward ? .leading:.trailing)))
            }.frame(maxWidth:.infinity,maxHeight:.infinity).clipped()
        }
        .background(paper.ignoresSafeArea())
        .safeAreaInset(edge:.bottom){ if step > 0 { footer } }
        .task { await permissions.refresh() }
        .onAppear {
            guard redoing, step == 0 else { return }
            profile = store.db.profile
            if let saved = store.db.lifePlan { answers = saved }
            if answers.goals.count != 6 { answers.goals = (0..<6).map { AreaGoal(area:$0,text:"",current:store.db.scores[$0].rounded(),target:store.db.goals[$0]) } }
            prefs = store.db.notify ?? prefs
        }
        .fullScreenCover(isPresented:$chat){
            OnboardingChat { result in
                chat = false
                guard let result else { return }
                merge(result)
                go(6)
            }.environmentObject(updates)
        }
    }

    // MARK: Navegação
    private func go(_ next:Int) {
        forward = next > step
        withAnimation(reduce ? nil : .spring(duration:0.42,bounce:0.12)) { step = max(0,min(next,Self.lastStep)) }
    }
    private var canContinue: Bool {
        switch step {
        case 7: return Store.uiTesting || (face != nil && bodyPhoto != nil)
        default: return true
        }
    }
    private var footer: some View {
        VStack(spacing:6){
            if step == 7 && !canContinue { Text("As duas fotos são obrigatórias para o acompanhamento.").font(.caption).foregroundStyle(muted) }
            Button(step == Self.lastStep ? "Concluir" : "Continuar"){ step == Self.lastStep ? finish() : go(step+1) }
                .buttonStyle(SoftButtonStyle()).disabled(!canContinue)
        }.padding(.horizontal,20).padding(.vertical,10).background(paper.opacity(0.96))
    }

    // MARK: Etapas
    @ViewBuilder private var page: some View {
        switch step {
        case 0: welcome
        case 1: aboutYou
        case 2: sleep
        case 3: meals
        case 4: activities
        case 5: goals
        case 6: habits
        case 7: photos
        case 8: permissionsStep
        default: review
        }
    }

    private var welcome: some View {
        VStack(alignment:.leading,spacing:22){
            Spacer(minLength:30)
            Image(systemName:"checkmark").font(.system(size:42,weight:.bold)).foregroundStyle(.white).frame(width:88,height:88)
                .background(LinearGradient(colors:[Color(red:0.55,green:0.86,blue:0.64),accent],startPoint:.topLeading,endPoint:.bottomTrailing),in:RoundedRectangle(cornerRadius:26,style:.continuous))
                .shadow(color:accent.opacity(0.25),radius:16,y:8)
            QuestionHeader(title:"Vamos montar o app para a sua rotina",subtitle:"Você responde algumas perguntas sobre horários, atividades e metas. Dá para mudar tudo depois.")
            VStack(spacing:12){
                Button("Responder perguntas"){ go(1) }.buttonStyle(SoftButtonStyle())
                Button{ chat = true }label:{ Label("Conversar com a IA",systemImage:"sparkles") }.buttonStyle(SoftButtonStyle(prominent:false))
                Text("A conversa usa o Gemini (Google) com a sua chave. Sem chave, use as perguntas.").font(.caption).foregroundStyle(muted)
                if redoing {
                    Text("Ao concluir, a agenda e os hábitos são substituídos pelo novo plano. Registros anteriores continuam no histórico.").font(.caption).foregroundStyle(muted)
                    Button("Cancelar"){ dismiss() }.font(.subheadline).frame(maxWidth:.infinity)
                }
            }
        }
    }

    private var aboutYou: some View {
        VStack(alignment:.leading,spacing:16){
            QuestionHeader(title:"Sobre você",subtitle:"Usado para metas de nutrição e para personalizar o plano.")
            VStack(spacing:0){
                field("Nome",$profile.name,.default)
                Divider()
                field("Idade",$profile.age,.numberPad)
                Divider()
                field("Altura (cm)",$profile.height,.decimalPad)
                Divider()
                field("Peso (kg)",$profile.weight,.decimalPad)
            }.panel()
            Text("Nível de atividade física").font(.headline).foregroundStyle(ink)
            FlowLayout{ ForEach(["Baixa","Moderada","Alta"],id:\.self){ a in Chip(title:a,selected:profile.activity==a){ profile.activity=a } } }
            Text("Objetivo físico").font(.headline).foregroundStyle(ink)
            FlowLayout{ ForEach(["Ganhar massa muscular","Perder gordura","Recomposição corporal","Manter peso","Melhorar condicionamento"],id:\.self){ o in Chip(title:o,selected:profile.objective==o){ profile.objective=o } } }
        }
    }
    private func field(_ title:String,_ text:Binding<String>,_ keyboard:UIKeyboardType)->some View {
        HStack{ Text(title).foregroundStyle(ink); Spacer(); TextField("Informar",text:text).keyboardType(keyboard).multilineTextAlignment(.trailing).foregroundStyle(ink).accessibilityLabel(title) }.padding(.vertical,10)
    }

    private var sleep: some View {
        VStack(alignment:.leading,spacing:16){
            QuestionHeader(title:"Que horas você quer acordar e dormir?",subtitle:"O alarme e os lembretes usam esses horários.")
            VStack(spacing:12){
                TimeRow(title:"Acordar",minutes:$answers.wake)
                Divider()
                TimeRow(title:"Dormir",minutes:$answers.sleep)
            }.panel()
            Toggle(isOn:Binding(get:{answers.weekendWake != nil},set:{on in answers.weekendWake = on ? answers.wake+90 : nil; answers.weekendSleep = on ? min(answers.sleep+30,1439) : nil})){
                Text("Horário diferente no fim de semana").foregroundStyle(ink)
            }.tint(accent).panel()
            if answers.weekendWake != nil {
                VStack(spacing:12){
                    TimeRow(title:"Acordar (sáb e dom)",minutes:Binding(get:{answers.weekendWake ?? answers.wake},set:{answers.weekendWake=$0}))
                    Divider()
                    TimeRow(title:"Dormir (sáb e dom)",minutes:Binding(get:{answers.weekendSleep ?? answers.sleep},set:{answers.weekendSleep=$0}))
                }.panel().transition(.move(edge:.top).combined(with:.opacity))
            }
            let hours = Double((answers.sleep < answers.wake ? answers.wake - answers.sleep : 1440 - answers.sleep + answers.wake)) / 60
            Label(String(format:"%.1f h de sono por noite",hours),systemImage:"moon.zzz.fill").font(.subheadline).foregroundStyle(muted)
        }.animation(.spring(duration:0.35),value:answers.weekendWake != nil)
    }

    static let mealPresets:[(String,Int,Int)]=[("Café da manhã",-1,20),("Almoço",720,45),("Lanche",960,20),("Jantar",1170,30),("Ceia",1290,15)]
    private var meals: some View {
        VStack(alignment:.leading,spacing:16){
            QuestionHeader(title:"Quais refeições você faz?",subtitle:"Escolha e ajuste os horários.")
            FlowLayout{ ForEach(Self.mealPresets,id:\.0){ m in
                Chip(title:m.0,symbol:"fork.knife",selected:answers.meals.contains{$0.title==m.0}){ toggle(&answers.meals,PlanBlock(title:m.0,start:m.1<0 ? answers.wake+30 : m.1,duration:m.2,days:Array(1...7))) }
            } }
            ForEach($answers.meals){ $meal in
                VStack(alignment:.leading,spacing:10){
                    Text(meal.title).font(.headline).foregroundStyle(ink)
                    TimeRow(title:"Horário",minutes:$meal.start)
                    DurationRow(minutes:$meal.duration)
                }.panel().transition(.scale(scale:0.96).combined(with:.opacity))
            }
        }.animation(.spring(duration:0.35),value:answers.meals.map(\.title))
    }

    static let activityPresets:[(String,String,Int,Int,[Int])]=[
        ("Trabalho","briefcase.fill",540,480,Array(2...6)),("Estudo","book.closed.fill",840,120,Array(2...6)),
        ("Faculdade","graduationcap.fill",1140,180,Array(2...6)),("Academia","dumbbell.fill",1080,75,[2,4,6]),
        ("Corrida","figure.run",420,40,[3,5,7]),("Leitura","book.fill",1260,20,Array(1...7)),
        ("Comunicação","waveform",1035,15,Array(1...7)),("Meditação","brain.head.profile",480,10,Array(1...7)),
        ("Esporte","sportscourt.fill",1140,90,[4]),("Igreja","building.columns.fill",1080,90,[1]),
        ("Projeto pessoal","hammer.fill",1200,60,Array(2...6)),("Lazer","gamecontroller.fill",1230,90,Array(1...7))]
    private var activities: some View {
        VStack(alignment:.leading,spacing:16){
            QuestionHeader(title:"O que ocupa o seu dia?",subtitle:"Marque o que você faz ou quer começar a fazer. Ajuste horário, duração e dias.")
            FlowLayout{ ForEach(Self.activityPresets,id:\.0){ a in
                Chip(title:a.0,symbol:a.1,selected:answers.activities.contains{$0.title==a.0}){ toggle(&answers.activities,PlanBlock(title:a.0,start:a.2,duration:a.3,days:a.4)) }
            } }
            HStack{
                TextField("Outra atividade",text:$customActivity).padding(12).background(.white,in:RoundedRectangle(cornerRadius:14,style:.continuous))
                Button{ addCustomActivity() }label:{ Image(systemName:"plus").font(.headline).foregroundStyle(.white).frame(width:44,height:44).background(accent,in:Circle()) }
                    .disabled(customActivity.trimmingCharacters(in:.whitespaces).isEmpty).accessibilityLabel("Adicionar atividade")
            }
            ForEach($answers.activities){ $item in
                VStack(alignment:.leading,spacing:10){
                    HStack{
                        Text(item.title).font(.headline).foregroundStyle(ink)
                        Spacer()
                        Button{ answers.activities.removeAll{$0.id==item.id} }label:{ Image(systemName:"xmark").font(.caption.weight(.bold)).foregroundStyle(muted).frame(width:30,height:30).background(Tone.gray.fill,in:Circle()) }.accessibilityLabel("Remover \(item.title)")
                    }
                    TimeRow(title:"Início",minutes:$item.start)
                    DurationRow(minutes:$item.duration)
                    DaysRow(days:$item.days)
                }.panel().transition(.scale(scale:0.96).combined(with:.opacity))
            }
        }.animation(.spring(duration:0.35),value:answers.activities.map(\.title))
    }
    private func addCustomActivity() {
        let name=customActivity.trimmingCharacters(in:.whitespaces)
        guard !name.isEmpty,!answers.activities.contains(where:{$0.title.caseInsensitiveCompare(name) == .orderedSame}) else{return}
        answers.activities.append(PlanBlock(title:name,start:1080,duration:60,days:Array(1...7)))
        customActivity=""
    }
    private func toggle(_ list:inout [PlanBlock],_ block:PlanBlock) {
        if let i=list.firstIndex(where:{$0.title==block.title}) { list.remove(at:i) } else { list.append(block) }
    }

    static let areaSymbols=["sun.max.fill","heart.fill","flag.fill","bolt.fill","person.2.fill","wallet.pass.fill"]
    static let areaTones:[Tone]=[.sand,.rose,.green,.sand,.lilac,.blue]
    static let areaIdeas=[
        ["Ter mais lazer","Sair mais com amigos","Viajar","Ter um hobby"],
        ["Ganhar massa muscular","Perder gordura","Dormir melhor","Beber mais água","Reduzir café"],
        ["Crescer na carreira","Crescer minha empresa","Estudar algo novo","Ler mais"],
        ["Cumprir a rotina","Menos tempo de tela","Acordar no horário","Parar de procrastinar"],
        ["Conversar melhor","Conhecer pessoas","Mais tempo com a família","Mais confiança"],
        ["Juntar reserva","Aumentar a renda","Controlar gastos","Quitar dívidas"]]
    private var goals: some View {
        VStack(alignment:.leading,spacing:16){
            QuestionHeader(title:"O que você quer melhorar?",subtitle:"Para cada área: como está hoje (0 a 10), onde quer chegar e o que quer alcançar.")
            ForEach(answers.goals.indices,id:\.self){ i in
                VStack(alignment:.leading,spacing:12){
                    HStack(spacing:12){ IconBadge(symbol:Self.areaSymbols[i],tone:Self.areaTones[i]); Text(Database.areas[i]).font(.headline).foregroundStyle(ink) }
                    TextField("O que você quer alcançar?",text:$answers.goals[i].text,axis:.vertical).lineLimit(1...3)
                        .padding(12).background(paper,in:RoundedRectangle(cornerRadius:14,style:.continuous))
                    FlowLayout{ ForEach(Self.areaIdeas[i],id:\.self){ idea in
                        Chip(title:idea,selected:answers.goals[i].text.contains(idea)){ appendIdea(idea,to:i) }
                    } }
                    scoreRow("Hoje",$answers.goals[i].current)
                    scoreRow("Meta",$answers.goals[i].target)
                }.panel()
            }
        }
    }
    private func appendIdea(_ idea:String,to i:Int) {
        var text=answers.goals[i].text
        if text.contains(idea) { text=text.replacingOccurrences(of:idea,with:"").replacingOccurrences(of:", ,",with:",").trimmingCharacters(in:CharacterSet(charactersIn:", ")) }
        else { text = text.isEmpty ? idea : text+", "+idea }
        answers.goals[i].text=text
    }
    private func scoreRow(_ title:String,_ value:Binding<Double>)->some View {
        HStack{
            Text(title).font(.subheadline).foregroundStyle(muted).frame(width:44,alignment:.leading)
            Slider(value:value,in:0...10,step:1).tint(accent)
            Text("\(Int(value.wrappedValue))").font(.subheadline.monospacedDigit().weight(.semibold)).foregroundStyle(ink).frame(width:26)
        }
    }

    /// Sugestões de hábitos a partir das atividades e metas.
    private var habitIdeas:[HabitChoice] {
        var list:[HabitChoice]=[]
        func add(_ h:HabitChoice){ if !list.contains(where:{$0.name==h.name}) { list.append(h) } }
        for a in answers.activities {
            switch a.title {
            case "Academia": add(HabitChoice(name:"Academia",symbol:"dumbbell.fill",unit:"treino",goal:1,area:1,days:a.days))
            case "Corrida": add(HabitChoice(name:"Corrida",symbol:"figure.run",unit:"treino",goal:1,area:1,days:a.days))
            case "Leitura": add(HabitChoice(name:"Leitura",symbol:"book.fill",unit:"páginas",goal:10,area:2,days:a.days))
            case "Trabalho","Projeto pessoal": add(HabitChoice(name:a.title,symbol:"briefcase.fill",unit:"blocos de 1 h",goal:max(1,a.duration/60),area:2,days:a.days))
            case "Estudo","Faculdade": add(HabitChoice(name:a.title,symbol:"book.closed.fill",unit:"blocos de 1 h",goal:max(1,a.duration/60),area:2,days:a.days))
            case "Comunicação": add(HabitChoice(name:"Comunicação",symbol:"waveform",unit:"min",goal:10,area:4,days:a.days))
            case "Meditação": add(HabitChoice(name:"Meditação",symbol:"brain.head.profile",unit:"min",goal:10,area:0,days:a.days))
            default: add(HabitChoice(name:a.title,symbol:"checkmark.circle",unit:"vez",goal:1,area:0,days:a.days))
            }
        }
        let glasses=max(1,Int((2500.0/Double(max(profile.glass,50))).rounded()))
        for h in [HabitChoice(name:"Água",symbol:"drop.fill",unit:"copos",goal:glasses,area:1),
                  HabitChoice(name:"Café",symbol:"cup.and.saucer.fill",unit:"porções",goal:4,area:1,limit:true),
                  HabitChoice(name:"Higiene",symbol:"shower.fill",unit:"registro",goal:1,area:1),
                  HabitChoice(name:"Cuidados com a pele",symbol:"sparkles",unit:"vez",goal:1,area:1),
                  HabitChoice(name:"Interação social",symbol:"person.2.fill",unit:"interação",goal:1,area:4),
                  HabitChoice(name:"Registrar gastos",symbol:"wallet.pass.fill",unit:"vez",goal:1,area:5),
                  HabitChoice(name:"Planejar o dia",symbol:"list.bullet.clipboard.fill",unit:"vez",goal:1,area:3)] { add(h) }
        for h in answers.habits { add(h) }
        return list
    }
    private var habits: some View {
        VStack(alignment:.leading,spacing:16){
            QuestionHeader(title:"Quais hábitos você quer acompanhar?",subtitle:"Cada um aparece em Hoje com sua meta diária. Toque para escolher.")
            FlowLayout{ ForEach(habitIdeas,id:\.name){ h in
                Chip(title:h.name,symbol:h.symbol,selected:answers.habits.contains{$0.name==h.name}){
                    if let i=answers.habits.firstIndex(where:{$0.name==h.name}) { answers.habits.remove(at:i) } else { answers.habits.append(h) }
                }
            } }
            HStack{
                TextField("Outro hábito",text:$customHabit).padding(12).background(.white,in:RoundedRectangle(cornerRadius:14,style:.continuous))
                Button{
                    let name=customHabit.trimmingCharacters(in:.whitespaces)
                    if !name.isEmpty && !answers.habits.contains(where:{$0.name==name}) { answers.habits.append(HabitChoice(name:name)) }
                    customHabit=""
                }label:{ Image(systemName:"plus").font(.headline).foregroundStyle(.white).frame(width:44,height:44).background(accent,in:Circle()) }
                    .disabled(customHabit.trimmingCharacters(in:.whitespaces).isEmpty).accessibilityLabel("Adicionar hábito")
            }
            ForEach($answers.habits){ $h in
                VStack(alignment:.leading,spacing:10){
                    HStack(spacing:12){ IconBadge(symbol:h.symbol,tone:h.limit ? .sand : .green,size:34); Text(h.name).font(.headline).foregroundStyle(ink) }
                    Stepper(value:$h.goal,in:1...500){ Text("\(h.limit ? "Limite" : "Meta"): \(h.goal) \(h.unit) por dia").font(.subheadline).foregroundStyle(ink) }
                    if h.name=="Água" { Stepper("Copo: \(profile.glass) ml",value:$profile.glass,in:50...2000,step:50).font(.subheadline) }
                    if h.name=="Café" {
                        Stepper("Porção: \(profile.coffee) ml",value:$profile.coffee,in:10...500,step:10).font(.subheadline)
                        Stepper("Cafeína: \(profile.caffeine) mg/porção",value:$profile.caffeine,in:0...400,step:10).font(.subheadline)
                    }
                    DaysRow(days:$h.days)
                }.panel().transition(.scale(scale:0.96).combined(with:.opacity))
            }
        }.animation(.spring(duration:0.35),value:answers.habits.map(\.name))
    }

    private var photos: some View {
        VStack(alignment:.leading,spacing:16){
            QuestionHeader(title:"Fotos de acompanhamento",subtitle:"Rosto e corpo, para comparar sua evolução. Ficam só neste iPhone. O app pede novas fotos a cada \(store.db.care.photoInterval ?? 15) dias.")
            PhotoSlotCard(title:"Rosto",hint:"De frente, luz natural, sem filtro.",symbol:"person.crop.circle",front:true,file:$face)
            PhotoSlotCard(title:"Corpo",hint:"De frente, corpo inteiro, mesma roupa e lugar nas próximas.",symbol:"figure.stand",front:false,file:$bodyPhoto)
        }
    }

    private var permissionsStep: some View {
        VStack(alignment:.leading,spacing:14){
            QuestionHeader(title:"Permissões do iPhone",subtitle:"Toque em Ativar e o iPhone pergunta. Tudo é opcional e pode ser mudado nos Ajustes.")
            ForEach(Permission.available){ PermissionCard(permission:$0,center:permissions) }
            if let note=permissions.note { Text(note).font(.caption).foregroundStyle(muted) }
        }
    }

    private var review: some View {
        let plan=PlanBuilder.build(answers)
        return VStack(alignment:.leading,spacing:16){
            QuestionHeader(title:"Seu plano",subtitle:"Montado a partir das suas respostas. Você pode editar tudo depois na Agenda e em Meus hábitos.")
            if !plan.conflicts.isEmpty {
                HStack(alignment:.top,spacing:12){
                    IconBadge(symbol:"exclamationmark",tone:.rose,size:32)
                    Text("Não couberam no dia: \(plan.conflicts.joined(separator:", ")). Volte e ajuste os horários, ou edite depois na Agenda.").font(.subheadline).foregroundStyle(ink)
                }.panel(rose)
            }
            VStack(alignment:.leading,spacing:10){
                Text("Agenda de segunda").font(.headline).foregroundStyle(ink)
                ForEach(plan.slots.filter{$0.days.contains(2)}.sorted{$0.start<$1.start}){ s in
                    HStack{ Text(s.clock).font(.subheadline.monospacedDigit()).foregroundStyle(muted).frame(width:52,alignment:.leading); Text(s.title).font(.subheadline).foregroundStyle(ink); Spacer(); Text("\(s.duration)′").font(.caption).foregroundStyle(muted) }
                }
            }.panel()
            VStack(alignment:.leading,spacing:10){
                Text("Hábitos").font(.headline).foregroundStyle(ink)
                FlowLayout{ ForEach(plan.habits){ h in Label(h.name,systemImage:h.symbol).font(.subheadline).padding(.horizontal,12).padding(.vertical,8).background(mint,in:Capsule()).foregroundStyle(accentInk) } }
            }.panel()
            VStack(alignment:.leading,spacing:12){
                Toggle("Lembretes da agenda",isOn:$prefs.enabled).tint(accent)
                if prefs.enabled { Stepper("Avisar \(prefs.leadMinutes) min antes",value:$prefs.leadMinutes,in:0...60,step:5) }
                if #available(iOS 26.0,*) { Toggle("Alarme para acordar",isOn:$prefs.wakeAlarm).tint(accent) }
                Toggle("Bloquear o app com Face ID",isOn:$prefs.faceLock).tint(accent)
            }.font(.subheadline).foregroundStyle(ink).panel()
        }
    }

    // MARK: IA e conclusão
    private func merge(_ result:OnboardingChatResult) {
        answers = result.answers
        if answers.goals.count != 6 {
            var goals=Self.starter.goals
            for g in answers.goals where (0..<6).contains(g.area) { goals[g.area]=g }
            answers.goals=goals
        }
        answers.notes = "[IA] " + answers.notes
        if let name=result.name, !name.isEmpty { profile.name=name }
        if let objective=result.objective, !objective.isEmpty { profile.objective=objective }
    }

    private func finish() {
        let plan=PlanBuilder.build(answers)
        let slots=plan.slots.map{ s -> Slot in var s=s; s.remind = s.title != "Banho e higiene"; return s }
        let photos=[face.map{BodyRecord(weight:Double(profile.weight.replacingOccurrences(of:",",with:".")),photo:$0,kind:"rosto")},
                    bodyPhoto.map{BodyRecord(photo:$0,kind:"corpo")}].compactMap{$0}
        let goals=answers.goals.sorted{$0.area<$1.area}
        store.save{ db in
            db.profile=profile
            db.lifePlan=answers
            db.slots=slots
            db.habits=plan.habits
            if goals.count==6 { db.baseline=goals.map(\.current); db.goals=goals.map(\.target) }
            db.notify=prefs
            db.care.bodyRecords=(db.care.bodyRecords ?? [])+photos
            if db.first == nil { db.first = .now }
        }
        guard store.issue == nil else { return }
        store.replan(immediately:true)
        if redoing { dismiss() }
        #if canImport(AlarmKit)
        if #available(iOS 26.0,*), prefs.wakeAlarm { let db=store.db; Task{ try? await WakeAlarm.sync(db) } }
        #endif
    }
}
