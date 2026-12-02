import SwiftUI
import UIKit
import UserNotifications

/// Recebe o resultado do registro no APNs (token ou erro).
final class PushAppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        let hex = deviceToken.map { String(format: "%02x", $0) }.joined()
        Task { @MainActor in PushState.shared.received(token: hex) }
    }
    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
        let message = (error as NSError).localizedDescription
        Task { @MainActor in PushState.shared.failed(message) }
    }
}

/// O que o perfil de assinatura (embedded.mobileprovision, colocado pelo Scarlet) permite.
struct ProvisionInfo {
    var name: String?
    var team: String?
    var appID: String?
    var expires: Date?
    var apsEnvironment: String?
    var entitlementKeys: [String] = []
    var found = false

    static func load() -> ProvisionInfo {
        var info = ProvisionInfo()
        guard let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"), let data = try? Data(contentsOf: url) else { return info }
        // O arquivo é um plist dentro de uma assinatura CMS: recorta de <?xml até </plist>.
        guard let start = data.range(of: Data("<?xml".utf8)), let end = data.range(of: Data("</plist>".utf8), in: start.lowerBound..<data.count) else { return info }
        let plist = data.subdata(in: start.lowerBound..<end.upperBound)
        guard let root = try? PropertyListSerialization.propertyList(from: plist, format: nil) as? [String: Any] else { return info }
        info.found = true
        info.name = root["Name"] as? String
        info.team = (root["TeamName"] as? String) ?? (root["TeamIdentifier"] as? [String])?.first
        info.expires = root["ExpirationDate"] as? Date
        let ent = root["Entitlements"] as? [String: Any] ?? [:]
        info.appID = ent["application-identifier"] as? String
        info.apsEnvironment = ent["aps-environment"] as? String
        info.entitlementKeys = ent.keys.sorted()
        return info
    }
}

@MainActor final class PushState: ObservableObject {
    static let shared = PushState()
    @Published var token: String? = UserDefaults.standard.string(forKey: "mdl.push.token")
    @Published var error: String?
    @Published var waiting = false
    @Published var log: [String] = []
    @Published var serverReply: String?

    func note(_ s: String) { log.append("\(Date.now.formatted(date: .omitted, time: .standard)) · \(s)") }

    func register() async {
        error = nil; waiting = true
        note("Pedindo permissão de notificação…")
        let granted = (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])) ?? false
        note(granted ? "Permissão concedida." : "Permissão negada (o registro no APNs pode funcionar mesmo assim, mas os avisos não aparecem).")
        note("Chamando registerForRemoteNotifications()…")
        UIApplication.shared.registerForRemoteNotifications()
        // Sem resposta em 20 s, o sistema não conseguiu falar com o APNs.
        try? await Task.sleep(for: .seconds(20))
        if waiting { waiting = false; if token == nil && error == nil { error = "Sem resposta do iOS em 20 s." ; note(error!) } }
    }
    func received(token hex: String) {
        waiting = false; token = hex; error = nil
        UserDefaults.standard.set(hex, forKey: "mdl.push.token")
        note("Token APNs recebido (\(hex.prefix(12))…).")
        Task { await upload() }
    }
    func failed(_ message: String) {
        waiting = false; error = message
        note("Falhou: \(message)")
    }
    /// Guarda o token no servidor (associado à sua conta) para outros poderem te mandar push.
    func upload() async {
        guard let token else { return }
        let service = GroupService.shared
        guard let me = service.userID else { note("Entre no grupo para registrar o aparelho no servidor."); return }
        let env = ProvisionInfo.load().apsEnvironment ?? "production"
        do {
            _ = try await service.raw("rest/v1/push_devices", method: "POST",
                                      json: ["token": token, "user_id": me, "env": env, "bundle": Bundle.main.bundleIdentifier ?? ""],
                                      headers: ["Prefer": "resolution=merge-duplicates,return=minimal"])
            note("Aparelho registrado no servidor (\(env)).")
        } catch { note("Servidor recusou o registro: \(error.localizedDescription)") }
    }
    /// Pede ao servidor um push real para você mesmo ou para um amigo.
    func sendTest(to user: String?) async {
        serverReply = nil
        do {
            let (url, headers) = try await GroupService.shared.functionRequest("push-test")
            var r = URLRequest(url: url, timeoutInterval: 30); r.httpMethod = "POST"
            for (k, v) in headers { r.setValue(v, forHTTPHeaderField: k) }
            r.setValue("application/json", forHTTPHeaderField: "Content-Type")
            r.httpBody = try JSONSerialization.data(withJSONObject: user.map { ["to": $0] } ?? [:])
            let (data, response) = try await URLSession.shared.data(for: r)
            let text = String(data: data, encoding: .utf8) ?? ""
            serverReply = "HTTP \((response as? HTTPURLResponse)?.statusCode ?? 0): \(text)"
            note("Servidor: \(serverReply!)")
        } catch { serverReply = error.localizedDescription; note("Erro ao pedir o envio: \(error.localizedDescription)") }
    }
}

/// Configurações → Diagnóstico de push.
struct PushDiagnosticsView: View {
    @EnvironmentObject var updates: UpdateCenter
    @ObservedObject var push = PushState.shared
    @ObservedObject var social = SocialStore.shared
    @State private var provision = ProvisionInfo.load()
    @State private var settings: UNNotificationSettings?
    @State private var target: String?
    @State private var pairingCode: String?
    @State private var pairMessage: String?
    var body: some View {
        List {
            Section("Notificações pelo site") {
                Text("Adicione o site do Medellin à Tela de Início pelo Safari. Abra o ícone, cole o código e permita os avisos.")
                Link("Abrir site do Medellin", destination: URL(string: "https://medellin-iphone.vercel.app/")!)
                Button("Gerar código de pareamento") {
                    Task {
                        do {
                            let data = try await GroupService.shared.raw("rest/v1/rpc/create_push_pair_code", method: "POST", json: [String: String]())
                            pairingCode = try JSONDecoder().decode(String.self, from: data)
                            pairMessage = nil
                        } catch {
                            pairingCode = nil
                            pairMessage = "O servidor ainda não disponibilizou o pareamento para esta conta."
                        }
                    }
                }
                if let pairingCode {
                    Button("Copiar código · válido por 10 min") { UIPasteboard.general.string = pairingCode }
                }
                if let pairMessage { Text(pairMessage).font(.caption) }
            }
            Section("1. Assinatura do app") {
                if !provision.found {
                    Text("Sem perfil embutido no app (embedded.mobileprovision). Sem ele o iOS não libera push remoto.").foregroundStyle(Tone.rose.ink)
                } else {
                    row("Perfil", provision.name ?? "–")
                    row("Equipe", provision.team ?? "–")
                    row("App ID", provision.appID ?? "–")
                    if let e = provision.expires { row("Vence em", e.formatted(date: .abbreviated, time: .shortened)) }
                    row("aps-environment", provision.apsEnvironment ?? "ausente", ok: provision.apsEnvironment != nil)
                    DisclosureGroup("Permissões do perfil (\(provision.entitlementKeys.count))") {
                        ForEach(provision.entitlementKeys, id: \.self) { Text($0).font(.caption.monospaced()) }
                    }
                }
            }
            Section("2. Permissão de notificação") {
                row("Situação", settings.map { Self.status($0.authorizationStatus) } ?? "…", ok: settings?.authorizationStatus == .authorized)
            }
            Section("3. Registro no APNs") {
                Button(push.waiting ? "Registrando…" : "Registrar no APNs agora") { Task { await push.register(); settings = await UNUserNotificationCenter.current().notificationSettings() } }
                    .disabled(push.waiting)
                if let t = push.token {
                    row("Token", String(t.prefix(16)) + "…", ok: true)
                    Button("Copiar token") { UIPasteboard.general.string = t }
                }
                if let e = push.error { Text(e).font(.caption).foregroundStyle(Tone.rose.ink) }
                Text(verdict).font(.caption).foregroundStyle(muted)
                if push.token == nil, let url = updates.latest?.ipaPush {
                    Button("Instalar a versão de teste de push") { if let s = URL(string: "scarlet://install=" + url.absoluteString) { UIApplication.shared.open(s) } }
                    Text("Mesma versão do app, mas com a permissão de push embutida no binário. Se o Scarlet preservar essa permissão, o registro acima passa a funcionar. Seus dados continuam.").font(.caption).foregroundStyle(muted)
                }
            }
            Section("4. Teste real pelo servidor") {
                Button("Enviar push de teste para mim") { Task { await push.sendTest(to: nil) } }.disabled(push.token == nil)
                Picker("Para um amigo", selection: $target) {
                    Text("Escolher…").tag(String?.none)
                    ForEach(social.friends) { f in Text(f.name).tag(String?.some(f.id)) }
                }
                Button("Enviar push de teste para o amigo") { Task { await push.sendTest(to: target) } }.disabled(target == nil)
                if let r = push.serverReply { Text(r).font(.caption.monospaced()).textSelection(.enabled) }
                Text("Para testar com o app fechado: toque em enviar, feche o Medellin pelo seletor de apps (ou peça ao amigo para fechar) e bloqueie a tela.").font(.caption).foregroundStyle(muted)
            }
            Section("Registro") {
                ForEach(Array(push.log.enumerated()), id: \.offset) { Text($0.element).font(.caption2.monospaced()) }
                if !push.log.isEmpty { Button("Copiar registro") { UIPasteboard.general.string = push.log.joined(separator: "\n") + "\n" + summary } }
            }
        }
        .softBackground().navigationTitle("Diagnóstico de push")
        .task { settings = await UNUserNotificationCenter.current().notificationSettings(); await social.loadFollows() }
    }
    private var verdict: String {
        if push.token != nil { return "O iOS entregou um token: esta assinatura consegue receber push. Falta o servidor ter a chave APNs da mesma equipe do perfil para enviar." }
        if provision.apsEnvironment == nil { return "O perfil não tem aps-environment: o iOS deve recusar o registro (“no valid aps-environment entitlement”). Com esta assinatura, só notificações locais." }
        return "Toque em Registrar para testar."
    }
    private var summary: String {
        "perfil=\(provision.name ?? "-") equipe=\(provision.team ?? "-") appid=\(provision.appID ?? "-") aps=\(provision.apsEnvironment ?? "ausente") token=\(push.token != nil) erro=\(push.error ?? "-")"
    }
    private func row(_ title: String, _ value: String, ok: Bool? = nil) -> some View {
        HStack {
            Text(title)
            Spacer()
            Text(value).foregroundStyle(ok == nil ? muted : (ok! ? accentInk : Tone.rose.ink)).multilineTextAlignment(.trailing).lineLimit(2).font(.subheadline)
        }
    }
    static func status(_ s: UNAuthorizationStatus) -> String {
        switch s { case .authorized: "Autorizada"; case .denied: "Negada"; case .provisional: "Provisória"; case .ephemeral: "Temporária"; default: "Não pedida" }
    }
}

/// Instalação pelo SideInstaller/SideStore: avisa antes da assinatura de 7 dias vencer.
enum SigningReminder {
    static var expires: Date? { UpdateManifest.sideInstalled ? ProvisionInfo.load().expires : nil }
    static func schedule() {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: ["mdl.sign.1d", "mdl.sign.3h"])
        guard let end = expires, end > .now else { return }
        for (id, before, title) in [("mdl.sign.1d", 24.0 * 3600, "Renove o Medellin amanhã"), ("mdl.sign.3h", 3.0 * 3600, "O Medellin vence em 3 horas")] {
            let at = end.addingTimeInterval(-before)
            guard at > .now else { continue }
            let c = UNMutableNotificationContent()
            c.title = title
            c.body = "Abra o LocalDevVPN, toque em Conectar e atualize no SideInstaller. Seus dados continuam."
            c.sound = .default; c.interruptionLevel = .timeSensitive; c.userInfo = ["route": "hoje"]
            center.add(UNNotificationRequest(identifier: id, content: c, trigger: UNTimeIntervalNotificationTrigger(timeInterval: at.timeIntervalSinceNow, repeats: false)))
        }
    }
}

/// Card no Hoje quando faltam 2 dias ou menos para a assinatura vencer.
struct SigningCard: View {
    var body: some View {
        if let end = SigningReminder.expires, end.timeIntervalSinceNow < 2 * 86400 {
            HStack(alignment: .top, spacing: 12) {
                IconBadge(symbol: "clock.badge.exclamationmark", tone: .sand, size: 40)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Renove o Medellin até \(end.formatted(.dateTime.weekday(.wide).hour().minute()))").font(.headline).foregroundStyle(ink)
                    Text("Abra o LocalDevVPN → Conectar → atualize no SideInstaller. Leva 1 minuto e seus dados continuam.").font(.subheadline).foregroundStyle(muted)
                }
            }.panel(sand)
        }
    }
}
