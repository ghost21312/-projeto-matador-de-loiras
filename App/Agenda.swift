import SwiftUI
import UserNotifications
struct Agenda: View {
    @EnvironmentObject var store:Store
    @State var date=Date()
    @State var editing:Slot?
    var weekday:Int { Calendar.current.component(.weekday,from:date) }
    var body: some View {
        List {
            DatePicker("Data",selection:$date,displayedComponents:.date).datePickerStyle(.graphical)
            if Calendar.current.isDate(store.db.care.next(store.db.first ?? .now),inSameDayAs:date){ NavigationLink("Manutenção do cabelo"){CareView()} }
            ForEach(store.db.slots.filter{$0.days.contains(weekday)}.sorted{$0.start<$1.start}) { s in
                Button {editing=s} label:{HStack {Text(s.clock).monospacedDigit(); VStack(alignment:.leading){Text(s.title).bold(); Text("\(s.duration) min").font(.caption)}}}
                .swipeActions{Button("Excluir",role:.destructive){store.save{$0.slots.removeAll{$0.id==s.id}}; if store.issue==nil {Reminders.cancel(s)}}}
            }
        }.navigationTitle("Agenda").toolbar{Button {editing=Slot(title:"",start:540,duration:30,days:[weekday])} label:{Image(systemName:"plus").accessibilityLabel("Nova atividade")}}
        .sheet(item:$editing){SlotEditor(slot:$0)}
    }
}
enum Reminders {
    static func cancel(_ slot:Slot){UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers:(1...7).map{"\(slot.id)-\($0)"})}
    static func schedule(_ s:Slot) async throws {
        let center=UNUserNotificationCenter.current()
        guard try await center.requestAuthorization(options:[.alert,.sound]) else {throw NSError(domain:"Agenda",code:1,userInfo:[NSLocalizedDescriptionKey:"Permita notificações nos Ajustes do iPhone."])}
        for d in s.days {
            let content=UNMutableNotificationContent();content.title=s.title;content.sound = .default
            let trigger=UNCalendarNotificationTrigger(dateMatching:DateComponents(hour:s.start/60,minute:s.start%60,weekday:d),repeats:true)
            try await center.add(UNNotificationRequest(identifier:"\(s.id)-\(d)",content:content,trigger:trigger))
        }
    }
}
struct SlotEditor:View {
    @EnvironmentObject var store:Store
    @Environment(\.dismiss) var dismiss
    @State var slot:Slot
    @State var message=""
    @State var busy=false
    var body:some View {
        NavigationStack {Form {
            TextField("Atividade",text:$slot.title)
            DatePicker("Início",selection:Binding(get:{Calendar.current.date(bySettingHour:slot.start/60,minute:slot.start%60,second:0,of:.now) ?? .now},set:{slot.start=Calendar.current.component(.hour,from:$0)*60+Calendar.current.component(.minute,from:$0)}),displayedComponents:.hourAndMinute)
            Stepper("\(slot.duration) minutos",value:$slot.duration,in:5...720,step:5)
            ForEach(1...7,id:\.self){day in Toggle(["Domingo","Segunda","Terça","Quarta","Quinta","Sexta","Sábado"][day-1],isOn:Binding(get:{slot.days.contains(day)},set:{if $0 {slot.days.append(day)} else {slot.days.removeAll{$0==day}}}))}
            Toggle("Lembrar no horário",isOn:$slot.remind)
            if !message.isEmpty {Text(message)}
            Button("Salvar"){
                guard slot.start+slot.duration<=1440,!store.db.slots.contains(where:slot.overlaps) else {message="Confira a duração e os conflitos de horário.";return}
                Task { @MainActor in
                    busy=true; defer{busy=false}
                    do {
                        if slot.remind {try await Reminders.schedule(slot)}
                        store.save { db in db.slots.removeAll{$0.id==slot.id};db.slots.append(slot) }
                        guard store.issue==nil else{return}
                        let unused=(1...7).filter{ !slot.remind || !slot.days.contains($0) }
                        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers:unused.map{"\(slot.id)-\($0)"})
                        dismiss()
                    } catch {message=error.localizedDescription}
                }
            }.disabled(busy || slot.days.isEmpty || slot.title.trimmingCharacters(in:.whitespaces).isEmpty)
        }.navigationTitle("Atividade")}
    }
}
