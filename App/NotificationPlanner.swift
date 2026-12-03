import SwiftUI
import UserNotifications
#if canImport(AlarmKit)
import AlarmKit
#endif

/// Agenda todos os lembretes do plano.
/// O iOS guarda no máximo 64 notificações pendentes por app; por isso usamos uma janela móvel
/// com as próximas ocorrências, renovada sempre que o app abre ou o plano muda.
enum NotificationPlanner {
    static let prefix="plan."
    static let budget=56
    static let slotCategory="MDL_SLOT"
    static let done="MDL_DONE", snooze="MDL_SNOOZE"

    /// Categorias com ações nativas na notificação.
    static let waterCategory="MDL_WATER", water="MDL_WATER_ADD", later="MDL_LATER"
    static let inviteCategory="MDL_INVITE", accept="MDL_ACCEPT", decline="MDL_DECLINE"
    static func registerCategories() {
        let doneAction=UNNotificationAction(identifier:done,title:"Feito",options:[])
        let snoozeAction=UNNotificationAction(identifier:snooze,title:"Adiar 10 min",options:[])
        let category=UNNotificationCategory(identifier:slotCategory,actions:[doneAction,snoozeAction],intentIdentifiers:[],options:[])
        let waterCat=UNNotificationCategory(identifier:waterCategory,actions:[UNNotificationAction(identifier:water,title:"Registrar 1 copo",options:[]),
                                                                             UNNotificationAction(identifier:later,title:"Lembrar depois",options:[])],intentIdentifiers:[],options:[])
        let inviteCat=UNNotificationCategory(identifier:inviteCategory,actions:[UNNotificationAction(identifier:accept,title:"Aceitar",options:[]),
                                                                               UNNotificationAction(identifier:decline,title:"Recusar",options:[.destructive])],intentIdentifiers:[],options:[])
        UNUserNotificationCenter.current().setNotificationCategories([category,waterCat,inviteCat])
    }

    /// Hábito associado a uma atividade da agenda (para o botão "Feito").
    static func habit(for slotTitle:String,in db:Database)->Habit? {
        let map=["Água e cama":"Acordar","Banho e higiene":"Higiene","Dormir":"Sono","Atividade física":"Academia"]
        let name=map[slotTitle] ?? slotTitle
        return db.habits.first{$0.enabled && ($0.name.caseInsensitiveCompare(name) == .orderedSame || $0.role.caseInsensitiveCompare(name) == .orderedSame)}
    }

    struct Pending { var id:String; var date:Date; var title:String; var body:String; var slot:Slot?; var route:String = "hoje"; var category:String? = nil }

    /// Próximas ocorrências ordenadas por horário.
    static func upcoming(_ db:Database,from now:Date,days:Int=10,calendar:Calendar = .current)->[Pending] {
        let prefs=db.notify ?? NotifyPrefs()
        guard prefs.enabled,db.first != nil else{return []}
        var rows:[Pending]=[]
        let today=calendar.startOfDay(for:now)
        for offset in 0..<days {
            guard let day=calendar.date(byAdding:.day,value:offset,to:today) else{continue}
            var seen=Set<String>()
            let today0 = offset==0
            let trainedToday = (db.training?.workouts ?? []).contains{calendar.isDate($0.start,inSameDayAs:day)} || (today0 && db.training?.active != nil)
            let ranToday = (db.runs ?? []).contains{calendar.isDate($0.start,inSameDayAs:day)}
            let doneMarks = Set((UserDefaults.standard.string(forKey:"mdl.eventsDone") ?? "").split(separator:"|").map(String.init))
            for slot in db.slots where slot.remind && slot.applies(day,calendar:calendar) {
                // Mesmo nome e horário duas vezes: um aviso só. Remarcado só neste dia: avisa só o novo horário.
                guard seen.insert(slot.stableKey).inserted, !db.overridden(slot,on:day,calendar:calendar) else{continue}
                // Compromisso já marcado como feito em Hoje.
                if doneMarks.contains(Database.key(day,calendar)+slot.stableKey) || doneMarks.contains(Database.key(day,calendar)+slot.id.uuidString) {continue}
                let lead=slot.leadMinutes ?? prefs.leadMinutes
                guard let start=calendar.date(byAdding:.minute,value:slot.start,to:day) else{continue}
                let linked = habit(for:slot.title,in:db)
                let kind = NotificationTemplates.kind(slot.title)
                guard NotificationTemplates.allowed(kind) else{continue}
                // Treino ou corrida já feitos no dia: sem "Academia em 10 min" com o próximo treino do rodízio.
                if kind == .academia && trainedToday {continue}
                if kind == .corrida && ranToday {continue}
                // Já feito hoje: não avisa (nem "pendente").
                if offset==0, let h=linked, db.day(day,calendar:calendar).count(h)>=db.day(day,calendar:calendar).target(h) {continue}
                // Só as ações principais do dia avisam: "Não esqueça… faltam X min" e depois no horário.
                guard NotificationTemplates.important(slot) else{continue}
                // Corrida/treino em grupo no mesmo horário: o aviso do encontro (com o local) já cobre.
                if (kind == .corrida || kind == .academia) && RunMeetups.covers(start) {continue}
                let leads = NotificationTemplates.isWake(slot) ? [0] : Array(Set([max(0, lead), 0]))
                for minutes in leads {
                    let fire = start.addingTimeInterval(-Double(minutes) * 60)
                    guard fire > now else { continue }
                    let content = NotificationTemplates.slot(slot, lead: minutes, db: db, day: day)
                    let id = prefix + slot.id.uuidString + "." + Database.key(day, calendar) + ".m" + String(minutes)
                    rows.append(Pending(id:id, date:fire, title:content.title, body:content.body, slot:slot, route:content.route))
                }
            }
        }
        // Foto de acompanhamento vencida ou próxima.
        let dues=Care.photoKinds.compactMap{db.care.photoDue($0)}
        if let due=dues.min(),let at=calendar.date(bySettingHour:10,minute:0,second:0,of:max(due,now)),at>now {
            rows.append(Pending(id:prefix+"photo",date:at,title:"Seu acompanhamento está disponível",body:"Registre suas novas fotos de evolução.",slot:nil,route:"fotos"))
        }
        rows += NotificationTemplates.extras(db, now:now, calendar:calendar)
        rows = rows.filter { !NotificationTemplates.quiet($0.date, calendar:calendar) }
        return rows.sorted{$0.date<$1.date}
    }

    /// Recria as notificações do plano. Lembretes criados manualmente (outros prefixos) são preservados.
    static func refresh(_ db:Database) async {
        let center=UNUserNotificationCenter.current()
        let settings=await center.notificationSettings()
        let pending=await center.pendingNotificationRequests()
        let mine=pending.map(\.identifier).filter{$0.hasPrefix(prefix)}
        center.removePendingNotificationRequests(withIdentifiers:mine)
        // Remove o formato antigo (um pedido repetido por dia da semana).
        let legacy=pending.map(\.identifier).filter{id in db.slots.contains{id.hasPrefix($0.id.uuidString)}}
        center.removePendingNotificationRequests(withIdentifiers:legacy)
        guard [.authorized,.provisional,.ephemeral].contains(settings.authorizationStatus) else{return}
        let others=pending.count-mine.count-legacy.count
        let room=max(0,min(budget,62-others))
        for row in upcoming(db,from:.now).prefix(room) {
            let content=UNMutableNotificationContent()
            content.title=row.title
            content.body=row.body
            content.sound = .default
            content.userInfo=["route":row.route]
            if let slot=row.slot {
                content.userInfo=["slot":slot.id.uuidString,"route":row.route]
                if habit(for:slot.title,in:db) != nil { content.categoryIdentifier=slotCategory }
            }
            if let c=row.category { content.categoryIdentifier=c }
            if row.route=="checkin", let a=LionArt.attachment() { content.attachments=[a] }
            if !NotificationTemplates.sound { content.sound=nil }
            content.threadIdentifier="mdl.plan"
            let parts=Calendar.current.dateComponents([.year,.month,.day,.hour,.minute],from:row.date)
            try? await center.add(UNNotificationRequest(identifier:row.id,content:content,trigger:UNCalendarNotificationTrigger(dateMatching:parts,repeats:false)))
        }
    }

    /// Aviso imediato (ex.: limite de café).
    static func notifyNow(_ title:String,_ body:String="") {
        let content=UNMutableNotificationContent();content.title=title;content.body=body;content.sound = .default
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier:"alert."+UUID().uuidString,content:content,trigger:nil))
    }

    static func snoozeAgain(_ request:UNNotificationRequest) {
        let content=(request.content.mutableCopy() as? UNMutableNotificationContent) ?? UNMutableNotificationContent()
        content.body="Adiado · "+request.content.title
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier:"snooze."+UUID().uuidString,content:content,trigger:UNTimeIntervalNotificationTrigger(timeInterval:600,repeats:false)))
    }
}

/// Recebe toques e ações das notificações e mostra banners com o app aberto.
/// Usa as versões com completionHandler: as versões async numa classe @MainActor derrubam o app
/// quando o iOS chama o delegate fora da thread principal (ao tocar na notificação com o app fechado).
final class NotificationHandler: NSObject, UNUserNotificationCenterDelegate {
    static let shared=NotificationHandler()
    weak var store:Store?

    func userNotificationCenter(_ center:UNUserNotificationCenter,willPresent notification:UNNotification,withCompletionHandler completionHandler:@escaping (UNNotificationPresentationOptions)->Void) {
        DispatchQueue.main.async { MainActor.assumeIsolated { Inbox.shared.record(notification) } }
        completionHandler([.banner,.sound,.list])
    }
    func userNotificationCenter(_ center:UNUserNotificationCenter,didReceive response:UNNotificationResponse,withCompletionHandler completionHandler:@escaping ()->Void) {
        let request=response.notification.request
        let action=response.actionIdentifier
        let slotID=request.content.userInfo["slot"] as? String
        let route=request.content.userInfo["route"] as? String
        let notification=response.notification
        DispatchQueue.main.async {
            MainActor.assumeIsolated { Inbox.shared.record(notification); Inbox.shared.markRead(request.identifier) }
            switch action {
            case NotificationPlanner.snooze, NotificationPlanner.later: NotificationPlanner.snoozeAgain(request)
            case NotificationPlanner.done: MainActor.assumeIsolated { self.complete(slotID) }
            case NotificationPlanner.water: MainActor.assumeIsolated { self.addWater() }
            case NotificationPlanner.accept, NotificationPlanner.decline:
                let ok=action==NotificationPlanner.accept
                if let r=route, r.hasPrefix("invite:") {
                    let id=String(r.dropFirst(7))
                    Task { @MainActor in
                        let social=SocialStore.shared
                        if social.invites.first(where:{$0.id==id})==nil { await social.loadInvites() }
                        if let inv=social.invites.first(where:{$0.id==id}) { await social.respond(inv,accept:ok) }
                    }
                }
            default:
                // Toque na notificação: abre o app no lugar certo.
                MainActor.assumeIsolated { AppRouter.shared.open(route ?? (slotID != nil ? "hoje" : "hoje")) }
            }
            completionHandler()
        }
    }
    /// "Registrar 1 copo" direto da notificação.
    @MainActor private func addWater() {
        guard let store,let habit=store.db.day(.now).plan.first(where:{FoodSearch.normalize($0.role).contains("agua") && !$0.limit}) else{return}
        let key=Database.key(.now,.current)
        var day=store.db.day(.now)
        day.entries.append(Entry(habit:habit.id,time:.now,volumeML:store.db.profile.glass,loggedAt:.now))
        store.save{$0.days[key]=day}
    }
    @MainActor private func complete(_ slotID:String?) {
        guard let store,let slotID,let slot=store.db.slots.first(where:{$0.id.uuidString==slotID}),let habit=NotificationPlanner.habit(for:slot.title,in:store.db) else{return}
        let key=Database.key(.now,.current)
        var day=store.db.day(.now)
        guard day.plan.contains(where:{$0.id==habit.id}) else{return}
        day.entries.append(Entry(habit:habit.id,time:.now,loggedAt:.now))
        store.save{$0.days[key]=day}
    }
}

#if canImport(AlarmKit)
@available(iOS 26.0,*)
struct WakeAlarmMetadata: AlarmMetadata {}

/// Alarme de acordar repetido nos dias certos, pelo AlarmKit (toca com a tela bloqueada).
@available(iOS 26.0,*)
enum WakeAlarm {
    static let key="mdl.wakeAlarmIDs"
    static func weekday(_ d:Int)->Locale.Weekday {
        [.sunday,.monday,.tuesday,.wednesday,.thursday,.friday,.saturday][max(0,min(d-1,6))]
    }
    /// Recria os alarmes: acordar (se ativado) e toda atividade marcada como alarme.
    static func sync(_ db:Database) async throws {
        for raw in UserDefaults.standard.stringArray(forKey:key) ?? [] { if let id=UUID(uuidString:raw) { try? AlarmManager.shared.cancel(id:id) } }
        UserDefaults.standard.set([String](),forKey:key)
        let wanted=db.slots.filter{ $0.onlyDate == nil && (($0.title=="Água e cama" && db.notify?.wakeAlarm == true) || $0.alarm == true) }
        guard !wanted.isEmpty else{return}
        guard try await AlarmManager.shared.requestAuthorization() == .authorized else{return}
        var ids:[String]=[]
        for slot in wanted {
            let alert=AlarmPresentation.Alert(title:LocalizedStringResource(stringLiteral:slot.title=="Água e cama" ? "Acordar" : slot.title),stopButton:.init(text:"Parar",textColor:.white,systemImageName:"stop.fill"))
            let attributes=AlarmAttributes(presentation:AlarmPresentation(alert:alert),metadata:WakeAlarmMetadata(),tintColor:.green)
            let schedule=Alarm.Schedule.relative(.init(time:.init(hour:slot.start/60,minute:slot.start%60),repeats:.weekly(slot.days.sorted().map(weekday))))
            let id=UUID()
            _ = try await AlarmManager.shared.schedule(id:id,configuration:.alarm(schedule:schedule,attributes:attributes))
            ids.append(id.uuidString)
        }
        UserDefaults.standard.set(ids,forKey:key)
    }
}
#endif
