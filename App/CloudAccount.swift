import SwiftUI

/// Conta com usuário e senha + backup completo na nuvem (Supabase Storage, pasta só da pessoa).
/// Reinstalou ou trocou de iPhone/instalador: entra com usuário e senha e volta tudo como estava.
@MainActor final class CloudAccount: ObservableObject {
    static let shared = CloudAccount()
    static let domain = "contas.medellin.app"
    struct Backup: Identifiable, Equatable { var name: String; var date: Date; var size: Int; var id: String { name } }

    @Published var username = UserDefaults.standard.string(forKey: "mdl.account.user") ?? ""
    @Published var lastBackup = UserDefaults.standard.object(forKey: "mdl.account.lastBackup") as? Date
    @Published var backups: [Backup] = []
    @Published var busy = false
    @Published var message: String?
    var signedIn: Bool { !username.isEmpty }
    private var service: GroupService { .shared }

    private func remember(_ user: String) {
        username = user
        UserDefaults.standard.set(user, forKey: "mdl.account.user")
        if let id = service.userID { UserDefaults.standard.set(id, forKey: "mdl.account.uid") }
    }
    /// A conta existe neste aparelho, mas a sessão do servidor não é mais dela (token perdido ao reinstalar).
    var needsRelogin: Bool {
        guard signedIn else { return false }
        if service.sessionExpired || service.outsideGroup || service.anonymousSession { return true }
        guard let uid = UserDefaults.standard.string(forKey: "mdl.account.uid") else { return false }
        return uid != service.userID
    }
    static func clean(_ user: String) -> String { user.trimmingCharacters(in: .whitespaces).lowercased().replacingOccurrences(of: "@", with: "") }

    /// Cria a conta a partir desta instalação (mesmo grupo, perfil e amigos) e já faz o primeiro backup.
    func register(_ user: String, password: String) async throws {
        let name = Self.clean(user)
        let (url, headers) = try await service.functionRequest("account")
        var request = URLRequest(url: url, timeoutInterval: 30)
        request.httpMethod = "POST"
        headers.forEach { request.setValue($1, forHTTPHeaderField: $0) }
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: ["username": name, "password": password])
        let (data, _) = try await URLSession.shared.data(for: request)
        let root = (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
        guard root["ok"] as? Bool == true else { throw GroupService.Failure.server(0, root["reason"] as? String ?? "Não foi possível criar a conta.") }
        // Entra de novo com a senha: a sessão passa a ser da conta permanente.
        try await service.signIn(email: "\(name)@\(Self.domain)", password: password)
        remember(name)
        try await backupNow()
    }

    /// Entra numa conta existente. Depois é só escolher o backup para restaurar.
    func signIn(_ user: String, password: String) async throws {
        let name = Self.clean(user)
        try await service.signIn(email: "\(name)@\(Self.domain)", password: password)
        remember(name)
        try await loadBackups()
    }

    func signOutLocally() {
        username = ""
        UserDefaults.standard.removeObject(forKey: "mdl.account.user")
    }

    // MARK: Backup
    private func folder() throws -> String {
        guard let id = service.userID else { throw GroupService.Failure.server(0, "Sem conta conectada.") }
        return id
    }
    /// Envia tudo (dados, fotos, preferências) e mantém os 5 backups mais recentes.
    func backupNow() async throws {
        busy = true; defer { busy = false }
        let file = try FullTransferIO.make()
        defer { try? FileManager.default.removeItem(at: file) }
        let data = try Data(contentsOf: file)
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd_HH-mm"
        let name = "\(try folder())/\(f.string(from: .now)).medellin"
        _ = try await service.raw("storage/v1/object/backups/" + name, method: "POST", body: data, contentType: "application/octet-stream", headers: ["x-upsert": "true"])
        lastBackup = .now
        UserDefaults.standard.set(Date.now, forKey: "mdl.account.lastBackup")
        try await loadBackups()
        for old in backups.dropFirst(5) {
            _ = try? await service.raw("storage/v1/object/backups", method: "DELETE", json: ["prefixes": ["\(try folder())/\(old.name)"]])
        }
        if backups.count > 5 { backups = Array(backups.prefix(5)) }
    }
    func loadBackups() async throws {
        let data = try await service.raw("storage/v1/object/list/backups", method: "POST", json: ["prefix": try folder() + "/", "limit": 50, "sortBy": ["column": "name", "order": "desc"]])
        let rows = (try JSONSerialization.jsonObject(with: data) as? [[String: Any]]) ?? []
        let iso = ISO8601DateFormatter(); iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        backups = rows.compactMap { r in
            guard let name = r["name"] as? String, name.hasSuffix(".medellin") else { return nil }
            let date = (r["created_at"] as? String).flatMap { iso.date(from: $0) } ?? .distantPast
            let size = ((r["metadata"] as? [String: Any])?["size"] as? Int) ?? 0
            return Backup(name: name, date: date, size: size)
        }.sorted { $0.name > $1.name }
    }
    /// Baixa e aplica um backup (a sessão da conta é mantida).
    func restore(_ backup: Backup) async throws -> Int {
        busy = true; defer { busy = false }
        let data = try await service.raw("storage/v1/object/authenticated/backups/\(try folder())/\(backup.name)")
        let n = try FullTransferIO.restore(data, keepSession: true)
        remember(username)
        return n
    }
    /// Backup automático: no máximo um a cada 12 h, quando o app vai para o fundo.
    func autoBackup() {
        guard signedIn, !busy, Date.now.timeIntervalSince(lastBackup ?? .distantPast) > 12 * 3600 else { return }
        var task: UIBackgroundTaskIdentifier = .invalid
        task = UIApplication.shared.beginBackgroundTask { UIApplication.shared.endBackgroundTask(task) }
        Task {
            try? await backupNow()
            UIApplication.shared.endBackgroundTask(task)
        }
    }
}

/// Tela "Conta e backup na nuvem".
struct CloudAccountView: View {
    @ObservedObject var account = CloudAccount.shared
    @State private var user = ""
    @State private var password = ""
    @State private var creating = true
    @State private var confirmRestore: CloudAccount.Backup?
    var body: some View {
        Form {
            if account.signedIn {
                Section {
                    LabeledContent("Usuário", value: "@" + account.username)
                    LabeledContent("Último backup", value: account.lastBackup?.formatted(date: .abbreviated, time: .shortened) ?? "nunca")
                    Button { Task { await run { try await account.backupNow(); account.message = "Backup feito." } } } label: { Label("Fazer backup agora", systemImage: "icloud.and.arrow.up") }
                } footer: { Text("O app faz backup sozinho a cada 12 horas quando você sai dele. Guardamos os 5 mais recentes.") }
                Section {
                    SecureField("Senha", text: $password).textContentType(.password)
                    Button("Entrar de novo como @\(account.username)") {
                        Task { await run { try await account.signIn(account.username, password: password); password = ""; GroupService.shared.adoptRestoredSession(); account.message = "Pronto, sessão restaurada. Grupo e ranking voltaram." } }
                    }.disabled(password.count < 6 || account.busy)
                } header: { Text(account.needsRelogin ? "Sessão expirada" : "Sessão") } footer: {
                    Text(account.needsRelogin ? "Depois da atualização o app perdeu o login do servidor. Entre de novo para voltar ao seu grupo e ao ranking." : "Use se o grupo ou o ranking aparecerem vazios depois de reinstalar.")
                }
                Section("Restaurar") {
                    if account.backups.isEmpty { Text("Nenhum backup ainda.").foregroundStyle(.secondary) }
                    ForEach(account.backups) { b in
                        Button { confirmRestore = b } label: {
                            LabeledContent { Text(ByteCountFormatter.string(fromByteCount: Int64(b.size), countStyle: .file)) } label: {
                                Label(b.date == .distantPast ? b.name : b.date.formatted(date: .abbreviated, time: .shortened), systemImage: "clock.arrow.circlepath")
                            }
                        }
                    }
                }
            } else {
                Section {
                    Picker("", selection: $creating) { Text("Criar conta").tag(true); Text("Já tenho conta").tag(false) }.pickerStyle(.segmented)
                    TextField("Usuário", text: $user).textInputAutocapitalization(.never).autocorrectionDisabled().textContentType(.username)
                    SecureField("Senha (mínimo 6)", text: $password).textContentType(creating ? .newPassword : .password)
                    Button(creating ? "Criar conta e fazer backup" : "Entrar") {
                        Task { await run {
                            if creating { try await account.register(user, password: password); account.message = "Conta criada e backup feito." }
                            else { try await account.signIn(user, password: password); account.message = account.backups.isEmpty ? "Entrou. Essa conta ainda não tem backup." : "Entrou. Escolha um backup abaixo para restaurar." }
                        } }
                    }.disabled(user.count < 3 || password.count < 6 || account.busy)
                } footer: {
                    Text(creating ? "Seus dados, histórico, rotina e configurações ficam salvos na nuvem. Se apagar o app ou trocar de instalação, entre com o mesmo usuário e senha e restaure." : "Entre com o usuário e a senha que você criou em outra instalação.")
                }
            }
            if account.busy { Section { HStack { ProgressView(); Text("Aguarde…") } } }
            if let m = account.message { Section { Text(m).font(.callout) } }
        }
        .navigationTitle("Conta e backup")
        .task { if account.signedIn { try? await account.loadBackups() } }
        .confirmationDialog("Restaurar este backup?", isPresented: Binding(get: { confirmRestore != nil }, set: { if !$0 { confirmRestore = nil } }), titleVisibility: .visible) {
            Button("Restaurar e substituir o que está aqui", role: .destructive) {
                guard let b = confirmRestore else { return }
                Task { await run { let n = try await account.restore(b); account.message = "Pronto! \(n) arquivos restaurados. Feche o app e abra de novo para tudo carregar." } }
            }
        } message: { Text("Tudo deste iPhone é trocado pelo backup.") }
    }
    private func run(_ work: () async throws -> Void) async {
        account.message = nil
        do { try await work() } catch { account.message = error.localizedDescription }
    }
}

/// Card em Hoje para quem ainda não tem conta: sem conta, reinstalar ou trocar de certificado pode apagar tudo.
struct AccountNudge: View {
    @EnvironmentObject var store: Store
    @ObservedObject var account = CloudAccount.shared
    @State private var open = false
    var body: some View {
        Button { open = true } label: {
            HStack(spacing: 12) {
                IconBadge(symbol: "person.crop.circle.badge.checkmark", tone: .green, size: 38)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Crie sua conta").font(.headline).foregroundStyle(ink)
                    Text("Usuário e senha + backup na nuvem. Se o app precisar ser reinstalado, você entra e volta tudo.").font(.caption).foregroundStyle(muted).multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").foregroundStyle(muted)
            }
        }.buttonStyle(.plain).panel()
        .sheet(isPresented: $open) { NavigationStack { CloudAccountView().toolbar { Button("Fechar") { open = false } } }.environmentObject(store) }
    }
}
