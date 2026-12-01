import Foundation
import ActivityKit
import WidgetKit
import AppIntents
enum WidgetSync {
    static func update(_ db:Database){
        let now=Date(),cal=Calendar.current,day=db.day(now)
        let slots=db.slots.filter{$0.days.contains(cal.component(.weekday,from:now))}
        let next=slots.filter{$0.start>cal.component(.hour,from:now)*60+cal.component(.minute,from:now)}.min{$0.start<$1.start}
        let record=WidgetRecord(date:now,completed:day.scored.filter{day.count($0)>=day.target($0)}.count,planned:day.scored.count,progress:day.possible>0 ? day.earned/day.possible:0,pending:day.scored.filter{day.count($0)<day.target($0)}.map(\.name),water:day.plan.first{$0.name=="Água"}.map{day.count($0)*db.profile.glass} ?? 0,weekly:db.consistency(7,ending:now),next:next?.title,nextTime:next.flatMap{cal.date(bySettingHour:$0.start/60,minute:$0.start%60,second:0,of:now)})
        if let bytes=try? JSONEncoder().encode(record){SharedState.suite?.set(bytes,forKey:"widget");WidgetCenter.shared.reloadAllTimelines()}
    }
}
struct DailyProgressIntent:AppIntent {
    static var title:LocalizedStringResource="Consultar progresso diário"
    func perform() async throws -> some IntentResult & ProvidesDialog{
        guard let bytes=SharedState.suite?.data(forKey:"widget"),let r=try? JSONDecoder().decode(WidgetRecord.self,from:bytes),Calendar.current.isDateInToday(r.date) else{return .result(dialog:"Abra o MDL para atualizar seu progresso.")}
        return .result(dialog:"Você concluiu \(r.completed) de \(r.planned) hábitos.")
    }
}
@MainActor enum FocusActivity {
    static func sync(_ session:FocusSession?) async {
        for activity in Activity<FocusAttributes>.activities where activity.attributes.sessionID != session?.id || session?.active(at:.now) != true {await activity.end(nil,dismissalPolicy:.immediate)}
        guard let s=session,s.active(at:.now),ActivityAuthorizationInfo().areActivitiesEnabled,!Activity<FocusAttributes>.activities.contains(where:{$0.attributes.sessionID==s.id}) else{return}
        _ = try? Activity.request(attributes:FocusAttributes(sessionID:s.id),content:ActivityContent(state:.init(start:s.start,end:s.end),staleDate:s.end))
    }
}
