import SwiftUI

/// Para onde o app vai ao tocar numa notificação (aba e card a abrir).
@MainActor final class AppRouter: ObservableObject {
    static let shared = AppRouter()
    enum Tab: Hashable { case hoje, agenda, treino, nutricao, grupo, assistente }
    @Published var tab: Tab = .hoje
    @Published var invite: String?
    @Published var openRun = false
    @Published var openWorkout = false
    @Published var openReading = false
    @Published var openReview = false
    @Published var openPhotos = false
    @Published var pendingOnly = false
    @Published var openCheckIn = false
    /// Links medellin://invites/{id}, medellin://workout, medellin://running, medellin://reading… (e mdl:// antigos).
    func open(url: URL) {
        guard ["medellin", "mdl"].contains(url.scheme ?? "") else { return }
        let host = url.host() ?? ""
        let parts = url.pathComponents.filter { $0 != "/" }
        let map = ["invites": "invite", "workout": "treino", "running": "run", "run": "run", "treino": "treino", "schedule": "agenda", "habits": "hoje",
                   "nutrition": "nutricao", "reading": "leitura", "hydration": "hoje", "ranking": "ranking", "feed": "feed", "profile": "grupo", "updates": "updates"]
        if host == "invites", let id = parts.first, id.count < 80 { open("invite:" + id); return }
        if host == "progress" { open(parts.first == "weekly-review" ? "avaliacao" : "fotos"); return }
        open(map[host] ?? host)
    }
    func open(_ route: String) {
        if route.hasPrefix("invite:") { tab = .hoje; invite = String(route.dropFirst(7)); return }
        switch route {
        case "run": tab = .treino; openRun = true
        case "treino", "descanso": tab = .treino; openWorkout = true
        case "agenda": tab = .agenda
        case "grupo", "feed": tab = .grupo
        case "nutricao": tab = .nutricao
        case "leitura": tab = .hoje; openReading = true
        case "pendentes": tab = .hoje; pendingOnly = true
        case "avaliacao": tab = .hoje; openReview = true
        case "checkin": tab = .hoje; openCheckIn = true
        case "assistente": tab = .assistente
        case "fotos": tab = .hoje; openPhotos = true
        case "ranking": tab = .grupo
        case "updates": tab = .hoje
        default: tab = .hoje
        }
    }
}
