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
/// Card ao vivo do treino (descanso) e da corrida (tempo, km e ritmo).
struct LiveSessionWidget: Widget {
    static let orange = Color(red: 0.98, green: 0.42, blue: 0.13)
    static let green = Color(red: 0.23, green: 0.66, blue: 0.40)
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: LiveSessionAttributes.self) { context in
            LiveSessionCard(attributes: context.attributes, state: context.state)
                .padding(16)
                .activityBackgroundTint(Color.white.opacity(0.92))
                .activitySystemActionForegroundColor(.black)
        } dynamicIsland: { context in
            let tint = context.attributes.kind == "corrida" ? Self.orange : Self.green
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label(context.attributes.title, systemImage: symbol(context.attributes)).font(.headline).foregroundStyle(tint).lineLimit(1)
                }
                DynamicIslandExpandedRegion(.trailing) { LiveClock(state: context.state).font(.title2.monospacedDigit().bold()).foregroundStyle(.white) }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(context.state.headline).font(.subheadline.weight(.semibold)).foregroundStyle(.white).lineLimit(1)
                        Text(context.state.detail).font(.caption).foregroundStyle(.white.opacity(0.7)).lineLimit(1)
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }
            } compactLeading: {
                Image(systemName: symbol(context.attributes)).foregroundStyle(tint)
            } compactTrailing: {
                LiveClock(state: context.state).monospacedDigit().frame(width: 52).foregroundStyle(context.state.restEnd.map { $0 > .now } == true ? tint : .white)
            } minimal: {
                Image(systemName: symbol(context.attributes)).foregroundStyle(tint)
            }
        }
    }
    func symbol(_ a: LiveSessionAttributes) -> String { a.kind == "corrida" ? "figure.run" : "dumbbell.fill" }
}

/// Descanso (contagem regressiva) ou tempo total (cronômetro); congelado quando pausado.
struct LiveClock: View {
    var state: LiveSessionAttributes.ContentState
    var body: some View {
        if let end = state.restEnd, end > .now {
            Text(timerInterval: end.addingTimeInterval(-(state.restTotal ?? 90))...end, countsDown: true)
        } else if let paused = state.pausedElapsed {
            Text(String(format: "%d:%02d", Int(paused) / 60, Int(paused) % 60))
        } else {
            Text(state.clockStart, style: .timer)
        }
    }
}

struct LiveSessionCard: View {
    var attributes: LiveSessionAttributes
    var state: LiveSessionAttributes.ContentState
    var tint: Color { attributes.kind == "corrida" ? LiveSessionWidget.orange : LiveSessionWidget.green }
    var resting: Bool { state.restEnd.map { $0 > .now } ?? false }
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                Image(systemName: attributes.kind == "corrida" ? "figure.run" : "dumbbell.fill")
                    .font(.title3.bold()).foregroundStyle(.white).frame(width: 40, height: 40).background(tint, in: Circle())
                VStack(alignment: .leading, spacing: 2) {
                    Text(resting ? "Descanso" : (state.pausedElapsed != nil ? attributes.title + " · pausado" : attributes.title))
                        .font(.caption.weight(.semibold)).foregroundStyle(tint)
                    Text(state.headline).font(.headline).foregroundStyle(.black).lineLimit(1)
                    Text(state.detail).font(.caption).foregroundStyle(.black.opacity(0.55)).lineLimit(1)
                }
                Spacer(minLength: 4)
                LiveClock(state: state).font(.system(size: 30, weight: .bold, design: .rounded).monospacedDigit())
                    .foregroundStyle(.black).multilineTextAlignment(.trailing).frame(maxWidth: 110, alignment: .trailing)
            }
            if let end = state.restEnd, end > .now {
                ProgressView(timerInterval: end.addingTimeInterval(-(state.restTotal ?? 90))...end, countsDown: true) { EmptyView() } currentValueLabel: { EmptyView() }
                    .tint(tint)
            }
        }
    }
}

@main struct MDLWidgets:WidgetBundle{
    var body:some Widget{
        SummaryWidget(name:"Progresso diário",symbol:"checkmark.circle")
        SummaryWidget(name:"Próxima atividade",symbol:"calendar")
        SummaryWidget(name:"Água",symbol:"drop")
        SummaryWidget(name:"Pendentes",symbol:"list.bullet")
        SummaryWidget(name:"Evolução semanal",symbol:"chart.line.uptrend.xyaxis")
        FocusWidget()
        LiveSessionWidget()
    }
}
