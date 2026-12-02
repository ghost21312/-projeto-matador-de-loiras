import SwiftUI
import WidgetKit
import ActivityKit
struct SnapshotEntry:TimelineEntry{var date:Date;var record:WidgetRecord?}
struct Provider:TimelineProvider{
    func placeholder(in context:Context)->SnapshotEntry{SnapshotEntry(date:.now,record:nil)}
    func getSnapshot(in context:Context,completion:@escaping(SnapshotEntry)->Void){completion(entry())}
    func getTimeline(in context:Context,completion:@escaping(Timeline<SnapshotEntry>)->Void){
        let midnight=Calendar.current.startOfDay(for:Calendar.current.date(byAdding:.day,value:1,to:.now) ?? .now)
        completion(Timeline(entries:[entry(),SnapshotEntry(date:midnight,record:nil)],policy:.after(midnight)))
    }
    func entry()->SnapshotEntry {
        let r=SharedState.suite?.data(forKey:"widget").flatMap{try? JSONDecoder().decode(WidgetRecord.self,from:$0)}
        return SnapshotEntry(date:.now,record:r.flatMap{Calendar.current.isDateInToday($0.date) ? $0:nil})
    }
}
struct SummaryWidget:Widget{
    init(){name="Progresso diário";symbol="checkmark.circle"}
    init(name:String,symbol:String){self.name=name;self.symbol=symbol}
    var name:String
    var symbol:String
    var body:some WidgetConfiguration{
        StaticConfiguration(kind:"MDL."+name,provider:Provider()){entry in
            VStack(alignment:.leading,spacing:10){Label(name,systemImage:symbol).font(.headline)
                if let r=entry.record{
                    switch name{
                    case "Água":Text("\(r.water) ml").font(.title.bold())
                    case "Próxima atividade":if let t=r.nextTime,t>Date.now{Text(r.next ?? "");Text(t,style:.time)}else{Text("Consulte a agenda")}
                    case "Pendentes":Text(r.pending.prefix(3).joined(separator:"\n")).font(.subheadline)
                    case "Evolução semanal":Text(r.weekly?.formatted(.percent.precision(.fractionLength(0))) ?? "Sem registros").font(.title2.bold())
                    default:Text("\(r.completed)/\(r.planned)").font(.title.bold());ProgressView(value:r.progress)
                    }
                }else{Text("Abra o MDL").font(.subheadline)}
            }.frame(maxWidth:.infinity,alignment:.leading).containerBackground(.fill.tertiary,for:.widget)
        }.configurationDisplayName(name).description(name).supportedFamilies([.systemSmall,.systemMedium])
    }
}
struct FocusWidget:Widget{
    var body:some WidgetConfiguration{
        ActivityConfiguration(for:FocusAttributes.self){context in
            HStack{Label("Foco",systemImage:"timer");Spacer();Text(timerInterval:context.state.start...context.state.end,countsDown:true).monospacedDigit()}.padding()
        }dynamicIsland:{context in
            DynamicIsland{
                DynamicIslandExpandedRegion(.leading){Label("Foco",systemImage:"timer")}
                DynamicIslandExpandedRegion(.trailing){Text(timerInterval:context.state.start...context.state.end,countsDown:true).monospacedDigit()}
            }compactLeading:{Image(systemName:"timer")}compactTrailing:{Text(timerInterval:context.state.start...context.state.end,countsDown:true).monospacedDigit().frame(width:54)}minimal:{Image(systemName:"timer")}
        }
    }
}
// Live Activities: veja LiveActivities.swift

@main struct MDLWidgets:WidgetBundle{
    var body:some Widget{
        SummaryWidget(name:"Progresso diário",symbol:"checkmark.circle")
        SummaryWidget(name:"Próxima atividade",symbol:"calendar")
        SummaryWidget(name:"Água",symbol:"drop")
        SummaryWidget(name:"Pendentes",symbol:"list.bullet")
        SummaryWidget(name:"Evolução semanal",symbol:"chart.line.uptrend.xyaxis")
        FocusWidget()
        RunLiveActivity()
        WorkoutLiveActivity()
    }
}
