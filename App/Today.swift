import SwiftUI
struct Today: View {
    @EnvironmentObject var store: Store
    @Environment(\.accessibilityReduceMotion) var reduce
    @State var date = Date()
    @State var history: Habit?
    @State var following = true
    var d: Day {store.db.day(date)}
    var key: String {Database.key(date,.current)}
    func edit(_ action:(inout Day)->Void) {
        var next=d; action(&next)
        withAnimation(reduce ? nil : .spring(duration:0.32)){store.save{$0.days[key]=next}}
    }
    var body: some View {
        ScrollView {
            LazyVStack(alignment:.leading,spacing:14) {
                DatePicker("Dia",selection:$date,in:Calendar.current.startOfDay(for:store.db.first ?? .now)...Date.now,displayedComponents:.date)
                VStack(alignment:.leading,spacing:10) {
                    HStack {
                        VStack(alignment:.leading){Text("Progresso diário").font(.headline); Text(date,format:.dateTime.weekday(.abbreviated).day().month()).font(.subheadline)}
                        Spacer()
                        ProgressRing(fraction:d.possible>0 ? d.earned/d.possible : 0,done:d.scored.filter{d.count($0)>=d.target($0)}.count,total:d.scored.count)
                    }
                    Text((d.possible>0 ? d.earned/d.possible : 0).formatted(.percent.precision(.fractionLength(0)))).font(.system(.largeTitle,design:.rounded).bold()).contentTransition(.numericText())
                    ProgressView(value:d.possible>0 ? d.earned/d.possible : 0)
                    Text("\(d.scored.filter{d.count($0)>=d.target($0)}.count) de \(d.scored.count) hábitos concluídos")
                    if Calendar.current.isDateInToday(date), let next=store.db.slots.filter({$0.days.contains(Calendar.current.component(.weekday,from:date)) && $0.start > Calendar.current.component(.hour,from:.now)*60+Calendar.current.component(.minute,from:.now)}).min(by:{$0.start<$1.start}) {Text("A seguir · \(next.clock)  \(next.title)").font(.subheadline)}
                }.panel(lilac)
                Toggle("Modo reduzido",isOn:Binding(get:{d.reduced},set:{value in edit{$0.reduced=value}})).panel()
                ForEach([false,true],id:\.self) { done in
                    let items=d.plan.filter { (!$0.limit && d.count($0)>=d.target($0)) == done }
                    if !items.isEmpty {Text(done ? "Concluídos" : "Registros").font(.title3.bold())}
                    ForEach(items) { h in
                        HStack(spacing:14){
                            Image(systemName:h.symbol).frame(width:36,height:44)
                            VStack(alignment:.leading){
                                Button(h.name){history=h}.font(.headline)
                                Text("\(d.count(h))/\(d.target(h)) \(h.unit)").contentTransition(.numericText())
                                if h.name=="Água"{Text("\(d.count(h)*store.db.profile.glass) ml")}
                                if h.limit && d.count(h)>=h.goal {Text("Limite atingido").font(.caption.bold())}
                                if !h.limit {ProgressView(value:min(1,Double(d.count(h))/Double(d.target(h))))}
                            }
                            Spacer()
                            Button {
                                if done {history=h} else {
                                    let time = Calendar.current.isDateInToday(date) ? Date.now : date
                                    edit{$0.entries.append(Entry(habit:h.id,time:time))}
                                }
                            } label:{Image(systemName:done ? "checkmark.circle.fill":"plus.circle.fill").font(.title).frame(width:44,height:44)}.accessibilityLabel(done ? "Consultar registros de \(h.name)" : "Adicionar \(h.name)")
                        }.panel(done ? mint : .white).sensoryFeedback(.success,trigger:done)
                    }
                }
            }.padding()
        }.background(paper).navigationTitle("Hoje")
        .toolbar { NavigationLink(destination:Settings()){Image(systemName:"gearshape").accessibilityLabel("Configurações")} }
        .onChange(of:date){_,v in following=Calendar.current.isDateInToday(v)}
        .onReceive(NotificationCenter.default.publisher(for:UIApplication.didBecomeActiveNotification)){_ in if following {date = .now}}
        .onReceive(NotificationCenter.default.publisher(for:.NSCalendarDayChanged)){_ in if following {date = .now}}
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
