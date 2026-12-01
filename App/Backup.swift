import SwiftUI
import UniformTypeIdentifiers

struct BackupArchive:Codable {
    var format=1
    var db:Database
    var media:[String:Data]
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
            Text("O backup contém os registros, fotos e áudios. Guarde o arquivo em um local privado. O diário protegido por Face ID fica somente neste iPhone.")
            Button("Preparar backup"){do{
                var archive=BackupArchive(db:store.db,media:[:])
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
            store.save{$0=archive.db}
            guard store.issue==nil else{throw CocoaError(.fileWriteUnknown)}
            for slot in previous{Reminders.cancel(slot)}
            for slot in archive.db.slots where slot.remind{Task{do{try await Reminders.schedule(slot)}catch{issue=error.localizedDescription}}}
            issue="Backup restaurado.";pending=nil
        }catch{for url in created{try? FileManager.default.removeItem(at:url)};issue=error.localizedDescription}
    }
}
