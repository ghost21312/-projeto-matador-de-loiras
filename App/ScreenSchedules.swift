import SwiftUI
import DeviceActivity
import ManagedSettings
import FamilyControls
struct ScreenSchedules:View{
    let options=["Horário de foco","Redes sociais","Jogos"]
    let ids=["mdl.schedule","mdl.social","mdl.games"]
    @State private var index=0
    @State private var selection=FamilyActivitySelection()
    @State private var picker=false
    @State private var start=9*60
    @State private var end=12*60
    @State private var limit=45
    @State private var status=""
    var key:String{ids[index]}
    var suite:UserDefaults?{SharedState.suite}
    var body:some View{
        VStack(alignment:.leading,spacing:12){
            Picker("Regra",selection:$index){ForEach(options.indices,id:\.self){i in Text(options[i]).tag(i)}}
            Button("Escolher apps desta regra"){picker=true}.familyActivityPicker(isPresented:$picker,selection:$selection)
            if index==0{
                time("Início",$start);time("Fim",$end)
            }else{Stepper("Limite: \(limit) min",value:$limit,in:5...720,step:5)}
            Button("Ativar regra"){activate()}.disabled(selection.applicationTokens.isEmpty && selection.categoryTokens.isEmpty && selection.webDomainTokens.isEmpty)
            Button("Desativar regra"){DeviceActivityCenter().stopMonitoring([.init(key)]);ManagedSettingsStore(named:.init(key)).clearAllSettings();status="Regra desativada."}
            if !status.isEmpty{Text(status).font(.footnote)}
        }.onAppear{load()}.onChange(of:index){_,_ in load()}
    }
    func time(_ title:String,_ minutes:Binding<Int>)->some View{
        DatePicker(title,selection:Binding(get:{Calendar.current.date(bySettingHour:minutes.wrappedValue/60,minute:minutes.wrappedValue%60,second:0,of:.now) ?? .now},set:{minutes.wrappedValue=Calendar.current.component(.hour,from:$0)*60+Calendar.current.component(.minute,from:$0)}),displayedComponents:.hourAndMinute)
    }
    func load(){
        selection=suite?.data(forKey:key).flatMap{try? PropertyListDecoder().decode(FamilyActivitySelection.self,from:$0)} ?? FamilyActivitySelection()
        start=suite?.object(forKey:key+".start") as? Int ?? 540;end=suite?.object(forKey:key+".end") as? Int ?? 720;limit=suite?.object(forKey:key+".limit") as? Int ?? 45
        status=DeviceActivityCenter().activities.contains(.init(key)) ? "Regra ativa.":""
    }
    func activate(){
        let a=index==0 ? start:0,b=index==0 ? end:1439
        guard (b-a+1440)%1440>=15 else{status="Escolha um intervalo de pelo menos 15 minutos.";return}
        do{
            let data=try PropertyListEncoder().encode(selection)
            let schedule=DeviceActivitySchedule(intervalStart:.init(hour:a/60,minute:a%60),intervalEnd:.init(hour:b/60,minute:b%60),repeats:true)
            let events:[DeviceActivityEvent.Name:DeviceActivityEvent]=index==0 ? [:]:[.init("limit"):.init(applications:selection.applicationTokens,categories:selection.categoryTokens,webDomains:selection.webDomainTokens,threshold:.init(minute:limit))]
            guard let suite,FileManager.default.containerURL(forSecurityApplicationGroupIdentifier:SharedState.group) != nil else{status="A assinatura precisa incluir o grupo compartilhado do MDL.";return}
            let old=suite.data(forKey:key)
            suite.set(data,forKey:key)
            do{try DeviceActivityCenter().startMonitoring(.init(key),during:schedule,events:events)}catch{suite.set(old,forKey:key);throw error}
            suite.set(a,forKey:key+".start");suite.set(b,forKey:key+".end");suite.set(limit,forKey:key+".limit");status="Regra ativa."
        }catch{status=error.localizedDescription}
    }
}
