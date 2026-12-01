import SwiftUI
import UserNotifications
struct HabitReminders:View{
    @State private var hour=9
    @State private var minute=0
    @State private var type="Água"
    @State private var weekdays=Set(1...7)
    @State private var issue=""
    let types=["Água","Leitura","Café","Sono","Avaliação semanal"]
    var body:some View{
        Form{
            Picker("Lembrete",selection:$type){ForEach(types,id:\.self){Text($0)}}
            DatePicker("Horário",selection:Binding(get:{Calendar.current.date(bySettingHour:hour,minute:minute,second:0,of:.now) ?? .now},set:{hour=Calendar.current.component(.hour,from:$0);minute=Calendar.current.component(.minute,from:$0)}),displayedComponents:.hourAndMinute)
            ForEach(1...7,id:\.self){day in Toggle(["Domingo","Segunda","Terça","Quarta","Quinta","Sexta","Sábado"][day-1],isOn:Binding(get:{weekdays.contains(day)},set:{on in if on{weekdays.insert(day)}else{weekdays.remove(day)}}))}
            Button("Ativar lembrete"){Task{await schedule()}}.disabled(weekdays.isEmpty)
            Button("Desativar lembrete"){let ids=(1...7).map{id($0)};UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers:ids);issue="Lembrete desativado."}
            if !issue.isEmpty{Text(issue)}
        }.navigationTitle("Lembretes").task(id:type){await load()}
    }
    func id(_ day:Int)->String{"habit."+type+".\(day)"}
    @MainActor func load() async{
        let selected=type,all=await UNUserNotificationCenter.current().pendingNotificationRequests()
        guard type==selected else{return}
        let times=all.filter{$0.identifier.hasPrefix("habit."+type+".")}.compactMap{($0.trigger as? UNCalendarNotificationTrigger)?.dateComponents}
        weekdays=times.isEmpty ? (type=="Avaliação semanal" ? [1]:Set(1...7)):Set(times.compactMap(\.weekday));hour=times.first?.hour ?? (type=="Sono" ? 23:9);minute=times.first?.minute ?? 0;issue=times.isEmpty ? "Desativado":"Ativo"
    }
    @MainActor func schedule() async{
        let center=UNUserNotificationCenter.current(),selected=type,days=weekdays,h=hour,m=minute
        do{
            guard try await center.requestAuthorization(options:[.alert,.sound]) else{issue="Permita notificações nos Ajustes.";return}
            let content=UNMutableNotificationContent();content.title=["Café":"Confira o horário do último café.","Avaliação semanal":"Avaliação semanal disponível.","Sono":"Horário de dormir.","Água":"Registrar água.","Leitura":"Horário de leitura."][selected] ?? selected;content.sound = .default
            for d in days{try await center.add(.init(identifier:"habit."+selected+".\(d)",content:content,trigger:UNCalendarNotificationTrigger(dateMatching:.init(hour:h,minute:m,weekday:d),repeats:true)))}
            center.removePendingNotificationRequests(withIdentifiers:(1...7).filter{!days.contains($0)}.map{"habit."+selected+".\($0)"})
            issue="Lembrete agendado."
        }catch{issue=error.localizedDescription}
    }
}
