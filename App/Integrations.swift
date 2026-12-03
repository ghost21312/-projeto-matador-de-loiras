import SwiftUI
import CoreLocation

/// Tudo que o Medellin conecta fora do app, num lugar só.
struct IntegrationsView: View {
    @EnvironmentObject var store: Store
    @StateObject private var permissions = PermissionCenter()
    @ObservedObject var spotify = SpotifyService.shared
    @ObservedObject var account = CloudAccount.shared
    @State private var clientID = UserDefaults.standard.string(forKey: "mdl.spotify.client") ?? ""
    @State private var syncing = false
    @State private var syncNote: String?
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                group("Conta") {
                    NavigationLink { CloudAccountView() } label: {
                        row("person.crop.circle.badge.checkmark", .green, "Conta e backup na nuvem",
                            account.signedIn ? "@\(account.username) · backup \(account.lastBackup?.formatted(.relative(presentation: .named)) ?? "pendente")" : "Usuário e senha para nunca perder seus dados",
                            on: account.signedIn)
                    }.buttonStyle(.plain)
                }
                group("Saúde e relógio") { HealthCard() }
                group("Música") { spotifyCard }
                group("Apple") {
                    ForEach(Permission.available) { p in
                        Button { Task { await permissions.request(p); await permissions.refresh() } } label: {
                            row(p.symbol, p.tone, p.title, p.purpose, on: permissions.states[p] == .granted, denied: permissions.states[p] == .denied)
                        }.buttonStyle(.plain)
                    }
                    if CalendarSync.authorized {
                        Button {
                            Task { syncing = true; defer { syncing = false }
                                do { let n = try await CalendarSync.sync(store.db); syncNote = "\(n) atividades enviadas para o calendário MDL." } catch { syncNote = error.localizedDescription } }
                        } label: { Label(syncing ? "Enviando…" : "Enviar minha rotina para o app Calendário", systemImage: "calendar.badge.plus").font(.subheadline.weight(.semibold)) }
                        if let syncNote { Text(syncNote).font(.caption).foregroundStyle(muted) }
                    }
                    NavigationLink { LiveActivitySettings() } label: { row("bolt.horizontal.circle.fill", .lilac, "Tela de bloqueio e Dynamic Island", "Corrida e treino ao vivo", on: nil) }.buttonStyle(.plain)
                    NavigationLink { NotificationSettings() } label: { row("bell.and.waves.left.and.right.fill", .sand, "Tipos de notificação", "Escolher o que avisa e quando", on: nil) }.buttonStyle(.plain)
                    Button { if let u = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(u) } } label: {
                        row("location.fill", .blue, "Localização", "Corrida com GPS e chegada no ponto de encontro (Ajustes → Localização → Sempre)", on: [.authorizedAlways, .authorizedWhenInUse].contains(CLLocationManager().authorizationStatus))
                    }.buttonStyle(.plain)
                }
                group("Inteligência artificial") {
                    NavigationLink { AISettings() } label: { row("sparkles", .lilac, "Gemini", Gemini.available ? "Ativo: assistente, fotos de comida e resumos" : "Desligado", on: Gemini.available) }.buttonStyle(.plain)
                }
            }.padding()
        }
        .background(paper).navigationTitle("Integrações")
        .task { await permissions.refresh() }
    }

    private var spotifyCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            row("music.note", .green, "Spotify", spotify.connected ? "Conectado: música na corrida e no treino, trilha sonora no histórico" : "Mostra e controla a música na corrida e no treino (como no Strava)", on: spotify.connected)
            if spotify.connected {
                SpotifyMiniPlayer()
                Button("Desconectar Spotify", role: .destructive) { spotify.disconnect() }.font(.subheadline)
            } else {
                Button { Task { await spotify.connect() } } label: {
                    Label("Conectar Spotify", systemImage: "link").frame(maxWidth: .infinity)
                }.buttonStyle(SoftButtonStyle())
                if SpotifyService.clientID.isEmpty || !clientID.isEmpty {
                    DisclosureGroup("Configurar Client ID") {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("1. Entre em developer.spotify.com → Dashboard → Create app.\n2. Em Redirect URI coloque medellin://spotify e marque Web API e iOS.\n3. Copie o Client ID e cole aqui. Em modo de desenvolvimento, adicione o e-mail do Spotify de cada amigo em User Management.")
                                .font(.caption).foregroundStyle(muted)
                            TextField("Client ID", text: $clientID).textInputAutocapitalization(.never).autocorrectionDisabled().font(.callout.monospaced())
                                .onChange(of: clientID) { _, v in UserDefaults.standard.set(v.trimmingCharacters(in: .whitespaces), forKey: "mdl.spotify.client") }
                        }.padding(.top, 6)
                    }.font(.subheadline)
                }
            }
            if let p = spotify.problem { Text(p).font(.caption).foregroundStyle(Tone.rose.ink) }
        }
    }
    private func group<C: View>(_ title: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(muted).padding(.leading, 4)
            VStack(alignment: .leading, spacing: 12) { content() }.panel()
        }
    }
    private func row(_ symbol: String, _ tone: Tone, _ title: String, _ detail: String, on: Bool?, denied: Bool = false) -> some View {
        HStack(spacing: 12) {
            IconBadge(symbol: symbol, tone: tone, size: 40)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline).foregroundStyle(ink)
                Text(detail).font(.caption).foregroundStyle(muted).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 6)
            if let on {
                Text(on ? "Conectado" : denied ? "Abrir Ajustes" : "Conectar").font(.caption.weight(.bold))
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .background(Capsule().fill(on ? mint : Tone.blue.fill)).foregroundStyle(on ? accentInk : Tone.blue.ink)
            } else { Image(systemName: "chevron.right").foregroundStyle(muted) }
        }.contentShape(Rectangle())
    }
}
