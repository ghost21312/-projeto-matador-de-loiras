import SwiftUI
import UIKit
import UserNotifications

/// Manifesto publicado pelo CI em ghost21312/mdl-updates (arquivo version.json).
struct UpdateManifest: Codable, Equatable {
    var build: Int
    var version: String
    var ipa: URL
    /// Variante com a extensão de widgets (card ao vivo na tela de bloqueio).
    var ipaLive: URL?
    /// Variante sem extensões (se o Scarlet recusar a completa).
    var ipaPlain: URL?
    /// Variante de teste de push (assinatura ad-hoc com aps-environment).
    var ipaPush: URL?
    /// Versão completa para quem instala por SideInstaller/SideStore (com extensão).
    var ipaFull: URL?
    /// Pacote completo para o SideInstaller (chave nova: apps antigos do Scarlet não a conhecem e ficam no simples).
    var ipaSide: URL?
    /// Decide pelo que está instalado de verdade: o pacote completo traz a extensão (PlugIns/*.appex).
    /// O Scarlet também troca o identificador do app, então o identificador não serve para saber quem instalou.
    static let hasExtension: Bool = {
        guard let dir = Bundle.main.builtInPlugInsURL,
              let items = try? FileManager.default.contentsOfDirectory(atPath: dir.path) else { return false }
        return items.contains { $0.hasSuffix(".appex") }
    }()
    /// SideInstaller assina com perfil embutido (embedded.mobileprovision); o Scarlet não deixa perfil.
    static let sideInstalled: Bool = hasExtension || Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision") != nil
    var full: URL { ipaSide ?? ipaFull ?? ipaLive ?? ipa }
    var plain: URL { ipaPlain ?? ipa }
    var page: URL?
    /// IPA certo para este app: quem instalou a variante com extensão continua com ela.
    /// Padrão: a versão simples (instala com o Scarlet). A completa (tela de bloqueio ao vivo) só quando a pessoa ativa
    /// em Configurações → Atividades ao vivo, e volta sozinha para a simples se a instalação da completa não pegar.
    var download: URL {
        Self.sideInstalled ? full : plain
    }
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
    /// IA pelo servidor do grupo (a chave do Gemini fica no Supabase).
    var aiProxy: Bool?
    /// Client ID público do app Spotify (login PKCE, sem segredo).
    var spotifyClientID: String?
}

@MainActor final class UpdateCenter: ObservableObject {
    static let base = URL(string:"https://raw.githubusercontent.com/ghost21312/mdl-updates/main/")!
    @Published private(set) var latest: UpdateManifest?
    @Published private(set) var config = RemoteConfig()
    @Published private(set) var lastCheck: Date?
    @Published private(set) var checking = false
    @Published var problem: String?
    @Published private var skipped = UserDefaults.standard.integer(forKey:"mdl.update.skipped")

    let installedBuild = Int((Bundle.main.object(forInfoDictionaryKey:"MedellinReleaseBuild") ?? Bundle.main.object(forInfoDictionaryKey:"CFBundleVersion")) as? String ?? "") ?? 0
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

    /// "Atualização disponível": avisa uma vez por build novo (com o app fechado, pela atualização em segundo plano).
    /// Se a pessoa não atualizar, lembra de novo no dia seguinte às 12:00.
    func notifyIfNew(appOpen: Bool = false) {
        guard let latest, latest.build > installedBuild else { return }
        let d = UserDefaults.standard
        let title = "Atualização disponível"
        let highlight = latest.notes.first.map { " " + $0 + "." } ?? ""
        let body = "Medellin \(latest.version) chegou.\(highlight) Toque para atualizar."
        if d.integer(forKey: "mdl.update.notified") != latest.build {
            d.set(latest.build, forKey: "mdl.update.notified")
            Inbox.shared.add(id: "update.\(latest.build)", title: title, body: body, route: "updates")
            if !appOpen {
                let c = UNMutableNotificationContent(); c.title = title; c.body = body; c.sound = .default; c.userInfo = ["route": "updates"]
                UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "mdl.update.\(latest.build)", content: c, trigger: nil))
            }
        }
        // Lembrete para amanhã ao meio-dia (some quando instalar: o build instalado passa a ser igual).
        let c = UNMutableNotificationContent(); c.title = "Sua atualização está esperando"; c.body = "Medellin \(latest.version): toque para instalar."; c.sound = .default; c.userInfo = ["route": "updates"]
        var when = DateComponents(); when.hour = 12; when.minute = 0
        if let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: .now) {
            let day = Calendar.current.dateComponents([.year, .month, .day], from: tomorrow)
            when.year = day.year; when.month = day.month; when.day = day.day
            UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "mdl.update.reminder", content: c, trigger: UNCalendarNotificationTrigger(dateMatching: when, repeats: false)))
        }
    }
    /// Já está na versão mais nova: tira o lembrete pendente.
    func clearReminderIfCurrent() {
        if let latest, latest.build <= installedBuild { UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ["mdl.update.reminder"]) }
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
    // MARK: Instalação
    enum Phase: Equatable { case idle, downloading, ready(URL), failed(String) }
    @Published var phase: Phase = .idle
    @Published var progress: Double = 0
    @Published var presented = false
    private var observation: NSKeyValueObservation?

    /// Baixa o IPA dentro do app (com progresso) e depois entrega ao Scarlet.
    func install(_ update:UpdateManifest) {
        guard phase != .downloading else { return }
        phase = .downloading; progress = 0
        let task = URLSession.shared.downloadTask(with: update.download) { [weak self] temp, response, error in
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            var result: Phase
            if let temp, status == 200 {
                let dest = FileManager.default.temporaryDirectory.appending(path: "MDL-\(update.version)-\(update.build).ipa")
                try? FileManager.default.removeItem(at: dest)
                do { try FileManager.default.moveItem(at: temp, to: dest); result = .ready(dest) }
                catch { result = .failed(error.localizedDescription) }
            } else {
                result = .failed(error?.localizedDescription ?? "Não foi possível baixar a atualização (\(status)).")
            }
            Task { @MainActor in
                self?.observation = nil
                withAnimation(.spring(duration: 0.4)) { self?.progress = 1; self?.phase = result }
            }
        }
        observation = task.progress.observe(\.fractionCompleted) { [weak self] p, _ in
            let value = p.fractionCompleted
            Task { @MainActor in withAnimation(.linear(duration: 0.2)) { self?.progress = value } }
        }
        task.resume()
    }
    /// Tenta o atalho do Scarlet; o caminho garantido é o menu Compartilhar com o arquivo baixado.
    /// Um toque: o SideInstaller baixa e instala a versão completa (link oficial do app: sideinstaller://install?url=…).
    func openInSideInstaller(_ update: UpdateManifest) {
        let package = update.full
        let link = package.absoluteString.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? package.absoluteString
        guard let url = URL(string: "sideinstaller://install?url=" + link) else { return }
        UserDefaults.standard.set(update.build, forKey: "mdl.update.triedBuild")
        UserDefaults.standard.set(Date.now.timeIntervalSince1970, forKey: "mdl.update.triedAt")
        UIApplication.shared.open(url)
    }
    /// Um toque: o Scarlet baixa e instala sozinho o pacote simples (o único que ele aceita).
    func openInScarlet(_ update: UpdateManifest) {
        guard let scarlet = URL(string: "scarlet://install=" + update.plain.absoluteString) else { return }
        UserDefaults.standard.set(update.build, forKey: "mdl.update.triedBuild")
        UserDefaults.standard.set(Date.now.timeIntervalSince1970, forKey: "mdl.update.triedAt")
        UIApplication.shared.open(scarlet) { ok in
            if !ok { Task { @MainActor in self.install(update) } }
        }
    }
    /// Já tentou instalar este build e o app continua no antigo: a instalação não pegou.
    func failedBefore(_ update: UpdateManifest) -> Bool {
        let d = UserDefaults.standard
        return d.integer(forKey: "mdl.update.triedBuild") == update.build && update.build > installedBuild
            && Date.now.timeIntervalSince1970 - d.double(forKey: "mdl.update.triedAt") > 90
    }
    func reset() { phase = .idle; progress = 0 }
}

/// Folha de compartilhamento nativa para enviar o IPA ao Scarlet.
struct ShareSheet: UIViewControllerRepresentable {
    var items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController { UIActivityViewController(activityItems: items, applicationActivities: nil) }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

/// "Salvar em Arquivos" direto (o caminho que funciona com o Scarlet).
struct SaveToFiles: UIViewControllerRepresentable {
    var file: URL
    var done: (Bool) -> Void
    func makeCoordinator() -> Coordinator { Coordinator(done: done) }
    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(forExporting: [file], asCopy: true)
        picker.delegate = context.coordinator
        return picker
    }
    func updateUIViewController(_ controller: UIDocumentPickerViewController, context: Context) {}
    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        var done: (Bool) -> Void
        init(done: @escaping (Bool) -> Void) { self.done = done }
        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) { done(true) }
        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) { done(false) }
    }
}

/// Card de atualização na frente da tela, com barra de progresso.
struct UpdateOverlay: View {
    @EnvironmentObject var updates: UpdateCenter
    var update: UpdateManifest
    @State private var sharing = false
    @State private var saving = false
    @State private var saved = false
    @State private var appeared = false
    var body: some View {
        ZStack {
            // Fundo desfocado que bloqueia o app até atualizar.
            Rectangle().fill(.ultraThinMaterial).ignoresSafeArea().opacity(appeared ? 1 : 0)
            Color.black.opacity(appeared ? 0.12 : 0).ignoresSafeArea()
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 12) {
                    IconBadge(symbol: "arrow.down.circle.fill", tone: update.mandatory ? .rose : .green, size: 46)
                        .symbolEffect(.bounce, value: appeared)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Nova versão disponível").font(.title3.bold()).foregroundStyle(ink)
                        Text("Versão \(update.version) · build \(update.build)").font(.subheadline).foregroundStyle(muted)
                    }
                }
                if !update.notes.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("O que mudou").font(.caption.weight(.semibold)).foregroundStyle(muted)
                        ForEach(update.notes.prefix(6), id: \.self) { note in
                            HStack(alignment: .top, spacing: 8) { Image(systemName: "checkmark").font(.caption.weight(.bold)).foregroundStyle(accent).padding(.top, 3); Text(note).font(.subheadline).foregroundStyle(ink) }
                        }
                    }
                }
                switch updates.phase {
                case .idle:
                    if updates.failedBefore(update) {
                        Label(UpdateManifest.sideInstalled ? "A última instalação não pegou. Tente de novo pelo SideInstaller." : "A última instalação não pegou. Toque em Atualizar com Scarlet: ele instala o pacote certo sozinho.", systemImage: "exclamationmark.triangle.fill")
                            .font(.caption).foregroundStyle(Tone.rose.ink)
                    }
                    // Cada pacote tem o seu botão: o completo atualiza pelo SideInstaller, o básico pelo Scarlet.
                    if UpdateManifest.sideInstalled {
                        Button { updates.openInSideInstaller(update) } label: { Label("Atualizar com SideInstaller", systemImage: "square.stack.3d.up") }
                            .buttonStyle(SoftButtonStyle())
                    } else {
                        Button { updates.openInScarlet(update) } label: { Label("Atualizar com Scarlet", systemImage: "arrow.down.app") }
                            .buttonStyle(SoftButtonStyle())
                    }
                    Text("Um toque: o app abre o \(UpdateManifest.sideInstalled ? "SideInstaller" : "Scarlet"), que baixa e instala sozinho. Seus dados continuam.")
                        .font(.caption).foregroundStyle(muted)
                    if updates.failedBefore(update) {
                        Button("Salvar IPA em Arquivos") { updates.install(update) }
                            .font(.subheadline).frame(maxWidth: .infinity).foregroundStyle(accentInk)
                    }
                case .downloading:
                    VStack(alignment: .leading, spacing: 8) {
                        ProgressView(value: updates.progress).tint(accent).scaleEffect(x: 1, y: 2.2, anchor: .center).padding(.vertical, 4)
                        Text("Baixando… \(Int(updates.progress * 100))%").font(.subheadline.monospacedDigit()).foregroundStyle(muted).contentTransition(.numericText())
                    }
                case .ready(let file):
                    VStack(alignment: .leading, spacing: 10) {
                        Label("Download concluído", systemImage: "checkmark.circle.fill").font(.subheadline.weight(.semibold)).foregroundStyle(accentInk)
                        VStack(alignment: .leading, spacing: 6) {
                            Label("Toque em Salvar em Arquivos e confirme em Salvar.", systemImage: "1.circle.fill")
                            Label("Abra o Scarlet, toque em + e escolha o arquivo do Medellin que acabou de salvar.", systemImage: "2.circle.fill")
                            Text("Seus dados continuam. Depois de instalar é só abrir o Medellin de novo.").foregroundStyle(muted)
                        }.font(.caption).foregroundStyle(ink)
                        Button { saving = true } label: { Label("Salvar em Arquivos", systemImage: "folder.fill") }.buttonStyle(SoftButtonStyle())
                            .sheet(isPresented: $saving) { SaveToFiles(file: file) { ok in saved = ok }.ignoresSafeArea() }
                        if saved { Label("Arquivo salvo. Agora abra o Scarlet → + → arquivo do Medellin.", systemImage: "checkmark.circle.fill").font(.caption.weight(.semibold)).foregroundStyle(accentInk) }
                        Button("Outras opções (compartilhar)") { sharing = true }.font(.subheadline).frame(maxWidth: .infinity).foregroundStyle(muted)
                            .sheet(isPresented: $sharing) { ShareSheet(items: [file]).presentationDetents([.medium, .large]) }
                    }
                case .failed(let message):
                    Text(message).font(.caption).foregroundStyle(Tone.rose.ink)
                    Button("Tentar de novo") { updates.reset(); updates.install(update) }.buttonStyle(SoftButtonStyle())
                }
            }
            .padding(22)
            .background(.white, in: RoundedRectangle(cornerRadius: 30, style: .continuous))
            .shadow(color: .black.opacity(0.15), radius: 30, y: 12)
            .padding(20)
            .scaleEffect(appeared ? 1 : 0.9).opacity(appeared ? 1 : 0)
            .animation(.spring(duration: 0.4), value: updates.phase)
        }
        .onAppear { withAnimation(.spring(duration: 0.5, bounce: 0.25)) { appeared = true } }
        .accessibilityAddTraits(.isModal)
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
            Button("Atualizar"){updates.presented=true}.buttonStyle(SoftButtonStyle())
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
                    if updates.available { Button("Instalar atualização"){updates.presented=true} }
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
