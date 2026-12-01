import SwiftUI
#if canImport(AlarmKit)
import AlarmKit
@available(iOS 26.0,*)
private struct MDLAlarmMetadata:AlarmMetadata {}
@available(iOS 26.0,*)
struct Alarms:View{
    @EnvironmentObject var store:Store
    @State private var date=Date.now.addingTimeInterval(1800)
    @State private var title="Acordar"
    @State private var issue=""
    @State private var working=false
    var body:some View{
        Form{
            TextField("Atividade",text:$title)
            DatePicker("Alarme",selection:$date,in:Date.now...)
            Button("Agendar alarme"){Task{await schedule()}}.disabled(working || title.isEmpty)
            if !issue.isEmpty{Text(issue)}
            Section("Agendados"){ForEach((store.db.alarms ?? []).filter{$0.time>Date.now}){row in
                VStack(alignment:.leading){Text(row.title);Text(row.time,format:.dateTime.day().month().hour().minute())}.swipeActions{Button("Cancelar",role:.destructive){do{try AlarmManager.shared.cancel(id:row.id);store.save{$0.alarms?.removeAll{$0.id==row.id}}}catch{issue=error.localizedDescription}}}
            }}
        }.navigationTitle("Alarmes")
    }
    @MainActor func schedule() async{
        working=true;defer{working=false}
        do{
            guard try await AlarmManager.shared.requestAuthorization() == .authorized else{issue="Permita alarmes nos Ajustes.";return}
            let alert=AlarmPresentation.Alert(title:LocalizedStringResource(stringLiteral:title),stopButton:.init(text:"Parar",textColor:.white,systemImageName:"stop.fill"))
            let attributes=AlarmAttributes(presentation:AlarmPresentation(alert:alert),metadata:MDLAlarmMetadata(),tintColor:.green)
            let record=AlarmRecord(title:title,time:date)
            _=try await AlarmManager.shared.schedule(id:record.id,configuration:.alarm(schedule:.fixed(date),attributes:attributes))
            store.save{db in var rows=db.alarms ?? [];rows.append(record);db.alarms=rows}
            if store.issue != nil{try AlarmManager.shared.cancel(id:record.id)}else{issue="Alarme agendado."}
        }catch{issue=error.localizedDescription}
    }
}
#endif
