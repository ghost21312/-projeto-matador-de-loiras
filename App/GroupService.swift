import SwiftUI
import UIKit

struct GroupInfo: Codable, Equatable { var id: String; var code: String; var name: String }
struct MemberProfile: Codable, Equatable, Identifiable { var id: String; var name: String; var color: String }
struct ScoreRow: Codable, Equatable { var user_id: String; var day: String; var points: Int; var possible: Int }
struct FeedPost: Codable, Equatable, Identifiable { var id: String; var user_id: String; var caption: String; var image_path: String; var created_at: String
    var date: Date? {
        let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f.date(from: created_at) ?? ISO8601DateFormatter().date(from: created_at)
    }
}

/// Cliente do servidor do grupo (Supabase: Auth anônimo + PostgREST + Storage).
@MainActor final class GroupService: ObservableObject {
    static let shared = GroupService()
    @Published private(set) var configured = false
    @Published private(set) var group: GroupInfo?
    @Published private(set) var members: [MemberProfile] = []
    @Published private(set) var scores: [ScoreRow] = []
    @Published private(set) var posts: [FeedPost] = []
    @Published var problem: String?
    @Published var busy = false
    private(set) var userID = UserDefaults.standard.string(forKey: "mdl.group.user")
    private var base: URL?
    private var key = ""
    private var access: (token: String, expires: Date)?
    private var images = NSCache<NSString, UIImage>()
    private var syncTask: Task<Void, Never>?

    var me: MemberProfile? { members.first { $0.id == userID } }

    func configure(_ config: RemoteConfig) {
        let url = UserDefaults.standard.string(forKey: "mdl.group.url").flatMap { $0.isEmpty ? nil : $0 } ?? config.supabaseURL
        let k = UserDefaults.standard.string(forKey: "mdl.group.key").flatMap { $0.isEmpty ? nil : $0 } ?? config.supabaseKey
        guard let url, let k, let parsed = URL(string: url), parsed.scheme == "https" else { configured = false; return }
        if base != parsed || key != k { access = nil }
        base = parsed; key = k; configured = true
        UserDefaults.standard.set(config.aiProxy == true, forKey: "mdl.ai.proxy")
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
    private func token() async throws -> String {
        if let access, access.expires > .now.addingTimeInterval(60) { return access.token }
        let refresh = Credential.get("sb.refresh")
        let body: [String: Any]
        let path: String
        if !refresh.isEmpty { path = "auth/v1/token?grant_type=refresh_token"; body = ["refresh_token": refresh] }
        else { path = "auth/v1/signup"; body = ["data": [String: String]()] }
        do {
            let data = try await raw(path, method: "POST", json: body, auth: false)
            return try storeSession(data)
        } catch where !refresh.isEmpty {
            _ = Credential.set("", "sb.refresh")
            let data = try await raw("auth/v1/signup", method: "POST", json: ["data": [String: String]()], auth: false)
            return try storeSession(data)
        }
    }
    private func storeSession(_ data: Data) throws -> String {
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let token = root["access_token"] as? String else { throw Failure.server(0, "Login anônimo indisponível. Ative 'anonymous sign-ins' no Supabase.") }
        let expires = Date.now.addingTimeInterval(TimeInterval(root["expires_in"] as? Int ?? 3600))
        access = (token, expires)
        if let refresh = root["refresh_token"] as? String { _ = Credential.set(refresh, "sb.refresh") }
        if let user = root["user"] as? [String: Any], let id = user["id"] as? String {
            if userID != id { userID = id; UserDefaults.standard.set(id, forKey: "mdl.group.user") }
        }
        return token
    }

    private func raw(_ path: String, method: String = "GET", json: Any? = nil, body: Data? = nil, contentType: String = "application/json",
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
    private func rest<T: Decodable>(_ path: String, _ type: T.Type) async throws -> T {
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
        let list = ids.compactMap { $0["user_id"] }.joined(separator: ",")
        let profiles = list.isEmpty ? [] : try await rest("profiles?select=id,name,color&id=in.(\(list))", [MemberProfile].self)
        let year = Calendar.current.date(byAdding: .day, value: -370, to: .now) ?? .now
        let since = Database.key(year, .current)
        let rows = try await rest("scores?select=user_id,day,points,possible&group_id=eq.\(group.id)&day=gte.\(since)&order=day.asc", [ScoreRow].self)
        let feed = try await rest("posts?select=id,user_id,caption,image_path,created_at&group_id=eq.\(group.id)&order=created_at.desc&limit=60", [FeedPost].self)
        withAnimation(.spring(duration: 0.4)) { members = profiles; scores = rows; posts = feed }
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
                let r = DailyScore.score(day: db.day(date), date: date, slots: db.slots)
                return ["group_id": group.id, "user_id": userID, "day": Database.key(date, cal), "points": r.points, "possible": r.possible]
            }
            guard !rows.isEmpty else { return }
            _ = try? await self.raw("rest/v1/scores", method: "POST", json: rows, headers: ["Prefer": "resolution=merge-duplicates,return=minimal"])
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
