import SwiftUI
import Security
enum Credential {
    static func query(_ service:String)->[String:Any]{[kSecClass as String:kSecClassGenericPassword,kSecAttrService as String:"MDL.experience",kSecAttrAccount as String:service]}
    static func get(_ service:String)->String{
        var q=query(service);q[kSecReturnData as String]=true
        var result:CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary,&result)==errSecSuccess,let data=result as? Data else{return ""}
        return String(decoding:data,as:UTF8.self)
    }
    static func set(_ token:String,_ service:String)->Bool{
        var q=query(service);let data=Data(token.utf8)
        let updated=SecItemUpdate(q as CFDictionary,[kSecValueData as String:data,kSecAttrAccessible as String:kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly] as CFDictionary)
        if updated==errSecSuccess{return true};guard updated==errSecItemNotFound else{return false}
        q[kSecValueData as String]=data;q[kSecAttrAccessible as String]=kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        return SecItemAdd(q as CFDictionary,nil)==errSecSuccess
    }
}
struct ExperienceView:View{
    @EnvironmentObject var store:Store
    @AppStorage("experience.endpoint") private var endpoint=""
    @State private var text=""
    @State private var token=""
    @State private var analysis:ExperienceAnalysis?
    @State private var consent=false
    @State private var busy=false
    @State private var issue=""
    var body:some View{
        Form{
            TextField("Como foi a experiência?",text:$text,axis:.vertical).lineLimit(3...12)
            DisclosureGroup("Conexão de IA"){
                TextField("URL HTTPS do servidor",text:$endpoint).textInputAutocapitalization(.never).autocorrectionDisabled()
                SecureField("Token pessoal do servidor",text:$token)
                Text("O servidor encaminha o relato à OpenAI para sugerir registros.").font(.caption)
            }
            Button("Analisar relato"){consent=true}.disabled(text.isEmpty || text.count>4000 || busy)
            if busy{ProgressView()}
            if let analysis{Section("Revisar sugestões"){results(analysis)}}
            Button(analysis==nil ? "Salvar relato localmente":"Confirmar e salvar"){store.save{db in var entries=db.experiences ?? [];entries.append(Experience(text:text,analysis:analysis));db.experiences=entries};if store.issue==nil{text="";analysis=nil}}
                .disabled(text.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty || busy)
            if !issue.isEmpty{Text(issue)}
            Section("Histórico"){ForEach((store.db.experiences ?? []).reversed()){r in DisclosureGroup(r.date.formatted(date:.abbreviated,time:.shortened)){Text(r.text);if let a=r.analysis{results(a)}}}}
        }.navigationTitle("Registrar experiência").onAppear{token=Credential.get(endpoint)}.onChange(of:endpoint){_,v in token=Credential.get(v);analysis=nil}.onChange(of:text){_,_ in analysis=nil}
        .confirmationDialog("Enviar este relato ao servidor configurado e à OpenAI?",isPresented:$consent){Button("Enviar para análise"){Task{await analyze()}}}
    }
    @ViewBuilder func results(_ a:ExperienceAnalysis)->some View{
        Text(a.areas.joined(separator:" · ")).bold()
        ForEach([("Possíveis benefícios",a.benefits),("Possíveis riscos",a.risks),("Registros sugeridos",a.records)],id:\.0){section in if !section.1.isEmpty{Text(section.0).font(.headline);Text(section.1.joined(separator:"\n"))}}
    }
    @MainActor func analyze() async{
        guard var components=URLComponents(string:endpoint),components.scheme=="https",components.host != nil,!token.isEmpty else{issue="Configure o servidor HTTPS e seu token.";return}
        components.path="/experience";components.query=nil;components.fragment=nil
        guard let url=components.url,Credential.set(token,endpoint) else{issue="Confira a conexão e o acesso ao Chaves.";return}
        busy=true;issue="";let draft=text;defer{busy=false}
        do{
            var r=URLRequest(url:url);r.timeoutInterval=45;r.httpMethod="POST";r.setValue("application/json",forHTTPHeaderField:"Content-Type");r.setValue("Bearer "+token,forHTTPHeaderField:"Authorization");r.httpBody=try JSONEncoder().encode(["text":draft])
            let (data,response)=try await URLSession.shared.data(for:r)
            guard (response as? HTTPURLResponse)?.statusCode==200 else{issue="Servidor indisponível, limite atingido ou acesso recusado.";return}
            let a=try JSONDecoder().decode(ExperienceAnalysis.self,from:data);guard a.valid,draft==text else{return};analysis=a
        }catch{issue=error.localizedDescription}
    }
}
