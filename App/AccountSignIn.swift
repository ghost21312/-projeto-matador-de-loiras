import SwiftUI

/// Primeira tela do app: quem já tem conta entra e volta tudo da nuvem; quem é novo começa a configuração.
/// Evita criar uma conta nova sem querer depois de reinstalar (certificado revogado, troca de instalador).
struct WelcomeChoice: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var updates: UpdateCenter
    var startFresh: () -> Void
    @State private var signing = false
    @State private var shown = false
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Spacer(minLength: 30)
            LionMascot(size: 110, animated: true).frame(maxWidth: .infinity).scaleEffect(shown ? 1 : 0.6).opacity(shown ? 1 : 0)
            VStack(alignment: .leading, spacing: 8) {
                Text("Bem-vindo ao Medellin").font(.system(.largeTitle, design: .rounded).bold()).foregroundStyle(ink)
                Text("Já usava o app? Entre na sua conta e tudo volta como estava: rotina, treinos, histórico, fotos e grupo.")
                    .font(.title3).foregroundStyle(muted).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 10)
            Button { signing = true } label: {
                Label("Já tenho conta: entrar", systemImage: "person.crop.circle.badge.checkmark").font(.headline)
                    .frame(maxWidth: .infinity).padding(16).background(accent, in: RoundedRectangle(cornerRadius: 18, style: .continuous)).foregroundStyle(.white)
            }.buttonStyle(PressScale()).accessibilityIdentifier("entrar-conta")
            Button(action: startFresh) {
                Text("Sou novo: começar do zero").font(.headline).frame(maxWidth: .infinity).padding(16)
                    .background(.white, in: RoundedRectangle(cornerRadius: 18, style: .continuous)).foregroundStyle(ink)
            }.buttonStyle(PressScale()).accessibilityIdentifier("comecar")
            Text("Sem conta, reinstalar o app apaga os dados. Você cria a conta durante a configuração.").font(.caption).foregroundStyle(muted).frame(maxWidth: .infinity)
        }
        .padding(24).padding(.bottom, 12)
        .background(paper.ignoresSafeArea())
        .onAppear { withAnimation(.spring(duration: 0.7, bounce: 0.4).delay(0.1)) { shown = true } }
        .sheet(isPresented: $signing) {
            NavigationStack { AccountSignIn(onNoBackup: { signing = false; startFresh() }).toolbar { Button("Fechar") { signing = false } } }
                .environmentObject(store).environmentObject(updates)
        }
    }
}

/// Entrar com usuário e senha e restaurar o backup mais recente sozinho.
struct AccountSignIn: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var updates: UpdateCenter
    @Environment(\.dismiss) private var dismiss
    var onNoBackup: (() -> Void)? = nil
    @ObservedObject private var account = CloudAccount.shared
    @State private var user = ""
    @State private var password = ""
    @State private var stage = ""
    @State private var issue: String?
    @State private var working = false
    @State private var noBackup = false
    var body: some View {
        Form {
            Section {
                TextField("Usuário", text: $user).textInputAutocapitalization(.never).autocorrectionDisabled().textContentType(.username)
                SecureField("Senha", text: $password).textContentType(.password).submitLabel(.go).onSubmit { if ready { Task { await go() } } }
                Button { Task { await go() } } label: {
                    HStack { if working { ProgressView().padding(.trailing, 6) }; Text(working ? stage : "Entrar e restaurar").bold() }.frame(maxWidth: .infinity)
                }.disabled(!ready)
            } header: { Text("Sua conta do Medellin") } footer: {
                Text("O mesmo usuário e senha que você criou em Configurações → Conta e backup. O backup mais recente volta sozinho.")
            }
            if let issue { Section { Text(issue).foregroundStyle(Tone.rose.ink) } }
            if noBackup {
                Section {
                    Text("Você entrou, mas essa conta ainda não tem backup na nuvem. Continue a configuração: ela fica ligada a essa conta (mesmo grupo e ranking).")
                    Button("Continuar configuração") { if let next = onNoBackup { next() } else { dismiss() } }.bold()
                }
            }
        }
        .navigationTitle("Entrar")
        .navigationBarTitleDisplayMode(.inline)
        .interactiveDismissDisabled(working)
        .onAppear { if user.isEmpty { user = account.username } }
    }
    private var ready: Bool { user.trimmingCharacters(in: .whitespaces).count >= 3 && password.count >= 6 && !working }

    @MainActor private func go() async {
        issue = nil; noBackup = false; working = true
        defer { working = false }
        GroupService.shared.configure(updates.config)
        // Primeira abertura depois de instalar: o endereço do servidor ainda não chegou. Busca antes de entrar.
        if !GroupService.shared.configured { stage = "Conectando…"; await updates.check(); GroupService.shared.configure(updates.config) }
        do {
            stage = "Entrando…"
            try await account.signIn(user, password: password)
            guard let latest = account.backups.first else { noBackup = true; return }
            stage = "Baixando seus dados…"
            _ = try await account.restore(latest)
            // A restauração recarrega os dados: com eles no lugar, o app sai da configuração sozinho.
            UserDefaults.standard.set(true, forKey: "mdl.restoredFromCloud")
            dismiss()
        } catch {
            issue = error.localizedDescription
        }
    }
}
