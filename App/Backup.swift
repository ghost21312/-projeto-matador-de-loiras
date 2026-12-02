import SwiftUI
import UniformTypeIdentifiers

struct BackupArchive:Codable {
    var format=1
    var db:Database
    var media:[String:Data]
    /// Conta do grupo e preferências (para continuar a mesma pessoa no ranking ao trocar de instalação).
    var account:[String:String]?
    var files:Set<String>{Set((db.practices ?? []).compactMap(\.audio)+(db.care.bodyRecords ?? []).compactMap(\.photo))}
    func validate() throws {
        guard format==1,db.version==1,db.first != nil,db.baseline.count==6,db.goals.count==6,
              (db.baseline+db.goals).allSatisfy({(0...10).contains($0)}),
              db.reviews.allSatisfy({$0.answers.count==6 && $0.answers.allSatisfy{(0...10).contains($0)}}),
              db.habits.allSatisfy({(1...10000).contains($0.goal) && (0..<6).contains($0.area)}),
              db.progression.map({(0...4).contains($0.stage)}) ?? true,
              db.slots.allSatisfy({(0..<1440).contains($0.start) && (1...1440).contains($0.duration)}),
              files==Set(media.keys),
              files.allSatisfy({name in let u=URL(fileURLWithPath:name);return name==u.lastPathComponent && UUID(uuidString:u.deletingPathExtension().lastPathComponent) != nil && ["m4a","jpg"].contains(u.pathExtension)}) else{throw CocoaError(.fileReadCorruptFile)}
    }
}
struct BackupView:View{
    @EnvironmentObject var store:Store
    @State private var exportURL:URL?
    @State private var importing=false
    @State private var pending:BackupArchive?
    @State private var confirm=false
    @State private var issue=""
    var body:some View{
        Form{
            FullTransferSection()
            Text("O backup contém os registros, fotos, áudios e o acesso à sua conta do grupo (para continuar a mesma pessoa no ranking em outra instalação). Guarde o arquivo em um local privado. O diário protegido por Face ID fica somente neste iPhone.")
            Button("Preparar backup"){do{
                var archive=BackupArchive(db:store.db,media:[:],account:AccountTransfer.export())
                // Fotos/áudios que já não existem no aparelho saem do backup em vez de travar tudo.
                let exists={(n:String) in FileManager.default.fileExists(atPath:URL.applicationSupportDirectory.appending(path:n).path)}
                archive.db.practices=archive.db.practices?.map{var p=$0;if let a=p.audio,!exists(a){p.audio=nil};return p}
                archive.db.care.bodyRecords=archive.db.care.bodyRecords?.map{var r=$0;if let f=r.photo,!exists(f){r.photo=nil};return r}
                for name in archive.files{archive.media[name]=try Data(contentsOf:URL.applicationSupportDirectory.appending(path:name))}
                try archive.validate()
                let url=URL.temporaryDirectory.appending(path:"MDL-"+UUID().uuidString+".mdlbackup")
                try JSONEncoder().encode(archive).write(to:url,options:[.atomic,.completeFileProtection]);exportURL=url
            }catch{issue=error.localizedDescription}}
            if let exportURL{ShareLink(item:exportURL){Label("Compartilhar backup",systemImage:"square.and.arrow.up")}}
            Button("Restaurar arquivo"){importing=true}
            if !issue.isEmpty{Text(issue)}
        }.navigationTitle("Backup").fileImporter(isPresented:$importing,allowedContentTypes:[.data]){result in do{
            let url=try result.get(),access=url.startAccessingSecurityScopedResource();defer{if access{url.stopAccessingSecurityScopedResource()}}
            let data=try Data(contentsOf:url,options:.mappedIfSafe)
            let archive=try JSONDecoder().decode(BackupArchive.self,from:data);try archive.validate();pending=archive;confirm=true
        }catch{issue=error.localizedDescription}}
        .confirmationDialog("Substituir os dados atuais por este backup?",isPresented:$confirm){Button("Restaurar",role:.destructive){restore()};Button("Cancelar",role:.cancel){pending=nil}}
        .onDisappear{if let exportURL{try? FileManager.default.removeItem(at:exportURL)}}
    }
    func restore(){
        guard var archive=pending else{return}
        var created:[URL]=[]
        do{
            var renamed:[String:String]=[:]
            for (name,data) in archive.media{
                let fresh=UUID().uuidString+"."+URL(fileURLWithPath:name).pathExtension
                let url=URL.applicationSupportDirectory.appending(path:fresh)
                try data.write(to:url,options:[.atomic,.completeFileProtection]);created.append(url);renamed[name]=fresh
            }
            archive.db.practices=archive.db.practices?.map{var p=$0;p.audio=p.audio.flatMap{renamed[$0]};return p}
            archive.db.care.bodyRecords=archive.db.care.bodyRecords?.map{var r=$0;r.photo=r.photo.flatMap{renamed[$0]};return r}
            let previous=store.db.slots
            if let account=archive.account { AccountTransfer.restore(account) }
            store.save{$0=archive.db}
            guard store.issue==nil else{throw CocoaError(.fileWriteUnknown)}
            for slot in previous{Reminders.cancel(slot)}
            for slot in archive.db.slots where slot.remind{Task{do{try await Reminders.schedule(slot)}catch{issue=error.localizedDescription}}}
            issue="Backup restaurado.";pending=nil
        }catch{for url in created{try? FileManager.default.removeItem(at:url)};issue=error.localizedDescription}
    }
}

/// Leva a conta do grupo (sessão) e as preferências junto com o backup.
enum AccountTransfer {
    static let keys=["mdl.group.user","mdl.group.name","mdl.city","live.defaultRest","mdl.update.live"]
    static func export()->[String:String] {
        var out:[String:String]=[:]
        let d=UserDefaults.standard
        for k in keys { if let v=d.object(forKey:k) { out[k]="\(v)" } }
        if let g=d.data(forKey:"mdl.group.info") { out["mdl.group.info"]=g.base64EncodedString() }
        let refresh=Credential.get("sb.refresh")
        if !refresh.isEmpty { out["sb.refresh"]=refresh }
        return out
    }
    @MainActor static func restore(_ a:[String:String]) {
        let d=UserDefaults.standard
        if let v=a["mdl.group.user"] { d.set(v,forKey:"mdl.group.user") }
        if let v=a["mdl.group.name"] { d.set(v,forKey:"mdl.group.name") }
        if let v=a["mdl.city"] { d.set(v,forKey:"mdl.city") }
        if let v=a["live.defaultRest"], let n=Int(v) { d.set(n,forKey:"live.defaultRest") }
        if let g=a["mdl.group.info"], let data=Data(base64Encoded:g) { d.set(data,forKey:"mdl.group.info") }
        if let r=a["sb.refresh"] { _=Credential.set(r,"sb.refresh") }
        GroupService.shared.adoptRestoredSession()
    }
}

/// Lê um arquivo escolhido em Arquivos, baixando do iCloud se ainda não estiver no aparelho.
enum FileReader {
    static func read(_ url:URL)->Data? {
        let scoped=url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        try? FileManager.default.startDownloadingUbiquitousItem(at:url)
        var result:Data?
        var error:NSError?
        NSFileCoordinator().coordinate(readingItemAt:url,options:[.forUploading],error:&error) { local in result=try? Data(contentsOf:local) }
        return result ?? (try? Data(contentsOf:url))
    }
}

/// Transferência completa entre instalações (ex.: Scarlet → SideInstaller): todos os arquivos do app,
/// todas as configurações, a conta do grupo e as chaves salvas. Nada fica para trás.
struct FullTransfer: Codable {
    var format = 2
    var created: Date
    var app: String
    var files: [String: Data]
    var defaults: Data
    var keychain: [String: String]
}

struct Failure: LocalizedError { var message: String; init(_ m: String) { message = m }; var errorDescription: String? { message } }

enum FullTransferIO {
    static var root: URL { URL.applicationSupportDirectory }
    static func keychainAccounts() -> [String] {
        var list = [Gemini.keyAccount, "sb.refresh"]
        if let endpoint = UserDefaults.standard.string(forKey: "experience.endpoint"), !endpoint.isEmpty { list.append(endpoint) }
        return list
    }
    /// Gera o arquivo .medellin com tudo.
    static func make() throws -> URL {
        var files: [String: Data] = [:]
        let fm = FileManager.default
        // Caminhos relativos à pasta do app (subpaths já devolve relativo; evita o /private/var × /var).
        for rel in fm.subpaths(atPath: root.path) ?? [] {
            var isDir: ObjCBool = false
            let url = root.appending(path: rel)
            guard fm.fileExists(atPath: url.path, isDirectory: &isDir), !isDir.boolValue, !rel.hasPrefix("tmp"), !rel.hasPrefix("copias"), let data = try? Data(contentsOf: url) else { continue }
            files[rel] = data
        }
        let domain = UserDefaults.standard.persistentDomain(forName: Bundle.main.bundleIdentifier ?? "") ?? [:]
        let defaults = try PropertyListSerialization.data(fromPropertyList: domain, format: .binary, options: 0)
        var keys: [String: String] = [:]
        for account in keychainAccounts() { let v = Credential.get(account); if !v.isEmpty { keys[account] = v } }
        let archive = FullTransfer(created: .now, app: Bundle.main.bundleIdentifier ?? "", files: files, defaults: defaults, keychain: keys)
        let url = URL.temporaryDirectory.appending(path: "Medellin-transferencia-\(Date.now.formatted(.iso8601.year().month().day())).medellin")
        try PropertyListEncoder().encode(archive).write(to: url, options: [.atomic, .completeFileProtection])
        return url
    }
    /// Substitui tudo desta instalação pelo conteúdo da transferência.
    @MainActor static func restore(_ data: Data, keepSession: Bool = false) throws -> Int {
        let session = (GroupService.shared.refreshToken, GroupService.shared.userID)
        var archive: FullTransfer
        do { archive = try PropertyListDecoder().decode(FullTransfer.self, from: data) }
        catch { throw Failure("Esse não é um arquivo de transferência do Medellin (\(data.count / 1024) KB). Escolha o arquivo Medellin-transferencia-….medellin.") }
        // Arquivos gerados pela 1.0.15 podem ter o caminho completo: corta tudo antes da pasta do app.
        if archive.files["mdl-v1.json"] == nil, let key = archive.files.keys.first(where: { $0.hasSuffix("/mdl-v1.json") }) {
            let prefix = String(key.dropLast("mdl-v1.json".count))
            var fixed: [String: Data] = [:]
            for (k, v) in archive.files where k.hasPrefix(prefix) { fixed[String(k.dropFirst(prefix.count))] = v }
            archive.files = fixed
        }
        guard archive.format == 2, archive.files["mdl-v1.json"] != nil else { throw Failure("O arquivo não tem os dados do app (\(archive.files.count) arquivos dentro).") }
        // Confere que os dados abrem antes de substituir qualquer coisa.
        do { _ = try JSONDecoder().decode(Database.self, from: archive.files["mdl-v1.json"]!) }
        catch { throw Failure("Os dados do arquivo não abriram: \(error)") }
        let fm = FileManager.default
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        for (rel, bytes) in archive.files {
            guard !rel.contains(".."), !rel.hasPrefix("/") else { continue }
            let url = root.appending(path: rel)
            try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try bytes.write(to: url, options: [.atomic, .completeFileProtection])
        }
        if let domain = try PropertyListSerialization.propertyList(from: archive.defaults, format: nil) as? [String: Any], let id = Bundle.main.bundleIdentifier {
            var merged = UserDefaults.standard.persistentDomain(forName: id) ?? [:]
            for (k, v) in domain { merged[k] = v }
            UserDefaults.standard.setPersistentDomain(merged, forName: id)
        }
        for (account, value) in archive.keychain { _ = Credential.set(value, account) }
        if keepSession { GroupService.shared.keepSession(refresh: session.0, user: session.1) }
        Store.shared.reloadFromDisk()
        GroupService.shared.adoptRestoredSession()
        return archive.files.count
    }
}

/// Exportar / importar a transferência completa.
struct FullTransferSection: View {
    @State private var exportURL: URL?
    @State private var importing = false
    @State private var pending: Data?
    @State private var confirm = false
    @State private var status = ""
    @State private var working = false
    var body: some View {
        Section {
            Text("Copia TUDO deste app (registros, fotos, áudios, configurações, notificações, conta do grupo e chave da IA) para outra instalação do Medellin — por exemplo, do Scarlet para o SideInstaller.").font(.caption).foregroundStyle(muted)
            Button(working ? "Preparando…" : "1. Gerar arquivo de transferência") {
                working = true
                Task { do { exportURL = try FullTransferIO.make(); status = "Arquivo pronto. Salve em Arquivos (No Meu iPhone)." } catch { status = error.localizedDescription }; working = false }
            }.disabled(working)
            if let exportURL { ShareLink(item: exportURL) { Label("Salvar / compartilhar o arquivo", systemImage: "square.and.arrow.up") } }
            Button("2. No outro app: receber transferência") { importing = true }
            if !status.isEmpty { Text(status).font(.caption).foregroundStyle(accentInk) }
        } header: { Text("Transferir tudo para outra instalação") }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.data, .item]) { result in
            guard case .success(let url) = result, let data = FileReader.read(url) else { status = "Não foi possível abrir o arquivo."; return }
            pending = data; confirm = true
        }
        .confirmationDialog("Substituir TUDO desta instalação pelo conteúdo do arquivo?", isPresented: $confirm, titleVisibility: .visible) {
            Button("Receber transferência", role: .destructive) {
                guard let data = pending else { return }
                do { let n = try FullTransferIO.restore(data); status = "Pronto! \(n) arquivos transferidos. Feche o app (deslize para cima) e abra de novo para tudo carregar." }
                catch { status = "Arquivo inválido: \(error.localizedDescription)" }
                pending = nil
            }
        }
    }
}
