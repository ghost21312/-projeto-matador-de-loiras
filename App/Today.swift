import SwiftUI
struct Today: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var updates: UpdateCenter
    @Environment(\.accessibilityReduceMotion) var reduce
    @State var date = Date()
    @State var history: Habit?
    @State var following = true
    @State private var calendarOpen=false
    @State private var blocked:Habit?
    @State private var running=false
    @State private var reading:Habit?
    @State private var reviewing=false
    @ObservedObject private var router=AppRouter.shared
    @AppStorage("mdl.eventsDone") private var eventsDone=""
    /// Hora em que cada compromisso foi marcado como feito ("marca=HH:MM|...").
    @AppStorage("mdl.eventsDoneAt") private var eventsDoneAt=""
    @AppStorage("mdl.calendarAsked") private var calendarAsked=false
    @State private var removing:Habit?
    @State private var removingEvent:(id:String,title:String,start:Int)?
    @State private var calendarTick=0
    /// Sem acesso ao Calendário (ex.: app instalado de novo), os compromissos do iPhone não aparecem: pede aqui.
    private var calendarCard: some View {
        HStack(spacing:14){
            IconBadge(symbol:"calendar.badge.exclamationmark",tone:.blue,size:42)
            VStack(alignment:.leading,spacing:2){
                Text("Mostrar compromissos do Calendário").font(.headline).foregroundStyle(ink)
                Text("Corte, médico, reuniões: entram em Hoje na ordem do dia.").font(.caption).foregroundStyle(muted)
            }
            Spacer()
            Button("Permitir"){Task{ let ok=await CalendarSync.requestAccess(); if !ok { if let url=URL(string:UIApplication.openSettingsURLString){await UIApplication.shared.open(url)} }; calendarAsked=ok; calendarTick+=1 }}
                .font(.subheadline.weight(.semibold)).buttonStyle(.borderedProminent).tint(Tone.blue.ink)
        }.panel(Tone.blue.fill.opacity(0.5)).id(calendarTick)
    }
    /// Compromissos avulsos do dia (agenda com data marcada e calendário do iPhone).
    var events:[(id:String,title:String,start:Int)] {
        let cal=Calendar.current
        // Tudo da agenda de hoje que não já aparece como card de hábito (refeições ficam no card de Alimentação).
        let used=Set(d.plan.compactMap{relatedSlot($0)?.id})
        let mealWords=["cafe da manha","almoco","jantar","lanche","ceia"]
        let meals=Set((store.db.lifePlan?.meals ?? []).map{FoodSearch.normalize($0.title)})
        let routine=Set(["Água e cama","Dormir"])
        let own=store.db.slots.filter{s in
            guard s.applies(date), !used.contains(s.id), !routine.contains(s.title), !store.db.overridden(s,on:date) else { return false }
            if s.onlyDate != nil { return true }
            let t=FoodSearch.normalize(s.title)
            return !meals.contains(t) && !mealWords.contains{t.contains($0)} && !d.plan.contains{FoodSearch.normalize($0.name)==t || FoodSearch.normalize($0.role)==t}
        }.map{(id:$0.id.uuidString,title:$0.title,start:$0.start)}
        // Mesmo horário repetido (ex.: criado duas vezes): mostra uma vez só.
        var seen=Set<String>()
        let unique=own.filter{ seen.insert(Slot.norm($0.title)+"@\($0.start)").inserted }
        let phone=CalendarSync.events(on:date).filter{!$0.isAllDay}.map{e in (id:e.calendarItemIdentifier,title:e.title ?? "Compromisso",start:cal.component(.hour,from:e.startDate)*60+cal.component(.minute,from:e.startDate))}
        return (unique+phone).sorted{$0.start<$1.start}
    }
    /// Marcado pelo nome + horário (o id do horário muda quando a rotina é refeita); aceita também a marca antiga pelo id.
    static func doneKey(_ title:String,_ start:Int)->String { Slot.norm(title)+"@"+String(start) }
    func eventDone(_ e:(id:String,title:String,start:Int))->Bool {
        let list=eventsDone.split(separator:"|")
        return list.contains{$0==Substring(key+Self.doneKey(e.title,e.start))} || list.contains{$0==Substring(key+e.id)}
    }
    func eventDoneAt(_ e:(id:String,title:String,start:Int))->String? {
        let mark=key+Self.doneKey(e.title,e.start)+"="
        guard let hit=eventsDoneAt.split(separator:"|").first(where:{$0.hasPrefix(mark)}) else { return nil }
        let clock=String(hit.dropFirst(mark.count)), parts=clock.split(separator:":").compactMap{Int($0)}
        guard parts.count==2 else { return nil }
        let diff=parts[0]*60+parts[1]-e.start
        return "Feito às "+clock+(abs(diff)>=5 ? " ("+Self.gap(abs(diff))+(diff<0 ? " antes)" : " depois)") : "")
    }
    private func eventRow(_ e:(id:String,title:String,start:Int))->some View {
        let done=eventDone(e)
        return HStack(spacing:14){
            IconBadge(symbol:done ? "checkmark":"calendar",tone:done ? .green:.blue,size:42)
            VStack(alignment:.leading,spacing:4){
                Text(e.title).font(.headline).foregroundStyle(ink)
                Text(String(format:"%02d:%02d",e.start/60,e.start%60)+" · compromisso").font(.subheadline).foregroundStyle(muted)
                if done, let at=eventDoneAt(e) { Label(at,systemImage:"clock.badge.checkmark").font(.caption.weight(.medium)).foregroundStyle(accentInk) }
            }
            Spacer()
            Button{
                var list=eventsDone.split(separator:"|").map(String.init).filter{!$0.isEmpty}
                let mark=key+Self.doneKey(e.title,e.start)
                var times=eventsDoneAt.split(separator:"|").map(String.init).filter{!$0.isEmpty && !$0.hasPrefix(mark+"=")}
                if done { list.removeAll{$0==mark || $0==key+e.id} } else {
                    list.append(mark)
                    let c=Calendar.current.dateComponents([.hour,.minute],from:.now)
                    if Calendar.current.isDateInToday(date) { times.append(mark+"="+String(format:"%02d:%02d",c.hour ?? 0,c.minute ?? 0)) }
                }
                eventsDoneAt=times.suffix(200).joined(separator:"|")
                withAnimation(.spring(duration:0.3)){eventsDone=list.suffix(200).joined(separator:"|")}
                store.replan(immediately:true)   // tira os avisos do que já foi feito
            }label:{
                Image(systemName:done ? "checkmark":"plus").font(.system(size:15,weight:.bold)).foregroundStyle(done ? accentInk:Tone.blue.ink)
                    .frame(width:36,height:36).background(done ? Color.white.opacity(0.7):Tone.blue.fill,in:Circle()).frame(width:44,height:44)
            }.buttonStyle(PressScale()).accessibilityLabel(done ? "Desmarcar \(e.title)" : "Marcar \(e.title)")
        }.padding(.horizontal,14).padding(.vertical,12).cardSurface(done ? mint:.white,radius:22)
        .contextMenu{
            if store.db.slots.contains(where:{$0.id.uuidString==e.id}) {
                Button("Excluir compromisso",systemImage:"trash",role:.destructive){ removingEvent=e }
            }
        }
        // Só os da agenda do app (os do Calendário do iPhone se apagam lá).
        .swipeToDelete(enabled:store.db.slots.contains{$0.id.uuidString==e.id}){ removingEvent=e }
    }
    @ObservedObject private var tracker=RunTracker.shared
    var score:DailyScore.Result {
        var r=DailyScore.score(day:d,date:date,slots:store.db.slots,rules:.competition)
        r.points += LifeAreas.bonus(store.db.extras ?? [],on:date)   // pontos extras (fora da rotina)
        return r
    }
    @Namespace private var cards
    func tone(_ h:Habit)->Tone {
        switch h.role{
        case "Água","Leitura":return .blue
        case "Café","Comunicação":return .sand
        case "Trabalho","Sono":return .lilac
        case "Alimentação","Interação social":return .rose
        default:return .green
        }
    }
    func relatedSlot(_ h:Habit)->Slot? {
        let names=["Acordar":"Água e cama","Higiene":"Banho e higiene","Sono":"Dormir","Academia":"Atividade física","Leitura":"Leitura","Comunicação":"Comunicação","Trabalho":"Trabalho"]
        let today=store.db.slots.filter{$0.applies(date)}.sorted{$0.start<$1.start}
        if let own=today.first(where:{$0.title.caseInsensitiveCompare(h.role) == .orderedSame || $0.title.caseInsensitiveCompare(h.name) == .orderedSame}){return own}
        let title=names[h.role] ?? h.role
        if let mapped=today.first(where:{$0.title.caseInsensitiveCompare(title) == .orderedSame}){return mapped}
        let role=FoodSearch.normalize(h.role)
        let meals=Set((store.db.lifePlan?.meals ?? []).map{FoodSearch.normalize($0.title)})
        let mealWords=["cafe da manha","almoco","jantar","lanche"]
        let mealSlots=today.filter{slot in let t=FoodSearch.normalize(slot.title); return meals.contains(t) || mealWords.contains{word in t.contains(word)}}
        // Alimentação: a próxima refeição ainda não registrada (ou a primeira do dia).
        if role.contains("aliment") || role.contains("refei") {
            let done=d.count(h)
            return mealSlots.indices.contains(done) ? mealSlots[done] : mealSlots.last
        }
        // Água: começa ao acordar. Café: junto do café da manhã.
        if role.contains("agua") { return today.first{$0.title=="Água e cama"} ?? today.first }
        if role.hasPrefix("cafe") { return mealSlots.first{FoodSearch.normalize($0.title).contains("cafe")} ?? today.first{$0.title=="Água e cama"} }
        // Academia/treino: o bloco de treino da agenda, seja qual for o nome.
        if ["academia","treino","musculação"].contains(h.role.lowercased()) {
            return today.first{ let t=FoodSearch.normalize($0.title); return t.contains("academia") || t.contains("treino") || t.contains("musculacao") }
        }
        return nil
    }
    /// Horário previsto do n-ésimo registro (refeições: 1º registro = 1ª refeição da agenda, e assim por diante).
    func plannedSlot(_ h:Habit,index:Int)->Slot? {
        let role=FoodSearch.normalize(h.role)
        guard role.contains("aliment") || role.contains("refei") else { return relatedSlot(h) }
        let today=store.db.slots.filter{$0.applies(date)}.sorted{$0.start<$1.start}
        let meals=Set((store.db.lifePlan?.meals ?? []).map{FoodSearch.normalize($0.title)})
        let mealWords=["cafe da manha","almoco","jantar","lanche"]
        let mealSlots=today.filter{slot in let t=FoodSearch.normalize(slot.title); return meals.contains(t) || mealWords.contains{word in t.contains(word)}}
        return mealSlots.indices.contains(index) ? mealSlots[index] : nil
    }
    /// "Feito às 11:07 · previsto 12:00 (53 min antes)": a hora em que a pessoa fez de verdade.
    func doneText(_ h:Habit)->String? {
        let entries=d.entries.filter{$0.habit==h.id}.sorted{$0.time<$1.time}
        guard !h.limit, h.role != "Água", let last=entries.last else { return nil }
        let cal=Calendar.current
        let minute=cal.component(.hour,from:last.time)*60+cal.component(.minute,from:last.time)
        var text="Feito às "+String(format:"%02d:%02d",minute/60,minute%60)
        if let slot=plannedSlot(h,index:entries.count-1) {
            let diff=minute-slot.start
            text+=" · previsto "+slot.clock
            if abs(diff)>=5 { text+=" ("+Self.gap(abs(diff))+(diff<0 ? " antes)" : " depois)") }
        }
        return text
    }
    static func gap(_ m:Int)->String { m<60 ? "\(m) min" : (m%60==0 ? "\(m/60) h" : "\(m/60) h \(m%60) min") }
    /// Quanto o hábito vale no dia (regras da competição).
    func worth(_ h:Habit)->Int {
        let rules=ScoreRules.competition
        let total=max(rules.minPlanWeight,d.scored.reduce(0.0){$0+max(0,$1.weight)*DailyScore.categoryWeight($1)})
        guard total>0 else { return 0 }
        return Int((100*max(0,h.weight)*DailyScore.categoryWeight(h)/total).rounded())
    }
    /// Ordem do dia: pelo horário na agenda; sem horário no meio; Sono por último.
    func sortKey(_ h:Habit)->Int {
        if h.role == "Sono" { return 5000 }
        return relatedSlot(h)?.start ?? 2000
    }
    var d: Day {store.db.day(date)}
    var key: String {Database.key(date,.current)}
    func edit(_ action:(inout Day)->Void) {
        var next=d; action(&next)
        withAnimation(reduce ? nil : .spring(duration:0.32)){store.save{$0.days[key]=next}}
    }
    private var fraction:Double {d.possible>0 ? d.earned/d.possible : 0}
    private var header: some View {
        HStack(spacing:18){
            ProgressRing(fraction:Double(score.points)/100,done:score.points,total:100)
            VStack(alignment:.leading,spacing:4){
                Text(date,format:.dateTime.weekday(.wide).day().month(.wide)).font(.subheadline).foregroundStyle(muted)
                HStack(spacing:6){
                    Text("Progresso do dia").font(.headline).foregroundStyle(ink)
                    if score.possible>0 {
                        Text("\(score.points) pts").font(.caption.weight(.bold)).foregroundStyle(accentInk)
                            .padding(.horizontal,8).padding(.vertical,3).background(mint,in:Capsule())
                            .contentTransition(.numericText()).animation(.spring(duration:0.4),value:score.points)
                    }
                }
                Text(fraction.formatted(.percent.precision(.fractionLength(0)))).font(.system(.title,design:.rounded).weight(.bold)).foregroundStyle(ink).contentTransition(.numericText()).animation(reduce ? nil : .spring(duration:0.4),value:fraction)
            }
            Spacer(minLength:0)
        }.panel()
    }
    @ViewBuilder private func row(_ h:Habit,done:Bool)->some View {
        HStack(spacing:14){
            IconBadge(symbol:done ? "checkmark":h.symbol,tone:done ? .green:tone(h),size:42)
                .contentTransition(.symbolEffect(.replace))
            VStack(alignment:.leading,spacing:4){
                Button(h.name){history=h}.font(.headline).foregroundStyle(ink)
                HStack(spacing:6){
                    if let slot=relatedSlot(h){Text(slot.clock).monospacedDigit();Text("·")}
                    if let n=h.perWeek { Text("\(store.db.weekCount(h,on:date))/\(n) na semana").contentTransition(.numericText()) }
                    else { Text("\(d.count(h))/\(d.target(h)) \(h.unit)").contentTransition(.numericText()) }
                }.font(.subheadline).foregroundStyle(muted)
                if let t=doneText(h) { Label(t,systemImage:"clock.badge.checkmark").font(.caption.weight(.medium)).foregroundStyle(accentInk) }
                if !h.limit { Text("vale \(worth(h)) pts").font(.caption2.weight(.semibold)).foregroundStyle(accentInk.opacity(0.8)) }
                if h.role=="Água" || h.limit{
                    let records=d.entries.filter{$0.habit==h.id}
                    let volume=records.reduce(0){$0+($1.volumeML ?? (h.limit ? store.db.profile.coffee:store.db.profile.glass))}
                    Text(volume>=1000 ? String(format:"%.2f L",Double(volume)/1000):"\(volume) ml").font(.caption).foregroundStyle(muted)
                    if h.limit,records.contains(where:{($0.caffeineMG ?? 0)>0}){Text("≈ \(records.reduce(0){$0+($1.caffeineMG ?? 0)}) mg de cafeína").font(.caption).foregroundStyle(muted)}
                }
                if h.limit && d.count(h)>=h.goal {Text("Limite atingido").font(.caption.bold()).foregroundStyle(Tone.sand.ink)}
                if !h.limit && d.target(h)>1 {SegmentedProgress(count:d.count(h),target:d.target(h)).padding(.top,2)}
            }
            Spacer(minLength:4)
            Button {
                if done {history=h} else {
                    // Corrida: o "+" abre o rastreador (o hábito é marcado ao salvar a corrida).
                    if FoodSearch.normalize(h.role).contains("corr") && Calendar.current.isDateInToday(date) { running=true; return }
                    // Leitura em páginas: abre o registro (livro, páginas e resumo).
                    if FoodSearch.normalize(h.role).contains("leitura") && FoodSearch.normalize(h.unit).contains("pagina") { reading=h; return }
                    guard h.limit || DailyScore.canRegister(h,day:date,now:.now,slots:store.db.slots) else {
                        blocked=h; return
                    }
                    let time = Calendar.current.isDateInToday(date) ? Date.now : date
                    edit{$0.entries.append(Entry(habit:h.id,time:time,volumeML:h.limit ? store.db.profile.coffee:(h.role=="Água" ? store.db.profile.glass:nil),caffeineMG:h.limit ? store.db.profile.caffeine:nil,loggedAt:.now))}
                    if h.limit && d.count(h) == h.goal && Calendar.current.isDateInToday(date) {
                        NotificationPlanner.notifyNow("Limite de \(h.name.lowercased()) atingido","\(h.goal) \(h.unit) hoje.")
                    }
                }
            } label:{
                Image(systemName:done ? "checkmark":"plus").font(.system(size:15,weight:.bold))
                    .foregroundStyle(done ? accentInk : tone(h).ink)
                    .frame(width:36,height:36).background(done ? Color.white.opacity(0.7) : tone(h).fill,in:Circle())
                    .frame(width:44,height:44).contentShape(Circle())
            }.buttonStyle(PressScale()).accessibilityLabel(done ? "Consultar registros de \(h.name)" : "Adicionar \(h.name)")
        }.padding(.horizontal,14).padding(.vertical,12).cardSurface(done ? mint:.white,radius:22).sensoryFeedback(.success,trigger:done)
        .sensoryFeedback(.impact(weight:.light),trigger:d.count(h))
    }
    var body: some View {
        ScrollView {
            LazyVStack(alignment:.leading,spacing:12) {
                if Calendar.current.isDateInToday(date) {
                    if let notice=updates.config.notice, !notice.isEmpty { NoticeCard(text:notice) }
                }
                if Calendar.current.isDateInToday(date) && GroupService.shared.group != nil { RankingBoard() }
                if Calendar.current.isDateInToday(date) { SigningCard(); InvitesStrip() }
                if tracker.state != .idle {
                    Button{running=true}label:{
                        HStack(spacing:12){
                            IconBadge(symbol:"figure.run",tone:.sand,size:42)
                            VStack(alignment:.leading,spacing:2){Text("Corrida em andamento").font(.headline).foregroundStyle(ink);Text("Toque para voltar").font(.caption).foregroundStyle(muted)}
                            Spacer();Image(systemName:"chevron.right").foregroundStyle(muted)
                        }.panel(sand)
                    }.buttonStyle(PressScale())
                }
                header.padding(.bottom,6)
                if Calendar.current.isDateInToday(date) && !Store.uiTesting { CheckInCard() }
                if Calendar.current.isDateInToday(date) { FreeActivityCard() }
                if Calendar.current.isDateInToday(date) && HealthSync.enabled { HealthCard(compact:true).panel() }
                if Calendar.current.isDateInToday(date) && !CloudAccount.shared.signedIn && !Store.uiTesting { AccountNudge() }
                if Calendar.current.isDateInToday(date) && !CalendarSync.authorized && !calendarAsked { calendarCard }
                if router.pendingOnly {
                    HStack { Label("Só o que falta hoje",systemImage:"line.3.horizontal.decrease.circle.fill").font(.subheadline.weight(.semibold)).foregroundStyle(accentInk); Spacer()
                        Button("Ver tudo"){withAnimation{router.pendingOnly=false}}.font(.subheadline) }.panel(mint.opacity(0.5))
                }
                ForEach(router.pendingOnly ? [false] : [false,true],id:\.self) { done in
                    let items=d.plan.filter { store.db.visible($0,on:date) && (!$0.limit && d.count($0)>=d.target($0)) == done }
                        .enumerated().sorted { (sortKey($0.element),$0.offset) < (sortKey($1.element),$1.offset) }.map(\.element)
                    if done && !items.isEmpty {Text("Concluídos").font(.subheadline.weight(.semibold)).foregroundStyle(muted).padding(.top,10).padding(.leading,4)}
                    if !done {
                        // Compromissos sem hábito (barbeiro, médico…) entram na ordem do dia.
                        ForEach(events.filter{!eventDone($0) && $0.start < (items.first.map{sortKey($0)} ?? 9999)},id:\.id){e in eventRow(e)}
                    }
                    ForEach(Array(items.enumerated()),id:\.element.id) { index,h in
                        row(h,done:done)
                            .contextMenu{ Button("Tirar da rotina",systemImage:"trash",role:.destructive){ removing=h } }
                            .swipeToDelete{ removing=h }
                            .matchedGeometryEffect(id:h.id,in:cards)
                            .modifier(Stagger(index:d.plan.firstIndex{$0.id==h.id} ?? 0))
                            .transition(.opacity.combined(with:.scale(scale:0.97)))
                        if !done {
                            let next=index+1<items.count ? sortKey(items[index+1]) : 9999
                            let mine=sortKey(h)
                            ForEach(events.filter{!eventDone($0) && $0.start >= mine && $0.start < next},id:\.id){e in eventRow(e)}
                        }
                    }
                    if done { ForEach(events.filter{eventDone($0)},id:\.id){e in eventRow(e)} }
                }
                if Calendar.current.isDateInToday(date) { LifeAreasCard().padding(.top,8); NewsHighlights().padding(.top,8) }
                NavigationLink(destination:HabitManager()){HStack(spacing:14){IconBadge(symbol:"checklist",tone:.blue);VStack(alignment:.leading,spacing:2){Text("Meu plano completo").font(.headline).foregroundStyle(ink);Text("Tudo que está configurado, por frequência, e o que está desativado").font(.caption).foregroundStyle(muted)};Spacer();Image(systemName:"chevron.right").foregroundStyle(muted)}}.panel().padding(.top,8)
                Toggle(isOn:Binding(get:{d.reduced},set:{value in edit{$0.reduced=value}})){Label{Text("Modo reduzido")}icon:{IconBadge(symbol:"leaf.fill",tone:.green,size:32)}}.tint(accent).panel().padding(.top,8)
                if Calendar.current.isDateInToday(date),let next=store.db.slots.filter({$0.applies(date) && $0.start > Calendar.current.component(.hour,from:.now)*60+Calendar.current.component(.minute,from:.now)}).min(by:{$0.start<$1.start}){NavigationLink(destination:Agenda()){HStack(spacing:14){IconBadge(symbol:"clock.fill",tone:.lilac);VStack(alignment:.leading,spacing:2){Text("A seguir").font(.caption).foregroundStyle(muted);Text(next.title).font(.headline).foregroundStyle(ink)};Spacer();Text(next.clock).font(.subheadline.monospacedDigit()).foregroundStyle(muted)}}.panel()}
            }.padding().animation(reduce ? nil : .spring(duration:0.35),value:updates.pending)
        }.background(paper).navigationTitle("Hoje").runLauncher($running).sheet(item:$reading){ReadingLogSheet(habit:$0,date:date)}
        .confirmationDialog("Tirar \(removing?.name ?? "") da rotina?",isPresented:Binding(get:{removing != nil},set:{if !$0{removing=nil}}),titleVisibility:.visible){
            Button("Tirar da rotina",role:.destructive){ if let h=removing { withAnimation{ store.save{ PersonalMigration.remove([h.name],from:&$0) } } } }
        } message:{ Text("Sai de Hoje, da Agenda e do plano. O que você já registrou em outros dias continua no histórico.") }
        .confirmationDialog("Apagar \(removingEvent?.title ?? "")?",isPresented:Binding(get:{removingEvent != nil},set:{if !$0{removingEvent=nil}}),titleVisibility:.visible){
            if let e=removingEvent, let slot=store.db.slots.first(where:{$0.id.uuidString==e.id}) {
                if slot.onlyDate != nil {
                    Button("Apagar compromisso",role:.destructive){ withAnimation{ store.save{ $0.slots.removeAll{ $0.id==slot.id } } } }
                } else {
                    Button("Tirar da rotina (todos os dias)",role:.destructive){ withAnimation{ store.save{ PersonalMigration.remove([slot.title],from:&$0) } } }
                }
            }
        } message:{ Text("Sai de Hoje e da Agenda. Os dias que já passaram continuam no histórico.") }
        .sheet(isPresented:$reviewing){FeelingCheck(start:LifeAreas.felt(store.db))}
        .fullScreenCover(isPresented:$router.openCheckIn){AssistantView(checkIn:true)}
        .onChange(of:router.openReading){_,open in if open { router.openReading=false; reading=d.plan.first{FoodSearch.normalize($0.role).contains("leitura")} } }
        .onChange(of:router.openReview){_,open in if open { router.openReview=false; reviewing=true } }
        .toolbar { Button{AppRouter.shared.tab = .grupo}label:{Image(systemName:"trophy")}.accessibilityLabel("Grupo e ranking");InboxButton();NavigationLink(destination:Evolution()){Image(systemName:"chart.bar").accessibilityLabel("Evolução")};Button{calendarOpen=true}label:{Image(systemName:"calendar").accessibilityLabel("Escolher dia")};NavigationLink(destination:Settings()){Image(systemName:"gearshape").accessibilityLabel("Configurações")} }
        .alert("Fora do horário",isPresented:Binding(get:{blocked != nil},set:{if !$0 {blocked=nil}})){Button("Ok"){}} message:{
            Text(blocked.map{ h in h.strictTime==true ? "\(h.name) tem horário fixo e o prazo para marcar já passou. Esse ponto não conta hoje." : "O prazo para registrar este dia já passou." } ?? "")
        }
        .onChange(of:date){_,v in following=Calendar.current.isDateInToday(v)}
        .onReceive(NotificationCenter.default.publisher(for:UIApplication.didBecomeActiveNotification)){_ in if following {date = .now}}
        .onReceive(NotificationCenter.default.publisher(for:.NSCalendarDayChanged)){_ in if following {date = .now}}
        .sheet(isPresented:$calendarOpen){DatePicker("Dia",selection:$date,in:Calendar.current.startOfDay(for:store.db.first ?? .now)...Date.now,displayedComponents:.date).datePickerStyle(.graphical).padding().presentationDetents([.medium]).onChange(of:date){_,_ in calendarOpen=false}}
        .sheet(item:$history){ h in
            NavigationStack { List {
                if d.count(h)==0 {Text("Sem registros neste dia.")}
                ForEach(d.entries.filter{$0.habit==h.id}) { entry in
                    DatePicker("Registro",selection:Binding(get:{entry.time},set:{value in edit{day in if let i=day.entries.firstIndex(where:{$0.id==entry.id}){ day.entries[i].time=value }}}),displayedComponents:.hourAndMinute)
                        .swipeActions {Button("Desfazer",role:.destructive){edit{$0.entries.removeAll{$0.id==entry.id}}}}
                }
            }.navigationTitle(h.name).toolbar{Button("Fechar"){history=nil}} }
        }
    }
}

/// Leve redução de escala ao tocar, sem alterar cores.
struct PressScale: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) var reduce
    func makeBody(configuration:Configuration)->some View{
        configuration.label.scaleEffect(configuration.isPressed && !reduce ? 0.9:1).animation(reduce ? nil : .spring(duration:0.2),value:configuration.isPressed)
    }
}
