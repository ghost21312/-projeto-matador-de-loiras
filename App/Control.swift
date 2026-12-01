import SwiftUI
import DeviceActivity
import FamilyControls
import ManagedSettings

struct Control: View {
    @EnvironmentObject var store:Store
    @State var section="Foco"
    @State var duration=25
    var body:some View {
        ScrollView { VStack(alignment:.leading,spacing:16) {
            Picker("Controle",selection:$section){ForEach(["Foco","Apps","Privado"],id:\.self){Text($0)}}.pickerStyle(.segmented)
            switch section {
            case "Apps": AppShield()
            case "Privado": PrivateJournal()
            default:
                TimelineView(.periodic(from:.now,by:1)) { tick in
                    VStack(alignment:.leading,spacing:14){
                        HStack(spacing:12){IconBadge(symbol:"timer",tone:.green);Text("Sessão de foco").font(.headline).foregroundStyle(ink)}
                        if let session=store.db.focusSessions?.last,session.active(at:tick.date) {
                            Text(timerInterval:session.start...session.end,countsDown:true).font(.largeTitle.monospacedDigit().bold())
                            ProgressView(value:session.elapsed(at:tick.date),total:Double(session.minutes)*60).tint(accent)
                            Button("Encerrar sessão"){store.save{db in guard var rows=db.focusSessions,!rows.isEmpty else{return};rows[rows.count-1].stopped = .now;db.focusSessions=rows}}
                        } else {
                            Stepper("\(duration) min",value:$duration,in:5...180,step:5)
                            Button("Iniciar foco"){store.save{db in var rows=db.focusSessions ?? [];rows.append(FocusSession(start:.now,minutes:duration));db.focusSessions=rows}}.buttonStyle(SoftButtonStyle())
                        }
                    }.panel()
                }
                Text("Histórico").font(.title3.bold()).foregroundStyle(ink).padding(.top,6)
                if (store.db.focusSessions ?? []).isEmpty {ContentUnavailableView("Sem sessões",systemImage:"timer")}
                ForEach((store.db.focusSessions ?? []).reversed()){s in LabeledContent(s.start.formatted(date:.abbreviated,time:.shortened)){Text("\(Int(s.elapsed(at:.now)/60)) min")}.panel()}
            }
        }.padding() }.task(id:store.db.focusSessions?.last?.active(at:.now) == true){await FocusActivity.sync(store.db.focusSessions?.last)}.background(paper).navigationTitle("Controle").toolbar{NavigationLink(destination:Settings()){Image(systemName:"gearshape")}}
    }
}

struct AppShield:View {
    @ObservedObject private var authorization=AuthorizationCenter.shared
    @State private var selection=FamilyActivitySelection()
    @State private var picker=false
    @AppStorage("baselineMinutes",store:SharedState.suite) private var baseline=0
    @AppStorage("mdl.webFilter") private var adultFilter=false
    @State private var error=""
    private let shield=ManagedSettingsStore(named:.init("mdl.manual"))
    var body:some View {
        VStack(alignment:.leading,spacing:16){
            HStack(spacing:12){IconBadge(symbol:"shield.fill",tone:.lilac);Text("Bloqueios").font(.headline).foregroundStyle(ink)}
            if authorization.authorizationStatus == .approved,let interval=Calendar.current.dateInterval(of:.day,for:.now){DeviceActivityReport(.init("mdl.today"),filter:.init(segment:.daily(during:interval),users:.all,devices:.init([.iPhone]))).frame(minHeight:70)}
            if authorization.authorizationStatus == .approved {
                Stepper("Referência diária: \(baseline) min",value:$baseline,in:0...1440,step:15)
                Text("Informe seu uso diário típico para comparar com o tempo medido hoje. A diferença é parcial até o fim do dia.").font(.caption)
                Button("Selecionar apps e sites"){picker=true}
                    .familyActivityPicker(isPresented:$picker,selection:$selection)
                Text("\(selection.applicationTokens.count) apps · \(selection.webDomainTokens.count) sites · \(selection.categoryTokens.count) categorias")
                Button("Aplicar bloqueio"){
                    do {
                        let data=try PropertyListEncoder().encode(selection)
                        UserDefaults.standard.set(data,forKey:"mdl.selection")
                        shield.shield.applications=selection.applicationTokens
                        shield.shield.applicationCategories = .specific(selection.categoryTokens)
                        shield.shield.webDomains=selection.webDomainTokens
                    }catch{self.error=error.localizedDescription}
                }.buttonStyle(SoftButtonStyle())
                TemporaryRelease(selection:selection)
                Button("Remover bloqueio"){DeviceActivityCenter().stopMonitoring([.init("mdl.pause")]);SharedState.suite?.removeObject(forKey:"mdl.manual");shield.clearAllSettings();adultFilter=false}
                Toggle("Restringir sites adultos",isOn:Binding(get:{adultFilter},set:{active in adultFilter=active;shield.webContent.blockedByFilter=active ? .auto():nil}))
                Divider();ScreenSchedules()
            }else{
                Text("O iOS pede autorização para proteger os apps e sites escolhidos. Mantenha os serviços essenciais disponíveis.")
                Button("Autorizar Tempo de Uso"){Task{do{try await authorization.requestAuthorization(for:.individual)}catch{self.error="O iOS não autorizou o acesso. Confira a permissão de Tempo de Uso e a assinatura Family Controls."}}}
            }
            if !error.isEmpty {Text(error).foregroundStyle(.secondary)}
        }.panel().onAppear{if let data=UserDefaults.standard.data(forKey:"mdl.selection"),let saved=try? PropertyListDecoder().decode(FamilyActivitySelection.self,from:data){selection=saved}}
    }
}
