import SwiftUI
import UserNotifications
struct Agenda: View {
    @EnvironmentObject var store:Store
    @State var date=Date()
    @State var editing:Slot?
    @State private var exporting:Slot?
    @State private var exportDay=Date()
    var weekday:Int { Calendar.current.component(.weekday,from:date) }
    @State private var mode="Dia"
    @State private var syncing=false
    @State private var syncMessage:String?
    private var week:[Date] {
        let cal=Calendar.current
        let offset=(weekday+5)%7
        return (0..<7).compactMap{cal.date(byAdding:.day,value:$0-offset,to:date)}
    }
    var body:some View{
        List{
            AssistantButton(title:"Adicionar ou mudar algo na rotina").listRowBackground(Color.clear).listRowInsets(EdgeInsets(top:4,leading:0,bottom:4,trailing:0))
            Picker("Período",selection:$mode){ForEach(["Dia","Semana","Mês"],id:\.self){Text($0)}}.pickerStyle(.segmented).listRowBackground(Color.clear)
            if mode=="Mês" {DatePicker("Data",selection:$date,displayedComponents:.date).datePickerStyle(.graphical)}
            else {
                HStack(spacing:3){
                    ForEach(week,id:\.self){day in
                        Button{date=day}label:{VStack{Text(day,format:.dateTime.weekday(.narrow));Text(day,format:.dateTime.day()).bold()}.font(.subheadline).frame(maxWidth:.infinity).padding(.vertical,8).background(Calendar.current.isDate(day,inSameDayAs:date) ? mint:Color.clear,in:RoundedRectangle(cornerRadius:12))}.buttonStyle(.plain)
                    }
                }
                HStack{Button("Anterior"){move(-7)};Spacer();Text(date,format:.dateTime.month(.wide).year());Spacer();Button("Próxima"){move(7)}}.font(.caption).buttonStyle(.borderless)
            }
            ForEach(mode=="Semana" ? week:[date],id:\.self){day in
                Section(day.formatted(.dateTime.weekday(.wide).day().month())){
                    if Calendar.current.isDate(store.db.care.next(store.db.first ?? .now),inSameDayAs:day){NavigationLink("Manutenção do cabelo"){CareView()}}
                    ForEach(store.db.slots.filter{$0.applies(day)}.sorted{$0.start<$1.start}){slot in
                        Button{date=day;editing=slot}label:{
                            HStack(spacing:12){Text(slot.clock).font(.subheadline.monospacedDigit());HStack{Image(systemName:style(slot.title).0);Text(slot.title).font(.subheadline.weight(.medium));Spacer();Text("\(slot.duration)′").font(.caption)}.padding(12).cardSurface(style(slot.title).1,radius:16)}
                        }.foregroundStyle(.primary).listRowSeparator(.hidden).listRowBackground(Color.clear)
                        .contextMenu{Button("Adicionar ao Calendário Apple"){exportDay=day;exporting=slot}}
                        .swipeActions{Button("Excluir",role:.destructive){store.save{$0.slots.removeAll{$0.id==slot.id}};if store.issue==nil{Reminders.cancel(slot)}}}
                    }
                    ForEach(CalendarSync.events(on:day),id:\.calendarItemIdentifier){event in
                        HStack(spacing:12){
                            Text(event.isAllDay ? "Dia" : event.startDate.formatted(date:.omitted,time:.shortened)).font(.subheadline.monospacedDigit()).foregroundStyle(muted)
                            HStack{Image(systemName:"calendar");Text(event.title ?? "Evento").font(.subheadline.weight(.medium));Spacer();Text(event.calendar.title).font(.caption).foregroundStyle(muted)}
                                .padding(12).cardSurface(Color(cgColor:event.calendar.cgColor).opacity(0.12),radius:16)
                        }.listRowSeparator(.hidden).listRowBackground(Color.clear)
                    }
                }
            }
        }.listStyle(.plain).scrollContentBackground(.hidden).background(paper).navigationTitle("Agenda").toolbar{
            Menu{
                Button{Task{await syncCalendar()}}label:{Label("Enviar rotina ao Calendário",systemImage:"calendar.badge.plus")}
                Button{Task{_ = await CalendarSync.requestAccess();date=date}}label:{Label("Mostrar compromissos do iPhone",systemImage:"calendar")}
            }label:{Image(systemName:syncing ? "arrow.triangle.2.circlepath":"calendar.badge.clock").symbolEffect(.pulse,isActive:syncing)}.accessibilityLabel("Calendário do iPhone")
            Button{editing=Slot(title:"",start:540,duration:30,days:[weekday])}label:{Image(systemName:"plus").accessibilityLabel("Nova atividade")}
        }
        .alert("Calendário",isPresented:Binding(get:{syncMessage != nil},set:{if !$0 {syncMessage=nil}})){Button("Ok"){}} message:{Text(syncMessage ?? "")}.sheet(item:$editing){SlotEditor(slot:$0,date:date)}.sheet(item:$exporting){CalendarExport(slot:$0,date:exportDay)}
    }
    @MainActor private func syncCalendar() async {
        syncing=true;defer{syncing=false}
        do{let n=try await CalendarSync.sync(store.db);syncMessage="\(n) atividades no calendário Medellin do app Calendário. Ao mudar a rotina, envie de novo."}
        catch{syncMessage=error.localizedDescription}
    }
    private func move(_ delta:Int){date=Calendar.current.date(byAdding:.day,value:delta,to:date) ?? date}
    private func style(_ name:String)->(String,Color){
        switch name {
        case "Trabalho","Prospecção e follow-ups","Estudo":return ("laptopcomputer",lilac)
        case "Almoço","Jantar","Café da manhã e planejamento","Café da manhã","Almoço em família","Banho e lanche":return ("fork.knife",rose)
        case "Leitura":return ("book",sky)
        case "Comunicação":return ("message",sand)
        case "Dormir":return ("moon",lilac)
        case "Lazer","Amigos e lazer":return ("gamecontroller",lilac)
        case "Descanso","Tempo pessoal":return ("sofa",sky)
        case "Atividade externa":return ("figure.walk",mint)
        case "Atividade física":return ("dumbbell",mint)
        default:return ("sun.max",mint)
        }
    }
}
enum Reminders {
    static func cancel(_ slot:Slot){UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers:[slot.id.uuidString]+(1...7).map{"\(slot.id)-\($0)"})}
    /// Pede permissão; o agendamento em si é feito pelo NotificationPlanner após salvar.
    static func schedule(_ s:Slot) async throws {
        let center=UNUserNotificationCenter.current()
        guard try await center.requestAuthorization(options:[.alert,.sound,.badge]) else {throw NSError(domain:"Agenda",code:1,userInfo:[NSLocalizedDescriptionKey:"Permita notificações nos Ajustes do iPhone."])}
    }
}
struct SlotEditor:View {
    @EnvironmentObject var store:Store
    @Environment(\.dismiss) var dismiss
    @State var slot:Slot
    var date:Date
    @State var message=""
    @State var busy=false
    var body:some View {
        NavigationStack {Form {
            TextField("Atividade",text:$slot.title)
            DatePicker("Início",selection:Binding(get:{Calendar.current.date(bySettingHour:slot.start/60,minute:slot.start%60,second:0,of:.now) ?? .now},set:{slot.start=Calendar.current.component(.hour,from:$0)*60+Calendar.current.component(.minute,from:$0)}),displayedComponents:.hourAndMinute)
            Stepper("\(slot.duration) minutos",value:$slot.duration,in:5...720,step:5)
            Toggle("Data específica",isOn:Binding(get:{slot.onlyDate != nil},set:{slot.onlyDate=$0 ? date:nil}))
            if slot.onlyDate != nil{DatePicker("Data",selection:Binding(get:{slot.onlyDate ?? date},set:{slot.onlyDate=$0}),displayedComponents:.date)}else{
            ForEach(1...7,id:\.self){day in Toggle(["Domingo","Segunda","Terça","Quarta","Quinta","Sexta","Sábado"][day-1],isOn:Binding(get:{slot.days.contains(day)},set:{if $0 {slot.days.append(day)} else {slot.days.removeAll{$0==day}}}))}
            }
            Toggle("Lembrar atividade",isOn:$slot.remind)
            if #available(iOS 26.0,*){Toggle("Tocar como alarme",isOn:Binding(get:{slot.alarm ?? false},set:{slot.alarm=$0}))}
            if slot.remind{Stepper("Antecedência: \(slot.leadMinutes ?? 0) min",value:Binding(get:{slot.leadMinutes ?? 0},set:{slot.leadMinutes=$0}),in:0...180,step:5)}
            if !message.isEmpty {Text(message)}
            Button("Salvar"){
                guard slot.start+slot.duration<=1440,!store.db.slots.contains(where:slot.overlaps) else {message="Confira a duração e os conflitos de horário.";return}
                Task { @MainActor in
                    busy=true; defer{busy=false}
                    do {
                        if slot.remind {try await Reminders.schedule(slot)}
                        store.save { db in db.slots.removeAll{$0.id==slot.id};db.slots.append(slot) }
                        guard store.issue==nil else{return}
                        #if canImport(AlarmKit)
                        if #available(iOS 26.0,*){let db=store.db;Task{try? await WakeAlarm.sync(db)}}
                        #endif
                        let unused=(1...7).filter{ !slot.remind || slot.onlyDate != nil || !slot.days.contains($0) }
                        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers:((slot.onlyDate==nil || !slot.remind) ? [slot.id.uuidString]:[])+unused.map{"\(slot.id)-\($0)"})
                        dismiss()
                    } catch {message=error.localizedDescription}
                }
            }.disabled(busy || (slot.onlyDate == nil && slot.days.isEmpty) || slot.title.trimmingCharacters(in:.whitespaces).isEmpty)
        }.navigationTitle("Atividade")}
    }
}
