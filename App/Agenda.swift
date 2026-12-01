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
    private var week:[Date] {
        let cal=Calendar.current
        let offset=(weekday+5)%7
        return (0..<7).compactMap{cal.date(byAdding:.day,value:$0-offset,to:date)}
    }
    var body:some View{
        List{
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
                }
            }
        }.listStyle(.plain).scrollContentBackground(.hidden).background(paper).navigationTitle("Agenda").toolbar{Button{editing=Slot(title:"",start:540,duration:30,days:[weekday])}label:{Image(systemName:"plus").accessibilityLabel("Nova atividade")}}.sheet(item:$editing){SlotEditor(slot:$0,date:date)}.sheet(item:$exporting){CalendarExport(slot:$0,date:exportDay)}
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
    static func schedule(_ s:Slot) async throws {
        let center=UNUserNotificationCenter.current()
        guard try await center.requestAuthorization(options:[.alert,.sound]) else {throw NSError(domain:"Agenda",code:1,userInfo:[NSLocalizedDescriptionKey:"Permita notificações nos Ajustes do iPhone."])}
        if let day=s.onlyDate{
            guard let start=Calendar.current.date(bySettingHour:s.start/60,minute:s.start%60,second:0,of:day),start.addingTimeInterval(-Double(s.leadMinutes ?? 0)*60)>Date.now else{throw NSError(domain:"Agenda",code:2,userInfo:[NSLocalizedDescriptionKey:"Escolha um lembrete no futuro."])}
            let when=start.addingTimeInterval(-Double(s.leadMinutes ?? 0)*60)
            let content=UNMutableNotificationContent();content.title=s.title;content.sound = .default
            try await center.add(.init(identifier:s.id.uuidString,content:content,trigger:UNCalendarNotificationTrigger(dateMatching:Calendar.current.dateComponents([.year,.month,.day,.hour,.minute],from:when),repeats:false)))
            return
        }
        let raw=s.start-(s.leadMinutes ?? 0),minute=(raw+1440)%1440
        for d in s.days {
            let content=UNMutableNotificationContent();content.title=s.title;content.sound = .default
            let trigger=UNCalendarNotificationTrigger(dateMatching:DateComponents(hour:minute/60,minute:minute%60,weekday:raw<0 ? (d+5)%7+1:d),repeats:true)
            try await center.add(UNNotificationRequest(identifier:"\(s.id)-\(d)",content:content,trigger:trigger))
        }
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
                        let unused=(1...7).filter{ !slot.remind || slot.onlyDate != nil || !slot.days.contains($0) }
                        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers:((slot.onlyDate==nil || !slot.remind) ? [slot.id.uuidString]:[])+unused.map{"\(slot.id)-\($0)"})
                        dismiss()
                    } catch {message=error.localizedDescription}
                }
            }.disabled(busy || (slot.onlyDate == nil && slot.days.isEmpty) || slot.title.trimmingCharacters(in:.whitespaces).isEmpty)
        }.navigationTitle("Atividade")}
    }
}
