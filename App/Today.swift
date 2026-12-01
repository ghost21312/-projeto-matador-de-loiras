import SwiftUI
struct Today: View {
    @EnvironmentObject var store: Store
    @Environment(\.accessibilityReduceMotion) var reduce
    @State var date = Date()
    @State var history: Habit?
    @State var following = true
    @State private var calendarOpen=false
    func tint(_ h:Habit)->Color {
        switch h.role{case "Água","Leitura":return .blue;case "Café","Comunicação":return .orange;case "Academia","Trabalho":return .purple;default:return .teal}
    }
    func relatedSlot(_ h:Habit)->Slot? {
        let names=["Acordar":"Água e cama","Higiene":"Banho e higiene","Sono":"Dormir","Academia":"Atividade física","Leitura":"Leitura","Comunicação":"Comunicação","Trabalho":"Trabalho"]
        return store.db.slots.first{$0.title==names[h.role] && $0.applies(date)}
    }
    var d: Day {store.db.day(date)}
    var key: String {Database.key(date,.current)}
    func edit(_ action:(inout Day)->Void) {
        var next=d; action(&next)
        withAnimation(reduce ? nil : .spring(duration:0.32)){store.save{$0.days[key]=next}}
    }
    var body: some View {
        ScrollView {
            LazyVStack(alignment:.leading,spacing:10) {
                HStack{
                    VStack(alignment:.leading,spacing:4){
                        Text(date,format:.dateTime.weekday(.abbreviated).day().month(.abbreviated)).font(.headline)
                        Text((d.possible>0 ? d.earned/d.possible : 0).formatted(.percent.precision(.fractionLength(0)))+" do dia").foregroundStyle(.secondary)
                    }
                    Spacer()
                    ProgressRing(fraction:d.possible>0 ? d.earned/d.possible : 0,done:d.scored.filter{d.count($0)>=d.target($0)}.count,total:d.scored.count)
                }.panel().padding(.bottom,4)
                ForEach([false,true],id:\.self) { done in
                    let items=d.plan.filter { (!$0.limit && d.count($0)>=d.target($0)) == done }
                    if done && !items.isEmpty {Text("Concluídos").font(.headline)}
                    ForEach(items) { h in
                        HStack(spacing:14){
                            Image(systemName:done ? "checkmark.circle.fill":h.symbol).foregroundStyle(done ? Color.green:tint(h)).frame(width:36,height:44)
                            VStack(alignment:.leading){
                                Button(h.name){history=h}.font(.headline).foregroundStyle(.primary)
                                if let slot=relatedSlot(h){Text(slot.clock).font(.caption).foregroundStyle(.secondary)}
                                Text("\(d.count(h))/\(d.target(h)) \(h.unit)").font(.subheadline).foregroundStyle(.secondary).contentTransition(.numericText())
                                if h.role=="Água" || h.limit{
                                    let records=d.entries.filter{$0.habit==h.id}
                                    let volume=records.reduce(0){$0+($1.volumeML ?? (h.limit ? store.db.profile.coffee:store.db.profile.glass))}
                                    Text(volume>=1000 ? String(format:"%.2f L",Double(volume)/1000):"\(volume) ml").font(.caption)
                                    if h.limit,records.contains(where:{($0.caffeineMG ?? 0)>0}){Text("≈ \(records.reduce(0){$0+($1.caffeineMG ?? 0)}) mg de cafeína").font(.caption)}
                                }
                                if h.limit && d.count(h)>=h.goal {Text("Limite atingido").font(.caption.bold())}
                                if !h.limit && d.target(h)>1 {SegmentedProgress(count:d.count(h),target:d.target(h))}
                            }
                            Spacer()
                            Button {
                                if done {history=h} else {
                                    let time = Calendar.current.isDateInToday(date) ? Date.now : date
                                    edit{$0.entries.append(Entry(habit:h.id,time:time,volumeML:h.limit ? store.db.profile.coffee:(h.role=="Água" ? store.db.profile.glass:nil),caffeineMG:h.limit ? store.db.profile.caffeine:nil))}
                                }
                            } label:{Image(systemName:done ? "checkmark.circle.fill":"plus.circle.fill").font(.title2).symbolRenderingMode(.hierarchical).frame(width:44,height:44)}.accessibilityLabel(done ? "Consultar registros de \(h.name)" : "Adicionar \(h.name)")
                        }.padding(.horizontal,12).padding(.vertical,7).cardSurface(done ? mint:.white).sensoryFeedback(.success,trigger:done)
                    }
                }
                Toggle("Modo reduzido",isOn:Binding(get:{d.reduced},set:{value in edit{$0.reduced=value}})).panel()
                if Calendar.current.isDateInToday(date),let next=store.db.slots.filter({$0.applies(date) && $0.start > Calendar.current.component(.hour,from:.now)*60+Calendar.current.component(.minute,from:.now)}).min(by:{$0.start<$1.start}){NavigationLink(destination:Agenda()){LabeledContent("A seguir",value:next.clock+" · "+next.title)}.panel()}
            }.padding()
        }.background(paper).navigationTitle("Hoje")
        .toolbar { Button{calendarOpen=true}label:{Image(systemName:"calendar").accessibilityLabel("Escolher dia")};NavigationLink(destination:Settings()){Image(systemName:"gearshape").accessibilityLabel("Configurações")} }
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
