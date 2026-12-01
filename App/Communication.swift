import SwiftUI
import AVFoundation

struct Communication:View {
    @EnvironmentObject var store:Store
    @State private var practice=Practice()
    @State private var recorder:AVAudioRecorder?
    @State private var player:AVAudioPlayer?
    @State private var issue=""
    let skills=["Dicção","Articulação","Leitura em voz alta","Vocabulário","Respiração","Ressonância natural","Postura","Contato visual","Expressar opiniões","Storytelling","Escuta ativa","Perguntas abertas","Conversação","Falar em público"]
    let challenges=["Cumprimentar e conversar com familiares","Iniciar uma conversa com uma pergunta aberta","Conversar espontaneamente com alguém novo","Participar de um encontro social sem álcool","Praticar humor ou flerte respeitoso","Expressar opiniões e lidar com rejeição"]
    var body:some View{
        Form{
            Section("Treinamento"){Picker("Prática",selection:$practice.skill){ForEach(skills,id:\.self){Text($0)}}
                Stepper("\(practice.minutes) min",value:$practice.minutes,in:1...180)
                Stepper("Desafio · nível \(practice.level)",value:$practice.level,in:1...6)
                Text(challenges[practice.level-1])
            }
            Section("Experiência"){
                Stepper("Confiança: \(practice.confidence)/10",value:$practice.confidence,in:0...10)
                Stepper("Satisfação: \(practice.satisfaction)/10",value:$practice.satisfaction,in:0...10)
                TextField("Observações",text:$practice.note,axis:.vertical)
                if recorder != nil {Button("Concluir áudio"){stop()}}
                else if practice.audio == nil {Button("Gravar áudio"){Task{await record()}}}
                else {Label("Áudio gravado",systemImage:"waveform")}
                if !issue.isEmpty{Text(issue)}
                Button("Salvar prática"){stop();store.save{db in var all=db.practices ?? [];all.append(practice);db.practices=all};if store.issue==nil{practice=Practice()}}
            }
            Section("Histórico"){ForEach((store.db.practices ?? []).reversed()){p in
                VStack(alignment:.leading){Text(p.skill+" · \(p.minutes) min").bold();Text(p.date,style:.date);Text("Confiança \(p.confidence) · Satisfação \(p.satisfaction)");Text(p.note)
                    if let audio=p.audio{Button("Ouvir gravação"){do{let s=AVAudioSession.sharedInstance();try s.setCategory(.playback);try s.setActive(true);player=try AVAudioPlayer(contentsOf:URL.applicationSupportDirectory.appending(path:audio));player?.play()}catch{issue=error.localizedDescription}}}
                }
            }}
        }.navigationTitle("Comunicação").onDisappear{stop();player?.stop();if let audio=practice.audio{try? FileManager.default.removeItem(at:URL.applicationSupportDirectory.appending(path:audio));practice.audio=nil}}
    }
    func stop(){recorder?.stop();recorder=nil;try? AVAudioSession.sharedInstance().setActive(false,options:.notifyOthersOnDeactivation)}
    @MainActor func record() async {
        guard await AVAudioApplication.requestRecordPermission() else{issue="Permita o microfone nos Ajustes.";return}
        do{
            let s=AVAudioSession.sharedInstance();try s.setCategory(.playAndRecord,options:.defaultToSpeaker);try s.setActive(true)
            let name=UUID().uuidString+".m4a"
            let r=try AVAudioRecorder(url:URL.applicationSupportDirectory.appending(path:name),settings:[AVFormatIDKey:kAudioFormatMPEG4AAC,AVSampleRateKey:44100,AVNumberOfChannelsKey:1])
            guard r.record() else{throw CocoaError(.fileWriteUnknown)}
            practice.audio=name;recorder=r
        }catch{issue=error.localizedDescription}
    }
}
