import SwiftUI

/// Para onde o app vai ao tocar numa notificação (aba e card a abrir).
@MainActor final class AppRouter: ObservableObject {
    static let shared = AppRouter()
    enum Tab: Hashable { case hoje, agenda, treino, nutricao, grupo }
    @Published var tab: Tab = .hoje
    @Published var invite: String?
    @Published var openRun = false
    @Published var openWorkout = false
    func open(_ route: String) {
        if route.hasPrefix("invite:") { tab = .hoje; invite = String(route.dropFirst(7)); return }
        switch route {
        case "run": tab = .treino; openRun = true
        case "treino", "descanso": tab = .treino; openWorkout = true
        case "agenda": tab = .agenda
        case "grupo", "feed": tab = .grupo
        case "nutricao": tab = .nutricao
        default: tab = .hoje
        }
    }
}
