import SwiftUI
import DeviceActivity
import ManagedSettings
import FamilyControls

struct TemporaryRelease:View{
    var selection:FamilyActivitySelection
    @State private var minutes=15
    @State private var status=""
    var body:some View{
        Stepper("Liberação: \(minutes) min",value:$minutes,in:15...120,step:5)
        Button("Pausar bloqueio manual"){release()}
        if !status.isEmpty{Text(status).font(.caption)}
    }
    func release(){
        guard let suite=SharedState.suite,FileManager.default.containerURL(forSecurityApplicationGroupIdentifier:SharedState.group) != nil else{status="Confira o grupo compartilhado na assinatura.";return}
        do{
            let cal=Calendar.current,now=Date.now
            let end=now.addingTimeInterval(Double(minutes)*60)
            let start=cal.dateComponents([.year,.month,.day,.hour,.minute],from:now)
            let finish=cal.dateComponents([.year,.month,.day,.hour,.minute],from:end)
            suite.set(try PropertyListEncoder().encode(selection),forKey:"mdl.manual")
            try DeviceActivityCenter().startMonitoring(.init("mdl.pause"),during:.init(intervalStart:start,intervalEnd:finish,repeats:false))
            let shield=ManagedSettingsStore(named:.init("mdl.manual"))
            shield.shield.applications=nil;shield.shield.applicationCategories=nil;shield.shield.webDomains=nil
            status="Bloqueio manual pausado até "+end.formatted(date:.omitted,time:.shortened)+"."
        }catch{status=error.localizedDescription}
    }
}
