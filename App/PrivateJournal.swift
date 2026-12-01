import SwiftUI
import LocalAuthentication

struct PrivateNote:Codable,Identifiable {
    var id=UUID()
    var date=Date()
    var trigger:String
    var strategy:String
    var outcome:String?
}
struct PrivateJournal:View {
    @Environment(\.scenePhase) var phase
    @State private var notes:[PrivateNote]=[]
    @State private var unlocked=false
    @AppStorage("mdl.privatePreference") private var abstinence=false
    @State private var outcome="Dia registrado"
    @State private var trigger=""
    @State private var strategy=""
    @State private var issue=""
    @State private var generation=UUID()
    private let url=URL.applicationSupportDirectory.appending(path:"private-notes.json")
    var body:some View{
        VStack(alignment:.leading,spacing:14){
            Label("Diário privado",systemImage:"lock").font(.headline)
            if unlocked{
                Toggle("Acompanhar abstinência por escolha pessoal",isOn:$abstinence)
                Picker("Registro",selection:$outcome){ForEach(["Dia registrado","Dificuldade","Consumo"],id:\.self){Text($0)}}
                let days=Set(notes.map{Calendar.current.startOfDay(for:$0.date)}).count
                Text("\(days) dias registrados").font(.headline)
                let hours=Dictionary(grouping:notes.filter{$0.outcome=="Dificuldade" || $0.outcome=="Consumo"},by:{Calendar.current.component(.hour,from:$0.date)})
                if let peak=hours.max(by:{$0.value.count<$1.value.count}){Text("Horário com mais registros de dificuldade: \(peak.key) h").font(.caption)}
                TextField("Gatilho ou dificuldade",text:$trigger,axis:.vertical)
                TextField("Estratégia alternativa",text:$strategy,axis:.vertical)
                Button("Registrar"){let next=notes+[PrivateNote(trigger:trigger,strategy:strategy,outcome:outcome)]
                    do {try JSONEncoder().encode(next).write(to:url,options:[.atomic,.completeFileProtection]);notes=next;trigger="";strategy=""}catch{issue=error.localizedDescription}
                }
                ForEach(notes.reversed()){n in VStack(alignment:.leading){Text(n.date,format:.dateTime.day().month().hour().minute()).font(.caption);Text(n.outcome ?? "Registro");Text(n.trigger);Text(n.strategy)}}
                Button("Ocultar"){lock()}
            }else{
                Button("Abrir com Face ID"){let request=generation;Task{@MainActor in
                    do{let allowed=try await LAContext().evaluatePolicy(.deviceOwnerAuthenticationWithBiometrics,localizedReason:"Abrir seu diário privado")
                        guard allowed,request==generation else{return}
                        notes=FileManager.default.fileExists(atPath:url.path) ? try JSONDecoder().decode([PrivateNote].self,from:Data(contentsOf:url)) : []
                        unlocked=true
                    }catch{issue=error.localizedDescription}
                }}
            }
            if !issue.isEmpty{Text(issue).font(.footnote)}
        }.panel().privacySensitive().onDisappear{lock()}.onChange(of:phase){_,new in if new == .background{lock()}}
    }
    private func lock(){generation=UUID();unlocked=false;notes=[];trigger="";strategy="";issue=""}
}
