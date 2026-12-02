import Foundation
import ActivityKit
import UserNotifications

/// Card ao vivo na tela de bloqueio / Ilha Dinâmica para treino e corrida.
/// Precisa da extensão de widgets no app. Sem ela (IPA sem extensões), o MDL usa notificações:
/// aviso no fim do descanso e a cada km da corrida.
@MainActor enum LiveSession {
    private static var current: Activity<LiveSessionAttributes>? {
        Activity<LiveSessionAttributes>.activities.first { $0.activityState == .active || $0.activityState == .stale }
    }
    /// A extensão de widgets está no app instalado (IPA com tela de bloqueio ao vivo)?
    static var extensionInstalled: Bool {
        FileManager.default.fileExists(atPath: Bundle.main.bundleURL.appending(path: "PlugIns/Widgets.appex").path)
    }
    nonisolated static var extensionInstalledAnywhere: Bool {
        FileManager.default.fileExists(atPath: Bundle.main.bundleURL.appending(path: "PlugIns/Widgets.appex").path)
    }
    static var available: Bool { extensionInstalled && ActivityAuthorizationInfo().areActivitiesEnabled }
    static var running: Bool { current != nil }

    static func start(kind: String, title: String, state: LiveSessionAttributes.ContentState) {
        guard available else { return }
        Task {
            for a in Activity<LiveSessionAttributes>.activities { await a.end(nil, dismissalPolicy: .immediate) }
            _ = try? Activity.request(attributes: LiveSessionAttributes(kind: kind, title: title),
                                      content: ActivityContent(state: state, staleDate: nil), pushType: nil)
        }
    }
    static func update(_ state: LiveSessionAttributes.ContentState, alert: String? = nil) {
        guard let a = current else { return }
        Task {
            let config = alert.map { AlertConfiguration(title: "MDL", body: LocalizedStringResource(stringLiteral: $0), sound: .default) }
            await a.update(ActivityContent(state: state, staleDate: nil), alertConfiguration: config)
        }
    }
    static func end() {
        Task { for a in Activity<LiveSessionAttributes>.activities { await a.end(nil, dismissalPolicy: .immediate) } }
    }

    /// Aviso por notificação (sem som) quando não há card ao vivo.
    static func notify(_ id: String, title: String, body: String, sound: Bool = false, route: String? = nil) {
        let content = UNMutableNotificationContent()
        content.title = title; content.body = body
        if let route { content.userInfo = ["route": route] }
        if sound { content.sound = .default }
        content.interruptionLevel = sound ? .timeSensitive : .passive
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: id, content: content, trigger: nil))
    }
}
