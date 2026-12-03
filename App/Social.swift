import SwiftUI
import CoreLocation
import UserNotifications

// MARK: - Dados sociais (Descobrir, seguir, estrelas, convites de corrida, corrida ao vivo, notícias)

struct RunInvite: Codable, Identifiable, Equatable {
    var id: String; var from_user: String; var to_user: String; var start_at: String
    var place: String; var lat: Double?; var lon: Double?; var status: String
    var kind: String? = nil; var detail: String? = nil; var message: String? = nil
    var isGym: Bool { kind == "gym" }
    var start: Date? {
        let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f.date(from: start_at) ?? ISO8601DateFormatter().date(from: start_at)
    }
}
struct LiveRun: Codable, Identifiable, Equatable {
    var user_id: String; var started_at: String; var updated_at: String; var distance: Double; var elapsed: Double; var paused: Bool
    var points: [[Double]]
    var id: String { user_id }
    var updated: Date? { ISO8601DateFormatter.flexible(updated_at) }
}
struct NewsItem: Codable, Identifiable, Equatable, Hashable {
    var title: String; var summary: String; var link: String; var image: String?; var source: String?; var date: String?; var topic: String
    var id: String { link }
}
struct NewsTopic: Codable, Equatable { var items: [NewsItem]; var fetched_at: String }
struct ArticleBody: Codable, Equatable { var lead: String; var paragraphs: [String]; var ok: Bool? }

extension ISO8601DateFormatter {
    static func flexible(_ s: String) -> Date? {
        let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f.date(from: s) ?? ISO8601DateFormatter().date(from: s)
    }
}

/// Estado social compartilhado (fica fora do GroupService para não pesar o ranking).
@MainActor final class SocialStore: ObservableObject {
    static let shared = SocialStore()
    @Published var following: Set<String> = []
    @Published var followers: [String: Int] = [:]
    @Published var stars: [String: Int] = [:]
    @Published var starredToday: Set<String> = []
    @Published var results: [MemberProfile] = []
    @Published var suggestions: [MemberProfile] = []
    @Published var friends: [MemberProfile] = []
    @Published var invites: [RunInvite] = []
    @Published var live: [LiveRun] = []
    @Published var news: [String: NewsTopic] = [:]
    @Published var newsLoading = false
    @Published var problem: String?
    var service: GroupService { .shared }
    private var known: [String: MemberProfile] = [:]

    func profile(_ id: String) -> MemberProfile? { service.members.first { $0.id == id } ?? known[id] }
    private func remember(_ list: [MemberProfile]) { for p in list { known[p.id] = p } }
    static let fields = "id,name,color,avatar_path,banner_path,bio,city,interests,handle,note"
    @Published var followingCount: [String: Int] = [:]

    // MARK: Perfis
    func search(_ text: String) async {
        let q = text.trimmingCharacters(in: .whitespaces)
        guard q.count >= 2, let safe = q.replacingOccurrences(of: "*", with: "").addingPercentEncoding(withAllowedCharacters: .alphanumerics) else { results = []; return }
        do {
            let list = try await service.rest("profiles?select=\(Self.fields)&or=(name.ilike.*\(safe)*,handle.ilike.*\(safe.replacingOccurrences(of: "%40", with: ""))*)&limit=30", [MemberProfile].self)
            remember(list); results = list.filter { $0.id != service.userID }
            await loadCounts(results.map(\.id))
        } catch { problem = error.localizedDescription }
    }
    /// Sugestões: mesma cidade primeiro, depois interesses (hábitos) em comum.
    func suggest(city: String?, interests: [String]) async {
        do {
            let list = try await service.rest("profiles?select=\(Self.fields)&public=eq.true&order=name.asc&limit=80", [MemberProfile].self)
            remember(list)
            let mine = Set(interests.map(FoodSearch.normalize))
            let c = city.map(FoodSearch.normalize)
            func score(_ p: MemberProfile) -> Int {
                var s = 0
                if let c, !c.isEmpty, p.city.map(FoodSearch.normalize) == c { s += 100 }
                s += Set((p.interests ?? []).map(FoodSearch.normalize)).intersection(mine).count * 10
                return s
            }
            suggestions = list.filter { $0.id != service.userID && !following.contains($0.id) }.sorted { score($0) > score($1) }.prefix(20).map { $0 }
            await loadCounts(suggestions.map(\.id))
        } catch { problem = error.localizedDescription }
    }
    func loadFollows() async {
        guard let me = service.userID else { return }
        struct F: Decodable { var follower: String; var followee: String }
        if let mine = try? await service.rest("follows?select=follower,followee&or=(follower.eq.\(me),followee.eq.\(me))", [F].self) {
            following = Set(mine.filter { $0.follower == me }.map(\.followee))
            let fans = Set(mine.filter { $0.followee == me }.map(\.follower))
            let mutual = following.intersection(fans)
            let ids = mutual.union(service.members.map(\.id)).subtracting([me])
            if !ids.isEmpty, let list = try? await service.rest("profiles?select=\(Self.fields)&id=in.(\(ids.joined(separator: ",")))", [MemberProfile].self) {
                remember(list); friends = list.sorted { $0.name < $1.name }
            }
        }
        await loadCounts([me] + Array(following))
    }
    func loadCounts(_ ids: [String]) async {
        let ids = Array(Set(ids)); guard !ids.isEmpty, let me = service.userID else { return }
        struct S: Decodable { var giver: String; var receiver: String; var day: String }
        struct F: Decodable { var followee: String }
        let list = ids.joined(separator: ",")
        if let s = try? await service.rest("stars?select=giver,receiver,day&receiver=in.(\(list))", [S].self) {
            for id in ids { stars[id] = s.filter { $0.receiver == id }.count }
            let today = Database.key(.now, .current)
            starredToday.formUnion(s.filter { $0.giver == me && $0.day == today }.map(\.receiver))
        }
        if let f = try? await service.rest("follows?select=followee&followee=in.(\(list))", [F].self) {
            for id in ids { followers[id] = f.filter { $0.followee == id }.count }
        }
        struct G: Decodable { var follower: String }
        if let g = try? await service.rest("follows?select=follower&follower=in.(\(list))", [G].self) {
            for id in ids { followingCount[id] = g.filter { $0.follower == id }.count }
        }
    }
    func toggleFollow(_ id: String) async {
        guard let me = service.userID else { return }
        do {
            if following.contains(id) {
                _ = try await service.raw("rest/v1/follows?follower=eq.\(me)&followee=eq.\(id)", method: "DELETE"); following.remove(id)
            } else {
                _ = try await service.raw("rest/v1/follows", method: "POST", json: ["follower": me, "followee": id], headers: ["Prefer": "resolution=ignore-duplicates,return=minimal"]); following.insert(id)
            }
            followers[id] = max(0, (followers[id] ?? 0) + (following.contains(id) ? 1 : -1))
            await loadFollows()
        } catch { problem = error.localizedDescription }
    }
    func star(_ id: String) async {
        guard let me = service.userID, !starredToday.contains(id) else { return }
        do {
            _ = try await service.raw("rest/v1/stars", method: "POST", json: ["giver": me, "receiver": id], headers: ["Prefer": "resolution=ignore-duplicates,return=minimal"])
            starredToday.insert(id); stars[id, default: 0] += 1
        } catch { problem = error.localizedDescription }
    }
    /// Cidade e interesses no perfil público (para sugestões).
    func publish(city: String?, interests: [String]) async {
        guard let me = service.userID, let profile = service.me else { return }
        var body: [String: Any] = ["id": me, "name": profile.name, "color": profile.color, "interests": Array(interests.prefix(20))]
        if let city, !city.isEmpty { body["city"] = String(city.prefix(60)) }
        _ = try? await service.raw("rest/v1/profiles", method: "POST", json: body, headers: ["Prefer": "resolution=merge-duplicates,return=minimal"])
    }

    // MARK: Convites de corrida
    func loadInvites() async {
        guard let me = service.userID else { return }
        let since = ISO8601DateFormatter().string(from: Date.now.addingTimeInterval(-6 * 3600))
        guard let list = try? await service.rest("run_invites?select=id,from_user,to_user,start_at,place,lat,lon,status,kind,detail,message&or=(from_user.eq.\(me),to_user.eq.\(me))&start_at=gte.\(since)&order=start_at.asc", [RunInvite].self) else { return }
        let ids = Set(list.flatMap { [$0.from_user, $0.to_user] }).filter { profile($0) == nil }
        if !ids.isEmpty, let p = try? await service.rest("profiles?select=\(Self.fields)&id=in.(\(ids.joined(separator: ",")))", [MemberProfile].self) { remember(p) }
        let old = Set(invites.map(\.id))
        invites = list
        // Convite novo para mim: notificação (o toque abre o card de aceitar/recusar).
        let seen = Set(UserDefaults.standard.stringArray(forKey: "mdl.invites.seen") ?? [])
        for i in list where !seen.contains(i.id) && !old.contains(i.id) {
            let who = profile(i.from_user)?.name.split(separator: " ").first.map(String.init) ?? "Um amigo"
            let when = i.start.map(Self.when) ?? ""
            let extra = [i.detail, i.place.isEmpty ? nil : i.place].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
            if i.to_user == me && i.status == "pending" {
                guard NotificationTemplates.allowed(.convites) else { continue }
                let title = i.isGym ? "\(who) te chamou para treinar!" : "\(who) te chamou para correr!"
                await notifyInvite(i, title: title, body: [when, extra, i.message].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
                Inbox.shared.add(id: "invite." + i.id, title: title, body: when + (extra.isEmpty ? "" : " · " + extra), route: "invite:\(i.id)")
            }
        }
        // Respostas aos meus convites.
        for i in list where i.from_user == me && ["accepted", "declined"].contains(i.status) {
            let key = "invite.\(i.id).\(i.status)"
            guard !seen.contains(key) else { continue }
            let who = profile(i.to_user)?.name.split(separator: " ").first.map(String.init) ?? "Seu amigo"
            let title = i.status == "accepted" ? "\(who) aceitou seu convite" : "\(who) recusou seu convite"
            let body = i.status == "accepted" ? (i.isGym ? "O treino" : "A corrida") + " de \(i.start.map(Self.when) ?? "") está confirmad\(i.isGym ? "o" : "a")." : "Que tal marcar outro horário?"
            if NotificationTemplates.allowed(.convites) { LiveSession.notify("mdl.answer.\(i.id)", title: title, body: body, sound: true, route: "invite:\(i.id)") }
            Inbox.shared.add(id: key, title: title, body: body, route: "invite:\(i.id)")
            UserDefaults.standard.set(Array((UserDefaults.standard.stringArray(forKey: "mdl.invites.seen") ?? []) + [key]).suffix(300).map { $0 }, forKey: "mdl.invites.seen")
        }
        // Cancelado pela outra pessoa: avisa (só convites que já conhecíamos).
        for i in list where i.status == "cancelled" && seen.contains(i.id) && !seen.contains("invite.\(i.id).cancelled") {
            let who = profile(i.from_user == me ? i.to_user : i.from_user)?.name.split(separator: " ").first.map(String.init) ?? "Seu amigo"
            let title = "\(who) cancelou \(i.isGym ? "o treino" : "a corrida")"
            let body = i.start.map(Self.when) ?? ""
            if NotificationTemplates.allowed(.convites) { LiveSession.notify("mdl.cancel.\(i.id)", title: title, body: body, sound: true, route: "invite:\(i.id)") }
            Inbox.shared.add(id: "invite.\(i.id).cancelled", title: title, body: body, route: "invite:\(i.id)")
            markSeen("invite.\(i.id).cancelled")
        }
        let stored = Set(UserDefaults.standard.stringArray(forKey: "mdl.invites.seen") ?? [])
        UserDefaults.standard.set(Array(stored.union(list.map(\.id)).suffix(300)), forKey: "mdl.invites.seen")
        RunMeetups.shared.sync(list.filter { $0.status == "accepted" }, me: me)
    }
    static func when(_ d: Date) -> String {
        let cal = Calendar.current
        let day = cal.isDateInToday(d) ? "Hoje" : cal.isDateInTomorrow(d) ? "Amanhã" : d.formatted(.dateTime.weekday(.wide)).capitalized
        return "\(day), às \(d.formatted(date: .omitted, time: .shortened))"
    }
    /// Notificação do convite com a foto do amigo (anexo da notificação).
    private func notifyInvite(_ i: RunInvite, title: String, body: String) async {
        let c = UNMutableNotificationContent()
        c.title = title; c.body = body; c.sound = NotificationTemplates.sound ? .default : nil
        c.interruptionLevel = .timeSensitive; c.categoryIdentifier = NotificationPlanner.inviteCategory
        c.threadIdentifier = "activity-invitations"; c.userInfo = ["route": "invite:\(i.id)"]
        if let path = profile(i.from_user)?.avatar_path, let data = await service.data(path) {
            let url = FileManager.default.temporaryDirectory.appending(path: "avatar-\(i.from_user).\(data.starts(with: [0x47, 0x49, 0x46]) ? "gif" : "jpg")")
            if (try? data.write(to: url)) != nil, let a = try? UNNotificationAttachment(identifier: "avatar", url: url) { c.attachments = [a] }
        }
        try? await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "mdl.invite.\(i.id)", content: c, trigger: nil))
    }
    func invite(_ people: [String], at date: Date, place: String, coordinate: CLLocationCoordinate2D?, kind: String = "run", detail: String = "", message: String = "") async throws {
        let iso = ISO8601DateFormatter().string(from: date)
        let rows: [[String: Any]] = people.map { p in
            var r: [String: Any] = ["to_user": p, "start_at": iso, "place": String(place.prefix(120)), "kind": kind]
            if !detail.isEmpty { r["detail"] = String(detail.prefix(120)) }
            if !message.isEmpty { r["message"] = String(message.prefix(200)) }
            if let c = coordinate { r["lat"] = c.latitude; r["lon"] = c.longitude }
            return r
        }
        _ = try await service.raw("rest/v1/run_invites", method: "POST", json: rows, headers: ["Prefer": "return=minimal"])
        await loadInvites()
    }
    /// Remetente cancela pendente; qualquer um dos dois cancela confirmado.
    func cancel(_ invite: RunInvite) async throws {
        guard let me = service.userID, me == invite.from_user || (invite.status == "accepted" && me == invite.to_user) else { throw URLError(.userAuthenticationRequired) }
        let path = "rest/v1/run_invites?id=eq.\(invite.id)&status=eq.\(invite.status)&select=id"
        let data = try await service.raw(path, method: "PATCH", json: ["status": "cancelled"], headers: ["Prefer": "return=representation"])
        invites.removeAll { $0.id == invite.id }
        markSeen("invite.\(invite.id).cancelled")
        await loadInvites()
        guard !(try JSONDecoder().decode([[String: String]].self, from: data)).isEmpty else { throw URLError(.resourceUnavailable) }
        RunMeetups.shared.sync(invites.filter { $0.status == "accepted" }, me: me)
    }
    private func markSeen(_ key: String) {
        let list = UserDefaults.standard.stringArray(forKey: "mdl.invites.seen") ?? []
        UserDefaults.standard.set(Array((list + [key]).suffix(300)), forKey: "mdl.invites.seen")
    }
    /// Cancela, exclui ou recusa conforme o papel e o estado.
    func remove(_ invite: RunInvite) async {
        if invite.status == "pending" && invite.to_user == service.userID { await respond(invite, accept: false) }
        else { try? await cancel(invite) }
    }
    func respond(_ invite: RunInvite, accept: Bool) async {
        _ = try? await service.raw("rest/v1/run_invites?id=eq.\(invite.id)&status=eq.pending&to_user=eq.\(invite.to_user)", method: "PATCH", json: ["status": accept ? "accepted" : "declined"], headers: ["Prefer": "return=minimal"])
        await loadInvites()
    }

    // MARK: Corrida ao vivo
    func upload(start: Date, distance: Double, elapsed: Double, paused: Bool, points: [RunPoint]) async {
        guard service.configured, let me = service.userID else { return }
        // Até ~400 pontos (o suficiente para desenhar o rastro).
        let step = max(1, points.count / 400)
        let slim = stride(from: 0, to: points.count, by: step).map { [points[$0].lat, points[$0].lon] } + (points.last.map { [[$0.lat, $0.lon]] } ?? [])
        let body: [String: Any] = ["user_id": me, "started_at": ISO8601DateFormatter().string(from: start), "updated_at": ISO8601DateFormatter().string(from: .now),
                                   "distance": distance, "elapsed": elapsed, "paused": paused, "points": slim]
        _ = try? await service.raw("rest/v1/live_runs", method: "POST", json: body, headers: ["Prefer": "resolution=merge-duplicates,return=minimal"])
    }
    func endLive() async {
        guard let me = service.userID else { return }
        _ = try? await service.raw("rest/v1/live_runs?user_id=eq.\(me)", method: "DELETE")
    }
    /// Amigos correndo agora (atualizados nos últimos 2 min).
    func loadLive() async {
        guard let me = service.userID else { return }
        let since = ISO8601DateFormatter().string(from: Date.now.addingTimeInterval(-120))
        if let list = try? await service.rest("live_runs?select=user_id,started_at,updated_at,distance,elapsed,paused,points&user_id=neq.\(me)&updated_at=gte.\(since)", [LiveRun].self) {
            live = list
            let ids = Set(list.map(\.user_id)).filter { profile($0) == nil }
            if !ids.isEmpty, let p = try? await service.rest("profiles?select=\(Self.fields)&id=in.(\(ids.joined(separator: ",")))", [MemberProfile].self) { remember(p) }
        }
    }

    // MARK: Notícias
    private var articles: [String: ArticleBody] = [:]
    /// Matéria resumida (o servidor lê o site e a IA escreve em formato de jornal; fica em cache).
    func article(_ item: NewsItem) async -> ArticleBody? {
        if let cached = articles[item.link] { return cached }
        guard let (url, headers) = try? await service.functionRequest("news") else { return nil }
        var r = URLRequest(url: url, timeoutInterval: 45); r.httpMethod = "POST"
        for (k, v) in headers { r.setValue(v, forHTTPHeaderField: k) }
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        r.httpBody = try? JSONSerialization.data(withJSONObject: ["article": item.link, "title": item.title])
        guard let (data, _) = try? await URLSession.shared.data(for: r), let body = try? JSONDecoder().decode(ArticleBody.self, from: data) else { return nil }
        articles[item.link] = body
        return body
    }
    func loadNews(city: String?) async {
        guard service.configured, !newsLoading else { return }
        newsLoading = true; defer { newsLoading = false }
        do {
            let (url, headers) = try await service.functionRequest("news")
            var r = URLRequest(url: url, timeoutInterval: 45); r.httpMethod = "POST"
            for (k, v) in headers { r.setValue(v, forHTTPHeaderField: k) }
            r.setValue("application/json", forHTTPHeaderField: "Content-Type")
            r.httpBody = try JSONSerialization.data(withJSONObject: ["city": city ?? ""])
            let (data, _) = try await URLSession.shared.data(for: r)
            let topics = try JSONDecoder().decode([String: NewsTopic].self, from: data)
            withAnimation(.spring(duration: 0.4)) { news = topics }
        } catch { problem = "Notícias indisponíveis agora." }
    }
}

/// Encontro da corrida em grupo: lembrete no horário e aviso ao chegar no local (geofence, funciona em segundo plano).
@MainActor final class RunMeetups: NSObject, CLLocationManagerDelegate {
    static let shared = RunMeetups()
    nonisolated static let timesKey = "mdl.meetupTimes"
    /// Há corrida/treino em grupo aceito a até 45 min deste horário?
    nonisolated static func covers(_ date: Date) -> Bool {
        let times = UserDefaults.standard.array(forKey: timesKey) as? [Double] ?? []
        return times.contains { abs($0 - date.timeIntervalSince1970) <= 45 * 60 }
    }
    private let manager = CLLocationManager()
    override init() { super.init(); manager.delegate = self }
    func sync(_ accepted: [RunInvite], me: String) {
        let upcoming = accepted.filter { ($0.start ?? .distantPast) > Date.now.addingTimeInterval(-3600) }
        for region in manager.monitoredRegions where region.identifier.hasPrefix("mdl.run.") && !upcoming.contains(where: { "mdl.run.\($0.id)" == region.identifier }) {
            manager.stopMonitoring(for: region)
        }
        let center = UNUserNotificationCenter.current()
        let keep = Set(upcoming.map { "mdl.meetup.\($0.id)." })
        center.getPendingNotificationRequests { reqs in
            let gone = reqs.map(\.identifier).filter { id in id.hasPrefix("mdl.meetup.") && !keep.contains { id.hasPrefix($0) } }
            if !gone.isEmpty { center.removePendingNotificationRequests(withIdentifiers: gone) }
        }
        UserDefaults.standard.set(upcoming.compactMap { $0.start?.timeIntervalSince1970 }, forKey: Self.timesKey)
        for i in upcoming {
            if let start = i.start, start > .now {
                for minutes in [10, 0] {
                    let delay = start.addingTimeInterval(Double(-60 * minutes)).timeIntervalSinceNow
                    guard delay > 0, NotificationTemplates.allowed(.convites) else { continue }
                    let c = UNMutableNotificationContent()
                    let activity = i.isGym ? "Treino" : "Corrida"
                    c.title = minutes == 0 ? "\(activity) agora" : "Não esqueça: \(activity.lowercased()) em grupo"
                    if minutes > 0 { c.subtitle = "Faltam \(minutes) min" }
                    c.body = [i.place, i.detail ?? ""].filter { !$0.isEmpty }.joined(separator: " · ")
                    c.sound = .default
                    c.userInfo = ["route": "invite:\(i.id)"]
                    center.add(UNNotificationRequest(identifier: "mdl.meetup.\(i.id).\(minutes)", content: c, trigger: UNTimeIntervalNotificationTrigger(timeInterval: delay, repeats: false)))
                }
            }
            if let lat = i.lat, let lon = i.lon, CLLocationManager.isMonitoringAvailable(for: CLCircularRegion.self) {
                if manager.authorizationStatus == .authorizedWhenInUse { manager.requestAlwaysAuthorization() }
                let region = CLCircularRegion(center: CLLocationCoordinate2D(latitude: lat, longitude: lon), radius: 150, identifier: "mdl.run.\(i.id)")
                region.notifyOnEntry = true; region.notifyOnExit = false
                manager.startMonitoring(for: region)
            }
        }
    }
    nonisolated func locationManager(_ manager: CLLocationManager, didEnterRegion region: CLRegion) {
        guard region.identifier.hasPrefix("mdl.run.") else { return }
        Task { @MainActor in
            LiveSession.notify("mdl.arrived.\(region.identifier)", title: "Você chegou ao local da corrida", body: "Tudo certo para começar? Toque para abrir a corrida.", sound: true, route: "run")
        }
    }
}
