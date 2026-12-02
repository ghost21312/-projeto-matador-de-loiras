import SwiftUI
import UserNotifications

/// Configurações → Notificações e alarmes.
struct NotificationSettings: View {
    @EnvironmentObject var store: Store
    @StateObject private var permissions = PermissionCenter()
    @State private var scheduled = 0
    private struct Upcoming: Identifiable { let id = UUID(); var title: String; var date: Date }
    @State private var next: [Upcoming] = []
    @State private var status = ""
    private var prefs: NotifyPrefs { store.db.notify ?? NotifyPrefs() }
    private func update(_ change: (inout NotifyPrefs) -> Void) {
        var p = prefs; change(&p)
        store.save { $0.notify = p }
    }
    var body: some View {
        List {
            Section { PermissionCard(permission: .notifications, center: permissions).listRowInsets(EdgeInsets()).listRowBackground(Color.clear) }
            Section("Lembretes") {
                Toggle("Lembretes da agenda", isOn: Binding(get: { prefs.enabled }, set: { v in update { $0.enabled = v } })).tint(accent)
                Stepper("Avisar \(prefs.leadMinutes) min antes", value: Binding(get: { prefs.leadMinutes }, set: { v in update { $0.leadMinutes = v } }), in: 0...60, step: 5)
                Text("Cada atividade pode ter antecedência própria e ser ligada ou desligada na Agenda. As notificações têm os botões Feito e Adiar 10 min.").font(.caption).foregroundStyle(muted)
            }
            if #available(iOS 26.0, *) {
                Section("Alarme") {
                    PermissionCard(permission: .alarms, center: permissions).listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
                    Toggle("Alarme para acordar", isOn: Binding(get: { prefs.wakeAlarm }, set: { v in update { $0.wakeAlarm = v }; syncAlarm() })).tint(accent)
                    Text("Usa os horários de acordar da Agenda e toca mesmo com a tela bloqueada.").font(.caption).foregroundStyle(muted)
                }
            }
            NotificationCategorySettings()
            if let note = permissions.note { Section { Text(note).font(.caption).foregroundStyle(Tone.rose.ink) } }
            Section("Segurança") {
                Toggle("Bloquear o app com Face ID", isOn: Binding(get: { prefs.faceLock }, set: { v in update { $0.faceLock = v } })).tint(accent)
            }
            Section("Fotos de acompanhamento") {
                Stepper("A cada \(store.db.care.photoInterval ?? 15) dias", value: Binding(get: { store.db.care.photoInterval ?? 15 }, set: { n in store.save { $0.care.photoInterval = n } }), in: 7...60)
            }
            Section("Agendadas") {
                LabeledContent("Notificações pendentes", value: "\(scheduled)")
                ForEach(next.prefix(5)) { row in LabeledContent(row.title, value: row.date.formatted(date: .abbreviated, time: .shortened)) }
                Button("Enviar notificação de teste") { test() }
                if !status.isEmpty { Text(status).font(.caption).foregroundStyle(muted) }
            }
        }
        .softBackground().navigationTitle("Notificações e alarmes")
        .task { await permissions.refresh(); await load() }
    }
    @MainActor private func load() async {
        await NotificationPlanner.refresh(store.db)
        let pending = await UNUserNotificationCenter.current().pendingNotificationRequests()
        scheduled = pending.count
        next = pending.compactMap { r in (r.trigger as? UNCalendarNotificationTrigger)?.nextTriggerDate().map { Upcoming(title: r.content.title, date: $0) } }.sorted { $0.date < $1.date }
    }
    private func test() {
        let content = UNMutableNotificationContent()
        content.title = "Notificação de teste"; content.body = "Chega em 5 segundos, mesmo com o app fechado."; content.sound = .default
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "test." + UUID().uuidString, content: content, trigger: UNTimeIntervalNotificationTrigger(timeInterval: 5, repeats: false)))
        status = "Enviada. Bloqueie a tela para ver."
    }
    private func syncAlarm() {
        #if canImport(AlarmKit)
        if #available(iOS 26.0, *) {
            let db = store.db
            Task { @MainActor in
                do { try await WakeAlarm.sync(db); status = db.notify?.wakeAlarm == true ? "Alarme de acordar ativo." : "Alarme removido." }
                catch { status = error.localizedDescription }
            }
        }
        #endif
    }
}
