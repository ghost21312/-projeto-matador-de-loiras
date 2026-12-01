import SwiftUI
import UIKit

/// Manifesto publicado pelo CI em ghost21312/mdl-updates (arquivo version.json).
struct UpdateManifest: Codable, Equatable {
    var build: Int
    var version: String
    var ipa: URL
    var page: URL?
    var notes: [String]
    var mandatory: Bool
    var published: Date?
}
/// Ajustes remotos que não exigem IPA novo (arquivo config.json).
struct RemoteConfig: Codable, Equatable {
    var notice: String?
    var disabled: [String]?
    /// Modelo do Gemini usado pela IA (troca sem precisar de IPA novo).
    var aiModel: String?
    /// Servidor do grupo (Supabase). A chave é a pública ("anon"/"publishable"), feita para ficar no app.
    var supabaseURL: String?
    var supabaseKey: String?
}

@MainActor final class UpdateCenter: ObservableObject {
    static let base = URL(string:"https://raw.githubusercontent.com/ghost21312/mdl-updates/main/")!
    @Published private(set) var latest: UpdateManifest?
    @Published private(set) var config = RemoteConfig()
    @Published private(set) var lastCheck: Date?
    @Published private(set) var checking = false
    @Published var problem: String?
    @Published private var skipped = UserDefaults.standard.integer(forKey:"mdl.update.skipped")

    let installedBuild = Int(Bundle.main.object(forInfoDictionaryKey:"CFBundleVersion") as? String ?? "") ?? 0
    let installedVersion = Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? "?"

    /// Atualização maior que o build instalado e não adiada pelo usuário (obrigatórias nunca são adiadas).
    var pending: UpdateManifest? {
        guard let latest, latest.build > installedBuild else { return nil }
        return latest.mandatory || latest.build > skipped ? latest : nil
    }
    var available: Bool { (latest?.build ?? 0) > installedBuild }
    func isDisabled(_ feature:String) -> Bool { config.disabled?.contains(feature) ?? false }
    func skip() {
        guard let latest, !latest.mandatory else { return }
        skipped = latest.build
        UserDefaults.standard.set(latest.build,forKey:"mdl.update.skipped")
    }

    /// Consulta silenciosa; falhas de rede não interrompem o uso do app.
    func check(force:Bool = false) async {
        if !force, let lastCheck, Date.now.timeIntervalSince(lastCheck) < 600 { return }
        checking = true
        defer { checking = false }
        do {
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            latest = try decoder.decode(UpdateManifest.self,from:try await fetch("version.json"))
            if let data = try? await fetch("config.json"), let remote = try? decoder.decode(RemoteConfig.self,from:data) { config = remote }
            lastCheck = .now
            problem = nil
        } catch {
            if force { problem = "Não foi possível verificar agora. Confira a conexão e tente de novo." }
        }
    }
    private func fetch(_ name:String) async throws -> Data {
        var request = URLRequest(url:Self.base.appending(path:name),cachePolicy:.reloadIgnoringLocalCacheData,timeoutInterval:12)
        request.setValue("no-cache",forHTTPHeaderField:"Cache-Control")
        let (data,response) = try await URLSession.shared.data(for:request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return data
    }
    /// Tenta entregar o IPA ao Scarlet; se o esquema não existir, abre o download no Safari.
    func install(_ update:UpdateManifest) {
        let scarlet = URL(string:"scarlet://install=" + update.ipa.absoluteString)
        let fallback = update.ipa
        guard let scarlet else { UIApplication.shared.open(fallback); return }
        UIApplication.shared.open(scarlet) { opened in
            if !opened { UIApplication.shared.open(fallback) }
        }
    }
}

/// Card exibido no topo de Hoje quando existe versão nova.
struct UpdateCard: View {
    @EnvironmentObject var updates: UpdateCenter
    var update: UpdateManifest
    var body: some View {
        VStack(alignment:.leading,spacing:12){
            HStack(spacing:12){
                IconBadge(symbol:"arrow.down.circle.fill",tone:update.mandatory ? .rose : .blue,size:40)
                VStack(alignment:.leading,spacing:2){
                    Text(update.mandatory ? "Atualização necessária" : "Atualização disponível").font(.headline).foregroundStyle(ink)
                    Text("Versão \(update.version) · build \(update.build)").font(.caption).foregroundStyle(muted)
                }
            }
            if !update.notes.isEmpty {
                VStack(alignment:.leading,spacing:4){
                    ForEach(update.notes.prefix(5),id:\.self){Text("• "+$0).font(.subheadline).foregroundStyle(ink)}
                }
            }
            Button("Atualizar"){updates.install(update)}.buttonStyle(SoftButtonStyle())
            if !update.mandatory {
                Button("Agora não"){withAnimation(.spring(duration:0.3)){updates.skip()}}.font(.subheadline).frame(maxWidth:.infinity).foregroundStyle(muted)
            }
            Text("Seus dados ficam no iPhone e continuam após atualizar. Por segurança, exporte um backup antes.").font(.caption2).foregroundStyle(muted)
        }.panel()
        .transition(.move(edge:.top).combined(with:.opacity))
    }
}

/// Aviso curto enviado por config.json (por exemplo, função temporariamente desativada).
struct NoticeCard: View {
    var text: String
    var body: some View {
        HStack(alignment:.top,spacing:12){
            IconBadge(symbol:"info",tone:.sand,size:32)
            Text(text).font(.subheadline).foregroundStyle(ink)
        }.panel()
    }
}

/// Tela em Configurações → Atualizações.
struct UpdatesView: View {
    @EnvironmentObject var updates: UpdateCenter
    var body: some View {
        List {
            Section("Instalado") {
                LabeledContent("Versão",value:updates.installedVersion)
                LabeledContent("Build",value:"\(updates.installedBuild)")
            }
            Section("Mais recente") {
                if let latest = updates.latest {
                    LabeledContent("Versão",value:"\(latest.version) · build \(latest.build)")
                    if let date = latest.published { LabeledContent("Publicada",value:date.formatted(date:.abbreviated,time:.shortened)) }
                    ForEach(latest.notes,id:\.self){Text($0).font(.subheadline)}
                    if updates.available { Button("Instalar atualização"){updates.install(latest)} }
                    else { Label("Você está na versão mais recente",systemImage:"checkmark.circle").foregroundStyle(accentInk) }
                } else {
                    Text(updates.checking ? "Verificando…" : "Ainda não verificado.")
                }
                Button(updates.checking ? "Verificando…" : "Procurar atualização"){Task{await updates.check(force:true)}}.disabled(updates.checking)
                if let problem = updates.problem { Text(problem).font(.caption).foregroundStyle(muted) }
                if let last = updates.lastCheck { Text("Última verificação: \(last.formatted(date:.omitted,time:.shortened))").font(.caption).foregroundStyle(muted) }
            }
            Section {
                Text("O iPhone não permite que um app troque o próprio código. O botão Atualizar abre o Scarlet com o IPA novo; se o Scarlet não abrir, o IPA é baixado no Safari e você toca em Compartilhar → Scarlet.").font(.footnote).foregroundStyle(muted)
            }
        }.softBackground().navigationTitle("Atualizações")
    }
}
