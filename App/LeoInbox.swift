import Foundation
import UserNotifications

/// Ajustes enviados para a conta (tabela leo_inbox, só o dono lê): o app aplica sozinho ao abrir,
/// marca como aplicado e devolve como a rotina ficou (para conferir de fora).
@MainActor enum LeoInbox {
    private struct Row: Decodable {
        var id: Int
        var proposals: [AssistantProposal]
        var note: String?
    }
    private static var running = false

    static func check(_ store: Store) async {
        let service = GroupService.shared
        guard !running, !Store.uiTesting, service.configured, service.userID != nil, store.db.first != nil else { return }
        running = true; defer { running = false }
        guard let data = try? await service.raw("rest/v1/leo_inbox?select=id,proposals,note&applied_at=is.null&order=id.asc"),
              let rows = try? JSONDecoder().decode([Row].self, from: data), !rows.isEmpty else { return }
        for row in rows {
            var missing: [String] = []
            for p in row.proposals { missing += ProposalApplier.apply(p, store: store) }
            let iso = ISO8601DateFormatter().string(from: .now)
            _ = try? await service.raw("rest/v1/leo_inbox?id=eq.\(row.id)", method: "PATCH",
                                       json: ["applied_at": iso, "result": ["missing": missing, "state": snapshot(store.db)]],
                                       headers: ["Prefer": "return=minimal"])
            notify(row.note ?? "Sua rotina foi atualizada. Confere em Hoje e na Agenda.")
        }
        store.replan(immediately: true)
    }

    /// Como a rotina ficou: horários, hábitos e treino.
    static func snapshot(_ db: Database) -> [String: Any] {
        let slots = db.slots.filter { $0.onlyDate == nil }.sorted { $0.start < $1.start }
            .map { ["title": $0.title, "start": $0.start, "duration": $0.duration, "days": $0.days] as [String: Any] }
        let habits = db.habits.map { ["name": $0.name, "goal": $0.goal, "unit": $0.unit, "enabled": $0.enabled, "days": $0.weekdays] as [String: Any] }
        var plan: [String: Any] = [:]
        if let p = db.lifePlan {
            plan = ["wake": p.wake, "sleep": p.sleep,
                    "meals": p.meals.map { ["title": $0.title, "start": $0.start, "duration": $0.duration, "days": $0.days] as [String: Any] },
                    "activities": p.activities.map { ["title": $0.title, "start": $0.start, "duration": $0.duration, "days": $0.days] as [String: Any] }]
        }
        return ["slots": slots, "habits": habits, "plan": plan, "split": db.training?.split ?? ""]
    }

    private static func notify(_ text: String) {
        let c = UNMutableNotificationContent()
        c.title = "Leo"; c.body = text; c.sound = .default
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "leo-inbox-\(UUID().uuidString)", content: c, trigger: nil))
    }
}
