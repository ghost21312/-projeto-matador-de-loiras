import SwiftUI
import UserNotifications
struct CareView:View {
    @EnvironmentObject var store:Store
    @State var busy=false
    var care:Care {store.db.care}
    var next:Date {care.next(store.db.first ?? .now)}
    var trim:Bool {care.visits.last?.trim == false}
    var name:String {trim ? "Manutenção do pezinho" : "Corte completo"}
    func update(_ change:(inout Care)->Void){
        store.save{change(&$0.care)}
        guard store.issue==nil else{return}
        let center=UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers:["mdl.hair"])
        guard care.remind,let time=Calendar.current.date(byAdding:.day,value:-1,to:next),time>Date.now else{return}
        let content=UNMutableNotificationContent();content.title=name+" em 24 horas.";content.sound = .default
        let trigger=UNCalendarNotificationTrigger(dateMatching:Calendar.current.dateComponents([.year,.month,.day,.hour,.minute],from:time),repeats:false)
        Task{do{try await center.add(UNNotificationRequest(identifier:"mdl.hair",content:content,trigger:trigger))}catch{store.issue=error.localizedDescription}}
    }
    var body:some View{
        List{
            NavigationLink("Fotos, peso e medidas"){BodyHistory()}
            Section("Cabelo"){
                VStack(alignment:.leading){Text(name).font(.title2.bold());Text(next,style:.date); Text(next,style:.relative)}.panel(mint)
                Button("Registrar realização hoje"){let kind=trim;update{$0.visits.append(Care.Visit(date:.now,trim:kind))}}.disabled(care.visits.last.map{Calendar.current.isDateInToday($0.date)} ?? false)
                Stepper("Até o pezinho: \(care.toTrim) dias",value:Binding(get:{care.toTrim},set:{v in update{$0.toTrim=v}}),in:1...90)
                Stepper("Do pezinho ao corte: \(care.toCut) dias",value:Binding(get:{care.toCut},set:{v in update{$0.toCut=v}}),in:1...90)
                Toggle("Avisar 24 h antes",isOn:Binding(get:{care.remind},set:{on in
                    if !on{update{$0.remind=false};return}
                    Task{@MainActor in busy=true;defer{busy=false};do{
                        if try await UNUserNotificationCenter.current().requestAuthorization(options:[.sound,.alert]){update{$0.remind=true}}else{store.issue="Notificações desativadas nos Ajustes."}
                    }catch{store.issue=error.localizedDescription}}
                })).disabled(busy)
            }
            Section("Histórico"){ForEach(care.visits.reversed()){v in LabeledContent(v.trim ? "Pezinho":"Corte completo"){Text(v.date,style:.date)}}}
        }.navigationTitle("Aparência")
    }
}
