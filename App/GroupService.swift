import SwiftUI
import UIKit

struct GroupInfo: Codable, Equatable { var id: String; var code: String; var name: String }
struct MemberProfile: Codable, Equatable, Identifiable, Hashable { var id: String; var name: String; var color: String
    var city: String? = nil; var interests: [String]? = nil; var handle: String? = nil; var note: String? = nil
    var avatar_path: String?; var banner_path: String?; var bio: String? }
struct DailyStatus: Codable, Equatable { var user_id: String; var day: String; var points: Int; var done: [String]; var workout: String? }
struct ScoreRow: Codable, Equatable { var user_id: String; var day: String; var points: Int; var possible: Int }
struct FeedPost: Codable, Equatable, Identifiable { var id: String; var user_id: String; var caption: String; var image_path: String; var created_at: String
    var date: Date? {
        let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f.date(from: created_at) ?? ISO8601DateFormatter().date(from: created_at)
    }
}

/// Treino publicado no grupo para os outros copiarem.
struct SharedPlan: Codable, Equatable, Identifiable {
    var id: String; var user_id: String; var name: String; var days: Int; var routines: [Routine]; var created_at: String
}

/// Cliente do servidor do grupo (Supabase: Auth anônimo + PostgREST + Storage).
@MainActor final class GroupService: ObservableObject {
    static let shared = GroupService()
    @Published private(set) var configured = false
    @Published private(set) var group: GroupInfo?
    @Published private(set) var members: [MemberProfile] = []
    @Published private(set) var scores: [ScoreRow] = []
    @Published private(set) var posts: [FeedPost] = []
    @Published private(set) var statuses: [DailyStatus] = []
    @Published private(set) var plans: [SharedPlan] = []
    private var media = NSCache<NSString, NSData>()
    @Published var problem: String?
    @Published var busy = false
    private(set) var userID = UserDefaults.standard.string(forKey: "mdl.group.user")
    private var base: URL?
    private var key = ""
    private var access: (token: String, expires: Date)?
    private var images = NSCache<NSString, UIImage>()
    private var syncTask: Task<Void, Never>?

    var me: MemberProfile? { members.first { $0.id == userID } }

    /// Depois de restaurar um backup de outra instalação: volta a ser a mesma pessoa no grupo.
    func adoptRestoredSession() {
        access = nil
        userID = UserDefaults.standard.string(forKey: "mdl.group.user")
        if let data = UserDefaults.standard.data(forKey: "mdl.group.info") { group = try? JSONDecoder().decode(GroupInfo.self, from: data) }
        Task { try? await refresh() }
    }
    func configure(_ config: RemoteConfig) {
        let url = UserDefaults.standard.string(forKey: "mdl.group.url").flatMap { $0.isEmpty ? nil : $0 } ?? config.supabaseURL
        let k = UserDefaults.standard.string(forKey: "mdl.group.key").flatMap { $0.isEmpty ? nil : $0 } ?? config.supabaseKey
        guard let url, let k, let parsed = URL(string: url), parsed.scheme == "https" else { configured = false; return }
        if base != parsed || key != k { access = nil }
        base = parsed; key = k; configured = true
        UserDefaults.standard.set(config.aiProxy == true, forKey: "mdl.ai.proxy")
        if let spotify = config.spotifyClientID { UserDefaults.standard.set(spotify, forKey: "mdl.spotify.remoteClient") }
        if group == nil, let data = UserDefaults.standard.data(forKey: "mdl.group.info") { group = try? JSONDecoder().decode(GroupInfo.self, from: data) }
    }

    enum Failure: LocalizedError {
        case notConfigured, server(Int, String)
        var errorDescription: String? {
            switch self {
            case .notConfigured: "O servidor do grupo ainda não foi configurado."
            case .server(let code, let message): message.isEmpty ? "O servidor respondeu com erro \(code)." : message
            }
        }
    }

    // MARK: Sessão
    func token() async throws -> String {
        if let access, access.expires > .now.addingTimeInterval(60) { return access.token }
        let refresh = SessionStore.refresh
        // Já existe um usuário neste aparelho: nunca cria outro sozinho (isso tirava a pessoa do grupo).
        // Sem o token (app reassinado, chaveiro trancado), pede para entrar de novo.
        if refresh.isEmpty, userID != nil { throw Failure.server(401, "Sua sessão expirou. Entre na sua conta em Configurações → Conta.") }
        if refresh.isEmpty {
            let data = try await raw("auth/v1/signup", method: "POST", json: ["data": [String: String]()], auth: false)
            return try storeSession(data)
        }
        do {
            let data = try await raw("auth/v1/token?grant_type=refresh_token", method: "POST", json: ["refresh_token": refresh], auth: false)
            return try storeSession(data)
        } catch Failure.server(let code, let message) where code == 400 || code == 401 {
            // Token recusado pelo servidor (não é falta de internet): mantém o usuário e pede login.
            sessionExpired = true
            throw Failure.server(401, message.isEmpty ? "Sua sessão expirou. Entre na sua conta em Configurações → Conta." : message)
        }
    }
    /// O servidor recusou a sessão salva: o app mostra o aviso para entrar de novo.
    @Published var sessionExpired = false
    /// Este aparelho está num login que não faz parte do grupo salvo.
    @Published var outsideGroup = false
    /// A sessão atual é anônima (sem usuário e senha), lida do próprio token.
    var anonymousSession: Bool {
        guard let token = access?.token else { return false }
        let pieces = token.split(separator: ".")
        guard pieces.count == 3 else { return false }
        var part = String(pieces[1]).replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while part.count % 4 != 0 { part += "=" }
        guard let data = Data(base64Encoded: part), let claims = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return false }
        return claims["is_anonymous"] as? Bool ?? false
    }
    /// Entra numa conta com usuário e senha (mesmo id em qualquer instalação).
    func signIn(email: String, password: String) async throws {
        do {
            let data = try await raw("auth/v1/token?grant_type=password", method: "POST", json: ["email": email, "password": password], auth: false)
            _ = try storeSession(data)
        } catch Failure.server(let code, _) where code == 400 {
            throw Failure.server(400, "Usuário ou senha incorretos.")
        }
    }
    /// Sessão atual (para não ser trocada por uma antiga ao restaurar um backup).
    var refreshToken: String { SessionStore.refresh }
    func keepSession(refresh: String, user: String?) {
        if !refresh.isEmpty { SessionStore.refresh = refresh }
        if let user { userID = user; UserDefaults.standard.set(user, forKey: "mdl.group.user") }
        access = nil
    }
    private func storeSession(_ data: Data) throws -> String {
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let token = root["access_token"] as? String else { throw Failure.server(0, "Login anônimo indisponível. Ative 'anonymous sign-ins' no Supabase.") }
        let expires = Date.now.addingTimeInterval(TimeInterval(root["expires_in"] as? Int ?? 3600))
        access = (token, expires)
        if let refresh = root["refresh_token"] as? String { SessionStore.refresh = refresh; sessionExpired = false }
        if let user = root["user"] as? [String: Any], let id = user["id"] as? String {
            if userID != id { userID = id; UserDefaults.standard.set(id, forKey: "mdl.group.user") }
        }
        return token
    }

    func raw(_ path: String, method: String = "GET", json: Any? = nil, body: Data? = nil, contentType: String = "application/json",
                     headers: [String: String] = [:], auth: Bool = true) async throws -> Data {
        guard let base else { throw Failure.notConfigured }
        guard let url = URL(string: path, relativeTo: base) else { throw Failure.server(0, "Endereço inválido.") }
        var request = URLRequest(url: url.absoluteURL, timeoutInterval: 30)
        request.httpMethod = method
        request.setValue(key, forHTTPHeaderField: "apikey")
        request.setValue(contentType, forHTTPHeaderField: "Content-Type")
        if auth { request.setValue("Bearer " + (try await token()), forHTTPHeaderField: "Authorization") }
        for (k, v) in headers { request.setValue(v, forHTTPHeaderField: k) }
        if let json { request.httpBody = try JSONSerialization.data(withJSONObject: json) } else { request.httpBody = body }
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            let message = (try? JSONSerialization.jsonObject(with: data) as? [String: Any]).flatMap { $0["message"] as? String ?? $0["msg"] as? String } ?? ""
            throw Failure.server(status, message)
        }
        return data
    }
    func rest<T: Decodable>(_ path: String, _ type: T.Type) async throws -> T {
        try JSONDecoder().decode(T.self, from: try await raw("rest/v1/" + path))
    }

    /// Endereço e cabeçalhos para chamar uma função do servidor como o usuário logado.
    func functionRequest(_ name: String) async throws -> (URL, [String: String]) {
        guard let base, let url = URL(string: "functions/v1/" + name, relativeTo: base)?.absoluteURL else { throw Failure.notConfigured }
        return (url, ["apikey": key, "Authorization": "Bearer " + (try await token())])
    }

    // MARK: Ações
    func run(_ work: @escaping () async throws -> Void) async {
        busy = true; problem = nil
        defer { busy = false }
        do { try await work() } catch { problem = error.localizedDescription }
    }

    func saveProfile(name: String, color: String) async throws {
        _ = try await token()
        guard let userID else { return }
        _ = try await raw("rest/v1/profiles", method: "POST", json: ["id": userID, "name": name, "color": color],
                          headers: ["Prefer": "resolution=merge-duplicates,return=minimal"])
        UserDefaults.standard.set(name, forKey: "mdl.group.name")
    }
    func createGroup(_ name: String) async throws {
        let data = try await raw("rest/v1/rpc/create_group", method: "POST", json: ["group_name": name])
        try setGroup(JSONDecoder().decode(GroupInfo.self, from: data))
        try await refresh()
    }
    func join(_ code: String) async throws {
        let data = try await raw("rest/v1/rpc/join_group", method: "POST", json: ["group_code": code])
        try setGroup(JSONDecoder().decode(GroupInfo.self, from: data))
        try await refresh()
    }
    func leave() async throws {
        guard let group, let userID else { return }
        _ = try await raw("rest/v1/members?group_id=eq.\(group.id)&user_id=eq.\(userID)", method: "DELETE")
        self.group = nil; members = []; scores = []; posts = []
        UserDefaults.standard.removeObject(forKey: "mdl.group.info")
    }
    private func setGroup(_ g: GroupInfo) throws {
        group = g
        UserDefaults.standard.set(try JSONEncoder().encode(g), forKey: "mdl.group.info")
    }

    /// Carrega membros, pontos do ano e o feed.
    func refresh() async throws {
        guard configured, let group else { return }
        let ids: [[String: String]] = try await rest("members?select=user_id&group_id=eq.\(group.id)", [[String: String]].self)
        let memberIDs = ids.compactMap { $0["user_id"] }
        // O grupo salvo existe, mas este login não é membro (sessão trocada ao reinstalar): avisa em vez de mostrar vazio.
        outsideGroup = !memberIDs.contains(userID ?? "")
        let list = memberIDs.joined(separator: ",")
        let profiles = list.isEmpty ? [] : try await rest("profiles?select=id,name,color,avatar_path,banner_path,bio,handle,note&id=in.(\(list))", [MemberProfile].self)
        let year = Calendar.current.date(byAdding: .day, value: -370, to: .now) ?? .now
        let since = Database.key(year, .current)
        let rows = try await rest("scores?select=user_id,day,points,possible&group_id=eq.\(group.id)&day=gte.\(since)&order=day.asc", [ScoreRow].self)
        let feed = try await rest("posts?select=id,user_id,caption,image_path,created_at&group_id=eq.\(group.id)&order=created_at.desc&limit=60", [FeedPost].self)
        let weekAgo = Database.key(Calendar.current.date(byAdding: .day, value: -7, to: .now) ?? .now, .current)
        let status = (try? await rest("daily_status?select=user_id,day,points,done,workout&group_id=eq.\(group.id)&day=gte.\(weekAgo)", [DailyStatus].self)) ?? []
        let shared = (try? await rest("shared_plans?select=id,user_id,name,days,routines,created_at&group_id=eq.\(group.id)&order=created_at.desc&limit=40", [SharedPlan].self)) ?? plans
        withAnimation(.spring(duration: 0.4)) { members = profiles; scores = rows; posts = feed; statuses = status; plans = shared }
    }

    /// Publica (ou atualiza, se já houver um com o mesmo nome) o treino no grupo.
    func share(name: String, days: Int, routines: [Routine]) async throws {
        guard let group, let userID else { throw Failure.notConfigured }
        let json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(routines))
        if let old = plans.first(where: { $0.user_id == userID && $0.name == name }) {
            _ = try await raw("rest/v1/shared_plans?id=eq.\(old.id)", method: "PATCH", json: ["days": days, "routines": json], headers: ["Prefer": "return=minimal"])
        } else {
            _ = try await raw("rest/v1/shared_plans", method: "POST", json: ["group_id": group.id, "user_id": userID, "name": name, "days": days, "routines": json],
                              headers: ["Prefer": "return=minimal"])
        }
        try await refresh()
    }
    func deletePlan(_ plan: SharedPlan) async throws {
        _ = try await raw("rest/v1/shared_plans?id=eq.\(plan.id)", method: "DELETE")
        try await refresh()
    }

    /// Envia os pontos de hoje e dos dois dias anteriores (que ainda podem mudar até o prazo).
    func scheduleSync(_ db: Database) {
        guard configured, group != nil, db.first != nil else { return }
        syncTask?.cancel()
        syncTask = Task {
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled, let group = self.group, let userID = self.userID else { return }
            let cal = Calendar.current
            let rows: [[String: Any]] = (0..<3).compactMap { back in
                guard let date = cal.date(byAdding: .day, value: -back, to: .now), cal.startOfDay(for: date) >= cal.startOfDay(for: db.first ?? .now) else { return nil }
                let r = DailyScore.score(day: db.day(date), date: date, slots: db.slots, rules: .competition)
                let total = min(120, r.points + LifeAreas.bonus(db.extras ?? [], on: date))
                return ["group_id": group.id, "user_id": userID, "day": Database.key(date, cal), "points": total, "possible": r.possible]
            }
            guard !rows.isEmpty else { return }
            _ = try? await self.raw("rest/v1/scores", method: "POST", json: rows, headers: ["Prefer": "resolution=merge-duplicates,return=minimal"])
            // Status de hoje para o perfil: o que já foi feito e o treino.
            let today = db.day(.now)
            let done = today.plan.filter { !$0.limit && today.count($0) >= today.target($0) }.map(\.name)
            let workout = db.training?.workouts.last { Calendar.current.isDateInToday($0.start) }.map { "\($0.routine) · \($0.doneSets) séries" }
            let status: [String: Any] = ["group_id": group.id, "user_id": userID, "day": Database.key(.now, cal),
                                         "points": min(120, DailyScore.score(day: today, date: .now, slots: db.slots, rules: .competition).points + LifeAreas.bonus(db.extras ?? [], on: .now)), "done": done + (db.extras ?? []).filter { Calendar.current.isDateInToday($0.date) }.map { "Extra: " + $0.title }, "workout": workout.map { $0 as Any } ?? NSNull()]
            _ = try? await self.raw("rest/v1/daily_status", method: "POST", json: [status], headers: ["Prefer": "resolution=merge-duplicates,return=minimal"])
            try? await self.refresh()
        }
    }

    func post(_ image: UIImage, caption: String) async throws {
        guard let group, let userID else { throw Failure.notConfigured }
        let name = "\(group.id)/\(userID)-\(UUID().uuidString).jpg"
        let scale = min(1, 1400 / max(image.size.width, image.size.height))
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let format = UIGraphicsImageRendererFormat(); format.scale = 1
        let jpg = UIGraphicsImageRenderer(size: size, format: format).jpegData(withCompressionQuality: 0.78) { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
        _ = try await raw("storage/v1/object/feed/" + name, method: "POST", body: jpg, contentType: "image/jpeg")
        _ = try await raw("rest/v1/posts", method: "POST", json: ["group_id": group.id, "user_id": userID, "caption": caption, "image_path": name],
                          headers: ["Prefer": "return=minimal"])
        try await refresh()
    }
    func delete(_ post: FeedPost) async throws {
        _ = try await raw("rest/v1/posts?id=eq.\(post.id)", method: "DELETE")
        _ = try? await raw("storage/v1/object/feed/" + post.image_path, method: "DELETE")
        try await refresh()
    }
    /// Bytes originais (mantém GIF animado).
    func data(_ path: String) async -> Data? {
        if let cached = media.object(forKey: path as NSString) { return cached as Data }
        guard let data = try? await raw("storage/v1/object/authenticated/feed/" + path) else { return nil }
        media.setObject(data as NSData, forKey: path as NSString)
        return data
    }
    /// Troca foto ou banner do perfil (imagem ou GIF).
    func uploadProfile(_ data: Data, kind: String) async throws {
        guard let group, let userID, let me else { throw Failure.notConfigured }
        let gif = data.starts(with: [0x47, 0x49, 0x46])
        var body = data
        if !gif, let image = UIImage(data: data) {
            let limit: CGFloat = kind == "banner" ? 1600 : 800
            let scale = min(1, limit / max(image.size.width, image.size.height))
            let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
            let format = UIGraphicsImageRendererFormat(); format.scale = 1
            body = UIGraphicsImageRenderer(size: size, format: format).jpegData(withCompressionQuality: 0.8) { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
        }
        guard body.count < 8_000_000 else { throw Failure.server(413, "Arquivo grande demais (máx. 8 MB).") }
        let path = "\(group.id)/perfil/\(userID)-\(kind)-\(UUID().uuidString.prefix(6)).\(gif ? "gif" : "jpg")"
        _ = try await raw("storage/v1/object/feed/" + path, method: "POST", body: body, contentType: gif ? "image/gif" : "image/jpeg")
        var fields: [String: Any] = ["id": userID, "name": me.name, "color": me.color]
        fields[kind == "banner" ? "banner_path" : "avatar_path"] = path
        _ = try await raw("rest/v1/profiles", method: "POST", json: fields, headers: ["Prefer": "resolution=merge-duplicates,return=minimal"])
        if let old = kind == "banner" ? me.banner_path : me.avatar_path { _ = try? await raw("storage/v1/object/feed/" + old, method: "DELETE") }
        try await refresh()
    }
    /// Nome personalizado, @tag, bio e recado do perfil.
    func saveProfileCard(name: String, handle: String, bio: String, note: String) async throws {
        guard let userID, let me else { return }
        let tag = handle.lowercased().filter { $0.isLetter || $0.isNumber || $0 == "." || $0 == "_" }
        var body: [String: Any] = ["id": userID, "name": String(name.prefix(40)), "color": me.color, "bio": String(bio.prefix(160)), "note": String(note.prefix(40))]
        body["handle"] = tag.count >= 3 ? String(tag.prefix(24)) : NSNull()
        do { _ = try await raw("rest/v1/profiles", method: "POST", json: body, headers: ["Prefer": "resolution=merge-duplicates,return=minimal"]) }
        catch Failure.server(409, _) { throw Failure.server(409, "Essa @tag já é de outra pessoa.") }
        try await refresh()
    }
    func saveBio(_ bio: String) async throws {
        guard let userID, let me else { return }
        _ = try await raw("rest/v1/profiles", method: "POST", json: ["id": userID, "name": me.name, "color": me.color, "bio": String(bio.prefix(160))],
                          headers: ["Prefer": "resolution=merge-duplicates,return=minimal"])
        try await refresh()
    }
    func status(of member: String, on day: String = Database.key(.now, .current)) -> DailyStatus? {
        statuses.first { $0.user_id == member && $0.day == day }
    }

    func image(_ path: String) async -> UIImage? {
        if let cached = images.object(forKey: path as NSString) { return cached }
        guard let data = try? await raw("storage/v1/object/authenticated/feed/" + path), let image = UIImage(data: data) else { return nil }
        images.setObject(image, forKey: path as NSString)
        return image
    }

    // MARK: Ranking
    func points(on day: String) -> [(MemberProfile, Int)] {
        members.map { m in (m, scores.first { $0.user_id == m.id && $0.day == day }?.points ?? 0) }.sorted { $0.1 > $1.1 }
    }
    func weekTotals(containing date: Date) -> [(MemberProfile, Int)] {
        let days = Set(DailyScore.week(containing: date).map { Database.key($0, .current) })
        return members.map { m in (m, scores.filter { $0.user_id == m.id && days.contains($0.day) }.map(\.points).reduce(0, +)) }.sorted { $0.1 > $1.1 }
    }
    /// Vitórias semanais por pessoa no último ano (semanas já encerradas).
    func wins() -> [(MemberProfile, Int)] {
        let cal = Calendar.current
        var weeks: [String: [String: Int]] = [:]
        for row in scores {
            guard let date = LeagueEngine.date(row.day, cal), let first = DailyScore.week(containing: date, calendar: cal).first else { continue }
            weeks[Database.key(first, cal), default: [:]][row.user_id, default: 0] += row.points
        }
        let current = DailyScore.week(containing: .now, calendar: cal).first.map { Database.key($0, cal) }
        var tally: [String: Int] = [:]
        for (week, totals) in weeks where week != current { for w in DailyScore.winners(totals) { tally[w, default: 0] += 1 } }
        return members.map { ($0, tally[$0.id] ?? 0) }.sorted { $0.1 > $1.1 }
    }
}

extension Color {
    init(hex: String) {
        let v = UInt64(hex.trimmingCharacters(in: CharacterSet(charactersIn: "#")), radix: 16) ?? 0x4ABF6B
        self.init(red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255, blue: Double(v & 0xFF) / 255)
    }
}


/// Token de sessão do servidor: no Chaveiro (disponível com a tela bloqueada, após o primeiro desbloqueio)
/// e uma cópia protegida no app, para não se perder quando o app é reinstalado/reassinado por cima.
enum SessionStore {
    private static var file: URL { URL.applicationSupportDirectory.appending(path: "sessao.dat") }
    static var refresh: String {
        get {
            let k = Credential.get("sb.refresh")
            if !k.isEmpty { return k }
            guard let data = try? Data(contentsOf: file) else { return "" }
            let t = String(decoding: data, as: UTF8.self)
            if !t.isEmpty { _ = Credential.set(t, "sb.refresh") }
            return t
        }
        set {
            _ = Credential.set(newValue, "sb.refresh")
            try? FileManager.default.createDirectory(at: URL.applicationSupportDirectory, withIntermediateDirectories: true)
            if newValue.isEmpty { try? FileManager.default.removeItem(at: file) }
            else { try? Data(newValue.utf8).write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication]) }
        }
    }
}
