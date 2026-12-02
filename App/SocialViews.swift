import SwiftUI
import MapKit
import SafariServices

// MARK: - Descobrir: buscar perfis, sugestões perto/parecidas, seguir e estrelas
struct DiscoverView: View {
    @EnvironmentObject var store: Store
    @ObservedObject var social = SocialStore.shared
    @State private var query = ""
    @State private var opened: ProfileID?
    @AppStorage("mdl.city") private var city = ""
    @State private var editingCity = false
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass").foregroundStyle(muted)
                TextField("Buscar pessoas pelo nome", text: $query).autocorrectionDisabled().submitLabel(.search)
                if !query.isEmpty { Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(muted) } }
            }
            .padding(14).background(.white, in: RoundedRectangle(cornerRadius: 18, style: .continuous)).shadow(color: .black.opacity(0.05), radius: 8, y: 3)
            .task(id: query) { try? await Task.sleep(for: .milliseconds(350)); await social.search(query) }
            if !query.isEmpty {
                if social.results.isEmpty { Text("Ninguém com esse nome ainda.").font(.subheadline).foregroundStyle(muted) }
                ForEach(social.results) { p in person(p) }
            } else {
                Button { editingCity = true } label: {
                    Label(city.isEmpty ? "Informe sua cidade para ver quem treina perto" : "Sua cidade: \(city)", systemImage: "mappin.and.ellipse").font(.subheadline)
                }
                if !social.friends.isEmpty {
                    Text("Amigos").font(.headline).foregroundStyle(ink)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 14) {
                            ForEach(social.friends) { f in
                                Button { opened = ProfileID(id: f.id) } label: {
                                    VStack(spacing: 6) { Avatar(member: f, size: 60); Text(f.name.split(separator: " ").first.map(String.init) ?? f.name).font(.caption).foregroundStyle(ink) }
                                }.buttonStyle(PressScale())
                            }
                        }
                    }
                }
                Text("Sugestões para seguir").font(.headline).foregroundStyle(ink)
                Text("Primeiro quem é da sua cidade, depois quem tem hábitos parecidos.").font(.caption).foregroundStyle(muted)
                if social.suggestions.isEmpty { Text("Ainda não há sugestões. Quando mais gente entrar no MDL, elas aparecem aqui.").font(.subheadline).foregroundStyle(muted).panel() }
                ForEach(social.suggestions) { p in person(p) }
            }
            if let p = social.problem { Text(p).font(.caption).foregroundStyle(Tone.rose.ink) }
        }
        .task { await social.loadFollows(); await social.suggest(city: city, interests: store.db.habits.filter(\.enabled).map(\.name)) }
        .sheet(item: $opened) { ProfileView(memberID: $0.id) }
        .alert("Sua cidade", isPresented: $editingCity) {
            TextField("Ex.: Vila Velha", text: $city)
            Button("Salvar") { Task { await social.publish(city: city, interests: store.db.habits.filter(\.enabled).map(\.name)); await social.suggest(city: city, interests: store.db.habits.filter(\.enabled).map(\.name)) } }
            Button("Cancelar", role: .cancel) {}
        } message: { Text("Aparece no seu perfil e serve para sugerir pessoas perto.") }
    }
    private func person(_ p: MemberProfile) -> some View {
        HStack(spacing: 12) {
            Button { opened = ProfileID(id: p.id) } label: {
                HStack(spacing: 12) {
                    Avatar(member: p, size: 48)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(p.name).font(.subheadline.weight(.semibold)).foregroundStyle(ink)
                        Text([p.city, "⭐ \(social.stars[p.id] ?? 0)", "\(social.followers[p.id] ?? 0) seguidores"].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
                            .font(.caption).foregroundStyle(muted).lineLimit(1)
                    }
                    Spacer()
                }.contentShape(Rectangle())
            }.buttonStyle(.plain)
            Button(social.following.contains(p.id) ? "Seguindo" : "Seguir") { Task { await social.toggleFollow(p.id) } }
                .font(.caption.weight(.bold)).padding(.horizontal, 12).padding(.vertical, 7)
                .background(social.following.contains(p.id) ? Tone.gray.fill : accent, in: Capsule())
                .foregroundStyle(social.following.contains(p.id) ? ink : .white)
        }.panel()
    }
}

// MARK: - Notícias do nicho, atualizadas a cada 2 h
struct NewsView: View {
    @ObservedObject var social = SocialStore.shared
    @AppStorage("mdl.city") private var city = ""
    @State private var reading: NewsItem?
    @State private var topic = "corrida"
    static let names = ["corrida": "Corrida", "academia": "Academia", "dieta": "Dieta", "livros": "Livros"]
    var topics: [String] { ["corrida", "academia", "dieta", "livros"] + social.news.keys.filter { $0.hasPrefix("cidade:") } }
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(topics, id: \.self) { t in Chip(title: Self.names[t] ?? (city.isEmpty ? "Minha cidade" : city), selected: topic == t) { topic = t } }
                }
            }
            if let t = social.news[topic], let date = ISO8601DateFormatter.flexible(t.fetched_at) {
                Text("Atualizado \(date.formatted(.relative(presentation: .named)))").font(.caption).foregroundStyle(muted)
            }
            if social.newsLoading && social.news.isEmpty { HStack { ProgressView(); Text("Buscando as melhores notícias…").foregroundStyle(muted) }.panel() }
            ForEach(social.news[topic]?.items ?? []) { n in
                Button { reading = n } label: { NewsCard(item: n) }.buttonStyle(PressScale())
            }
            if !social.newsLoading && (social.news[topic]?.items ?? []).isEmpty && !social.news.isEmpty {
                Text("Sem notícias novas nesse tema agora.").font(.subheadline).foregroundStyle(muted)
            }
        }
        .task { await social.loadNews(city: city) }
        .refreshable { await social.loadNews(city: city) }
        .sheet(item: $reading) { n in if let url = URL(string: n.link) { SafariView(url: url).ignoresSafeArea() } }
    }
}

struct NewsCard: View {
    var item: NewsItem
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let s = item.image, let url = URL(string: s) {
                Color.clear.frame(height: 170).overlay {
                    AsyncImage(url: url) { phase in
                        if let image = phase.image { image.resizable().scaledToFill() } else { Tone.gray.fill }
                    }
                }.clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
            Text(item.title).font(.headline).foregroundStyle(ink).multilineTextAlignment(.leading)
            if !item.summary.isEmpty { Text(item.summary).font(.subheadline).foregroundStyle(muted).lineLimit(3).multilineTextAlignment(.leading) }
            if let src = item.source, !src.isEmpty { Text(src).font(.caption.weight(.semibold)).foregroundStyle(accentInk) }
        }.panel()
    }
}

/// Abre a notícia dentro do app.
struct SafariView: UIViewControllerRepresentable {
    var url: URL
    func makeUIViewController(context: Context) -> SFSafariViewController { SFSafariViewController(url: url) }
    func updateUIViewController(_ c: SFSafariViewController, context: Context) {}
}

/// Destaques de notícias no Hoje (3 primeiras).
struct NewsHighlights: View {
    @ObservedObject var social = SocialStore.shared
    @AppStorage("mdl.city") private var city = ""
    @State private var reading: NewsItem?
    var body: some View {
        let items = ["corrida", "academia", "dieta", "livros"].compactMap { social.news[$0]?.items.first }
        VStack(alignment: .leading, spacing: 10) {
            if !items.isEmpty {
                HStack { Text("Notícias do dia").font(.headline).foregroundStyle(ink); Spacer(); Image(systemName: "newspaper").foregroundStyle(accentInk) }
                ForEach(items.prefix(3)) { n in
                    Button { reading = n } label: {
                        HStack(spacing: 12) {
                            if let s = n.image, let url = URL(string: s) {
                                AsyncImage(url: url) { p in if let i = p.image { i.resizable().scaledToFill() } else { Tone.gray.fill } }
                                    .frame(width: 64, height: 64).clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            }
                            VStack(alignment: .leading, spacing: 3) {
                                Text(NewsView.names[n.topic] ?? "").font(.caption2.weight(.bold)).foregroundStyle(accentInk)
                                Text(n.title).font(.subheadline.weight(.semibold)).foregroundStyle(ink).lineLimit(2).multilineTextAlignment(.leading)
                            }
                            Spacer(minLength: 0)
                        }
                    }.buttonStyle(.plain)
                }
            }
        }
        .padding(items.isEmpty ? 0 : 18).frame(maxWidth: .infinity, alignment: .leading)
        .background { if !items.isEmpty { RoundedRectangle(cornerRadius: 24, style: .continuous).fill(.white).shadow(color: .black.opacity(0.05), radius: 10, y: 4) } }
        .task { if social.news.isEmpty { await social.loadNews(city: city) } }
        .sheet(item: $reading) { n in if let url = URL(string: n.link) { SafariView(url: url).ignoresSafeArea() } }
    }
}

// MARK: - Convite de corrida em grupo
struct InviteID: Identifiable { var id: String }

/// Card de aceitar/recusar (aberto pela notificação ou pelo Hoje).
struct InviteCard: View {
    @Environment(\.dismiss) var dismiss
    @ObservedObject var social = SocialStore.shared
    var inviteID: String
    var invite: RunInvite? { social.invites.first { $0.id == inviteID } }
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let i = invite {
                let who = social.profile(i.from_user)
                HStack(spacing: 12) {
                    Avatar(member: who, size: 54)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(who?.name ?? "Um amigo") te chamou para correr").font(.headline).foregroundStyle(ink)
                        Text(i.start?.formatted(.dateTime.weekday(.wide).hour().minute()) ?? "").font(.subheadline).foregroundStyle(muted)
                    }
                }
                if let lat = i.lat, let lon = i.lon {
                    let c = CLLocationCoordinate2D(latitude: lat, longitude: lon)
                    Map(initialPosition: .region(MKCoordinateRegion(center: c, latitudinalMeters: 800, longitudinalMeters: 800))) {
                        Marker(i.place.isEmpty ? "Partida" : i.place, systemImage: "figure.run", coordinate: c).tint(.orange)
                    }.frame(height: 200).clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                }
                if !i.place.isEmpty { Label(i.place, systemImage: "mappin.and.ellipse").font(.subheadline).foregroundStyle(ink) }
                if i.status == "pending" && i.to_user == GroupService.shared.userID {
                    HStack(spacing: 10) {
                        Button("Aceitar") { Task { await social.respond(i, accept: true); dismiss() } }.buttonStyle(SoftButtonStyle())
                        Button("Recusar") { Task { await social.respond(i, accept: false); dismiss() } }.buttonStyle(SoftButtonStyle(prominent: false))
                    }
                    Text("Aceitando, o app avisa no horário e quando você chegar no ponto de partida.").font(.caption).foregroundStyle(muted)
                } else {
                    Label(i.status == "accepted" ? "Confirmada" : i.status == "declined" ? "Recusada" : "Aguardando resposta", systemImage: "info.circle").foregroundStyle(muted)
                }
            } else {
                ProgressView().frame(maxWidth: .infinity)
            }
        }
        .padding(22).presentationDetents([.medium, .large])
        .task { if invite == nil { await social.loadInvites() } }
    }
}

/// Convidar amigos: escolher pessoas, horário e ponto de partida.
struct GroupRunSheet: View {
    @Environment(\.dismiss) var dismiss
    @ObservedObject var social = SocialStore.shared
    @ObservedObject var tracker = RunTracker.shared
    @State private var chosen: Set<String> = []
    @State private var time = Calendar.current.date(bySettingHour: 6, minute: 30, second: 0, of: Date.now.addingTimeInterval(Date.now.timeIntervalSince(Calendar.current.startOfDay(for: .now)) > 6.5 * 3600 ? 86400 : 0)) ?? .now
    @State private var place = ""
    @State private var camera: MapCameraPosition = .userLocation(fallback: .automatic)
    @State private var pin: CLLocationCoordinate2D?
    @State private var sending = false
    @State private var sent = false
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Quem vai").font(.headline).foregroundStyle(ink)
                        if social.friends.isEmpty { Text("Siga pessoas em Grupo → Descobrir. Quem se segue de volta (ou é do seu grupo) aparece aqui.").font(.subheadline).foregroundStyle(muted) }
                        ForEach(social.friends) { f in
                            Button { if chosen.contains(f.id) { chosen.remove(f.id) } else { chosen.insert(f.id) } } label: {
                                HStack(spacing: 12) {
                                    Avatar(member: f, size: 40)
                                    Text(f.name).foregroundStyle(ink)
                                    Spacer()
                                    Image(systemName: chosen.contains(f.id) ? "checkmark.circle.fill" : "plus.circle").font(.title3).foregroundStyle(chosen.contains(f.id) ? accent : muted)
                                }
                            }.buttonStyle(.plain)
                        }
                    }.panel()
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Quando").font(.headline).foregroundStyle(ink)
                        DatePicker("Horário", selection: $time, in: Date.now..., displayedComponents: [.date, .hourAndMinute])
                    }.panel()
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Ponto de partida").font(.headline).foregroundStyle(ink)
                        TextField("Ex.: Praia da Costa, quiosque 5", text: $place).padding(12).background(paper, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        MapReader { proxy in
                            Map(position: $camera) {
                                UserAnnotation()
                                if let pin { Marker("Partida", systemImage: "figure.run", coordinate: pin).tint(.orange) }
                            }
                            .onTapGesture { p in if let c = proxy.convert(p, from: .local) { pin = c } }
                        }
                        .frame(height: 220).clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                        Text(pin == nil ? "Toque no mapa para marcar o ponto (ou use onde você está)." : "Ponto marcado.").font(.caption).foregroundStyle(muted)
                        Button("Usar onde estou agora") { if let f = tracker.fix { pin = f.coordinate } }.font(.subheadline)
                    }.panel()
                    if sent { Label("Convite enviado! Eles recebem um aviso ao abrir o app.", systemImage: "checkmark.circle.fill").foregroundStyle(accentInk) }
                    if let p = social.problem { Text(p).font(.caption).foregroundStyle(Tone.rose.ink) }
                }.padding(20).padding(.bottom, 80)
            }
            .background(paper)
            .safeAreaInset(edge: .bottom) {
                Button(sending ? "Enviando…" : "Convidar \(chosen.count) \(chosen.count == 1 ? "pessoa" : "pessoas")") {
                    sending = true
                    Task {
                        do { try await social.invite(Array(chosen), at: time, place: place, coordinate: pin ?? tracker.fix?.coordinate); sent = true; try? await Task.sleep(for: .seconds(1)); dismiss() }
                        catch { social.problem = error.localizedDescription }
                        sending = false
                    }
                }.buttonStyle(SoftButtonStyle()).disabled(chosen.isEmpty || sending)
                    .padding(.horizontal, 20).padding(.vertical, 10).background(paper.opacity(0.96))
            }
            .navigationTitle("Corrida em grupo").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } } }
            .task { tracker.prepare(); await social.loadFollows() }
            .onDisappear { tracker.stopPreview() }
        }
    }
}

/// Convites pendentes/confirmados no Hoje.
struct InvitesStrip: View {
    @ObservedObject var social = SocialStore.shared
    @State private var opened: InviteID?
    var body: some View {
        let me = GroupService.shared.userID
        let list = social.invites.filter { $0.status != "declined" && $0.status != "cancelled" && ($0.start ?? .distantPast) > Date.now.addingTimeInterval(-3600) }
        VStack(spacing: 10) {
            ForEach(list) { i in
                let other = social.profile(i.from_user == me ? i.to_user : i.from_user)
                Button { opened = InviteID(id: i.id) } label: {
                    HStack(spacing: 12) {
                        IconBadge(symbol: "figure.run.circle.fill", tone: .sand, size: 42)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(i.to_user == me && i.status == "pending" ? "\(other?.name ?? "Amigo") te chamou para correr" : "Corrida com \(other?.name ?? "amigo")")
                                .font(.headline).foregroundStyle(ink)
                            Text((i.start?.formatted(.dateTime.weekday(.abbreviated).hour().minute()) ?? "") + (i.place.isEmpty ? "" : " · \(i.place)") + " · " + (i.status == "accepted" ? "confirmada" : "pendente"))
                                .font(.caption).foregroundStyle(muted)
                        }
                        Spacer()
                        Image(systemName: "chevron.right").foregroundStyle(muted)
                    }.panel(i.status == "pending" && i.to_user == me ? sand : .white)
                }.buttonStyle(PressScale())
            }
        }
        .sheet(item: $opened) { InviteCard(inviteID: $0.id) }
    }
}

/// Amigos correndo agora: rastro e bolinha de cada um, com a cor da pessoa.
@MainActor enum FriendsRunLayer {
    static func color(_ id: String) -> Color { Color(hex: SocialStore.shared.profile(id)?.color ?? "#3B82F6") }
}
