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
                if social.suggestions.isEmpty { Text("Ainda não há sugestões. Quando mais gente entrar no Medellin, elas aparecem aqui.").font(.subheadline).foregroundStyle(muted).panel() }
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
                        Text([p.handle.map { "@" + $0 }, p.city, "⭐ \(social.stars[p.id] ?? 0)", "\(social.followers[p.id] ?? 0) seguidores"].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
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

// MARK: - Jornal: notícias do nicho (corrida, academia, dieta, livros e região), atualizadas a cada 2 h
extension String {
    /// Corrige entidades HTML que sobraram (ex.: "N&#250;bia").
    var htmlDecoded: String {
        guard contains("&") else { return self }
        var out = self
        while let r = out.range(of: "&#[0-9]+;", options: .regularExpression) {
            let n = Int(out[r].dropFirst(2).dropLast()) ?? 32
            out.replaceSubrange(r, with: String(UnicodeScalar(UInt32(n)).map(Character.init) ?? " "))
        }
        for (k, v) in ["&amp;": "&", "&quot;": "\"", "&#39;": "'", "&apos;": "'", "&lt;": "<", "&gt;": ">", "&nbsp;": " "] { out = out.replacingOccurrences(of: k, with: v) }
        return out
    }
}

struct NewsView: View {
    @ObservedObject var social = SocialStore.shared
    @AppStorage("mdl.city") private var city = ""
    @State private var topic = "todas"
    static let names = ["corrida": "Corrida", "academia": "Academia", "dieta": "Dieta", "livros": "Livros"]
    static func name(_ t: String) -> String { names[t] ?? (t.hasPrefix("cidade:") ? String(t.dropFirst(7)).capitalized : t) }
    var regionKeys: [String] { social.news.keys.filter { $0.hasPrefix("cidade:") }.sorted() }
    var topics: [String] { ["todas"] + regionKeys + ["corrida", "academia", "dieta", "livros"] }
    var items: [NewsItem] {
        if topic != "todas" { return social.news[topic]?.items ?? [] }
        // Capa: destaques de cada editoria, intercalados (região primeiro).
        let lists = (regionKeys + ["corrida", "academia", "dieta", "livros"]).map { social.news[$0]?.items ?? [] }
        var out: [NewsItem] = []
        for i in 0..<8 { for l in lists where i < l.count && !out.contains(where: { $0.link == l[i].link }) { out.append(l[i]) } }
        return out.filter { $0.image != nil } + out.filter { $0.image == nil }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Jornal Medellin").font(.system(size: 34, weight: .black, design: .serif)).foregroundStyle(ink)
                let updated = social.news.values.compactMap { ISO8601DateFormatter.flexible($0.fetched_at) }.max()
                Text(Date.now.formatted(.dateTime.weekday(.wide).day().month(.wide)).capitalized + (updated.map { " · atualizado \($0.formatted(.relative(presentation: .named)))" } ?? ""))
                    .font(.caption).foregroundStyle(muted)
                Rectangle().fill(ink).frame(height: 2).padding(.top, 6)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) { ForEach(topics, id: \.self) { t in Chip(title: t == "todas" ? "Capa" : Self.name(t), selected: topic == t) { withAnimation { topic = t } } } }
            }
            if social.newsLoading && social.news.isEmpty { HStack { ProgressView(); Text("Montando o jornal de hoje…").foregroundStyle(muted) }.panel() }
            let list = items
            if let hero = list.first {
                NavigationLink { NewsArticleView(item: hero) } label: { NewsHero(item: hero) }.buttonStyle(PressScale())
            }
            ForEach(list.dropFirst()) { n in
                NavigationLink { NewsArticleView(item: n) } label: { NewsRow(item: n) }.buttonStyle(PressScale())
            }
            if !social.newsLoading && list.isEmpty && !social.news.isEmpty { Text("Sem notícias novas nessa editoria agora.").font(.subheadline).foregroundStyle(muted) }
        }
        .task { if social.news.isEmpty { await social.loadNews(city: city) } }
    }
}

private struct NewsImage: View {
    var url: String?
    var body: some View {
        Color.clear.overlay {
            if let s = url, let u = URL(string: s) {
                AsyncImage(url: u) { p in if let i = p.image { i.resizable().scaledToFill() } else { Tone.gray.fill } }
            } else { LinearGradient(colors: [mint, lilac], startPoint: .topLeading, endPoint: .bottomTrailing).overlay(Image(systemName: "newspaper").font(.largeTitle).foregroundStyle(muted)) }
        }.clipped()
    }
}

struct NewsHero: View {
    var item: NewsItem
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if item.image != nil { NewsImage(url: item.image).frame(height: 210).clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous)) }
            Text(NewsView.name(item.topic).uppercased()).font(.caption.weight(.heavy)).tracking(1).foregroundStyle(accentInk)
            Text(item.title.htmlDecoded).font(.system(size: 24, weight: .bold, design: .serif)).foregroundStyle(ink).multilineTextAlignment(.leading)
            if !item.summary.isEmpty { Text(item.summary.htmlDecoded).font(.system(.body, design: .serif)).foregroundStyle(muted).lineLimit(4).multilineTextAlignment(.leading) }
            if let src = item.source, !src.isEmpty { Text(src.htmlDecoded).font(.caption.weight(.semibold)).foregroundStyle(muted) }
        }.panel()
    }
}

struct NewsRow: View {
    var item: NewsItem
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 5) {
                Text(NewsView.name(item.topic).uppercased()).font(.caption2.weight(.heavy)).tracking(1).foregroundStyle(accentInk)
                Text(item.title.htmlDecoded).font(.system(size: 17, weight: .semibold, design: .serif)).foregroundStyle(ink).lineLimit(3).multilineTextAlignment(.leading)
                if !item.summary.isEmpty { Text(item.summary.htmlDecoded).font(.caption).foregroundStyle(muted).lineLimit(2).multilineTextAlignment(.leading) }
            }
            Spacer(minLength: 0)
            if item.image != nil { NewsImage(url: item.image).frame(width: 92, height: 92).clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous)) }
        }.panel()
    }
}

/// Matéria dentro do app: resumo em formato de jornal e botão para o site original no fim.
struct NewsArticleView: View {
    var item: NewsItem
    @ObservedObject var social = SocialStore.shared
    @State private var body_: ArticleBody?
    @State private var loading = true
    @State private var site = false
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if item.image != nil { NewsImage(url: item.image).frame(height: 240) } else { Color.clear.frame(height: 90) }
                VStack(alignment: .leading, spacing: 12) {
                    Text(NewsView.name(item.topic).uppercased()).font(.caption.weight(.heavy)).tracking(1).foregroundStyle(accentInk)
                    Text(item.title.htmlDecoded).font(.system(size: 28, weight: .bold, design: .serif)).foregroundStyle(ink)
                    if let lead = body_?.lead, !lead.isEmpty { Text(lead).font(.system(.title3, design: .serif).italic()).foregroundStyle(muted) }
                    HStack(spacing: 6) {
                        if let src = item.source, !src.isEmpty { Text(src.htmlDecoded).fontWeight(.semibold) }
                        if let d = item.date.flatMap(Self.date) { Text("·"); Text(d.formatted(date: .abbreviated, time: .shortened)) }
                    }.font(.caption).foregroundStyle(muted)
                    Rectangle().fill(Tone.gray.fill).frame(height: 1)
                    if loading { HStack { ProgressView(); Text("Preparando a matéria…").font(.subheadline).foregroundStyle(muted) } }
                    let paragraphs = body_?.paragraphs ?? []
                    if paragraphs.isEmpty && !loading {
                        Text(item.summary.isEmpty ? "Resumo indisponível para esta matéria." : item.summary.htmlDecoded).font(.system(.body, design: .serif)).foregroundStyle(ink).lineSpacing(5)
                    }
                    ForEach(Array(paragraphs.enumerated()), id: \.offset) { _, p in
                        Text(p).font(.system(.body, design: .serif)).foregroundStyle(ink).lineSpacing(5)
                    }
                    if body_?.ok == true { Text("Resumo feito por IA a partir da matéria original.").font(.caption2).foregroundStyle(muted) }
                }.padding(.horizontal, 20)
            }.padding(.bottom, 100)
        }
        .background(paper).ignoresSafeArea(edges: .top)
        .safeAreaInset(edge: .bottom) {
            Button { site = true } label: { Label("Ler a matéria completa no site", systemImage: "safari") }
                .buttonStyle(SoftButtonStyle()).padding(.horizontal, 20).padding(.vertical, 10).background(paper.opacity(0.96))
        }
        .sheet(isPresented: $site) { if let url = URL(string: item.link) { SafariView(url: url).ignoresSafeArea() } }
        .task { body_ = await social.article(item); loading = false }
    }
    static func date(_ s: String) -> Date? {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
        return f.date(from: s) ?? ISO8601DateFormatter.flexible(s)
    }
}

/// Abre a notícia dentro do app.
struct SafariView: UIViewControllerRepresentable {
    var url: URL
    func makeUIViewController(context: Context) -> SFSafariViewController { SFSafariViewController(url: url) }
    func updateUIViewController(_ c: SFSafariViewController, context: Context) {}
}

/// Destaques no Hoje: toque abre o jornal completo.
struct NewsHighlights: View {
    @ObservedObject var social = SocialStore.shared
    @AppStorage("mdl.city") private var city = ""
    @State private var open = false
    var body: some View {
        let keys = social.news.keys.filter { $0.hasPrefix("cidade:") }.sorted() + ["corrida", "academia", "dieta", "livros"]
        let items = keys.compactMap { social.news[$0]?.items.first }
        Button { open = true } label: {
            VStack(alignment: .leading, spacing: 10) {
                if !items.isEmpty {
                    HStack {
                        Text("Notícias do dia").font(.headline).foregroundStyle(ink); Spacer()
                        Text("Abrir jornal").font(.caption.weight(.semibold)).foregroundStyle(accentInk)
                        Image(systemName: "chevron.right").font(.caption).foregroundStyle(accentInk)
                    }
                    ForEach(items.prefix(3)) { n in
                        HStack(spacing: 12) {
                            if n.image != nil { NewsImage(url: n.image).frame(width: 64, height: 64).clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous)) }
                            VStack(alignment: .leading, spacing: 3) {
                                Text(NewsView.name(n.topic)).font(.caption2.weight(.bold)).foregroundStyle(accentInk)
                                Text(n.title.htmlDecoded).font(.subheadline.weight(.semibold)).foregroundStyle(ink).lineLimit(2).multilineTextAlignment(.leading)
                            }
                            Spacer(minLength: 0)
                        }
                    }
                }
            }
            .padding(items.isEmpty ? 0 : 18).frame(maxWidth: .infinity, alignment: .leading)
            .background { if !items.isEmpty { RoundedRectangle(cornerRadius: 24, style: .continuous).fill(.white).shadow(color: .black.opacity(0.05), radius: 10, y: 4) } }
        }.buttonStyle(PressScale())
        .task { if social.news.isEmpty { await social.loadNews(city: city) } }
        .fullScreenCover(isPresented: $open) {
            NavigationStack {
                ScrollView { NewsView().padding(.horizontal, 16).padding(.bottom, 30) }
                    .background(paper)
                    .refreshable { await social.loadNews(city: city) }
                    .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Fechar") { open = false } } }
            }
        }
    }
}

// MARK: - Convite de corrida em grupo
struct InviteID: Identifiable { var id: String }

/// Card de aceitar/recusar (aberto pela notificação ou pelo Hoje).
struct InviteCard: View {
    @Environment(\.dismiss) var dismiss
    @ObservedObject var social = SocialStore.shared
    @State private var cancelError: String?
    @State private var adding = false
    var inviteID: String
    var invite: RunInvite? { social.invites.first { $0.id == inviteID } }
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let i = invite {
                let outgoing = i.from_user == GroupService.shared.userID
                let who = social.profile(outgoing ? i.to_user : i.from_user)
                HStack(spacing: 12) {
                    Avatar(member: who, size: 54)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(outgoing ? "Seu convite para \(who?.name ?? "um amigo")" : "\(who?.name ?? "Um amigo") te chamou para \(i.isGym ? "treinar" : "correr")").font(.headline).foregroundStyle(ink)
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
                if let d = i.detail, !d.isEmpty { Label(d, systemImage: i.isGym ? "dumbbell.fill" : "point.topleft.down.to.point.bottomright.curvepath").font(.subheadline).foregroundStyle(ink) }
                if let m = i.message, !m.isEmpty { Text("“\(m)”").font(.subheadline.italic()).foregroundStyle(muted) }
                WhoIsGoing(invite: i)
                if i.status == "accepted" || (outgoing && i.status == "pending") {
                    Button { adding = true } label: { Label("Adicionar mais gente", systemImage: "person.badge.plus") }
                        .buttonStyle(SoftButtonStyle(prominent: false))
                        .sheet(isPresented: $adding) { GroupRunSheet(from: i) }
                }
                if i.status == "pending" && i.to_user == GroupService.shared.userID {
                    HStack(spacing: 10) {
                        Button("Aceitar") { Task { await social.respond(i, accept: true); dismiss() } }.buttonStyle(SoftButtonStyle())
                        Button("Recusar") { Task { await social.respond(i, accept: false); dismiss() } }.buttonStyle(SoftButtonStyle(prominent: false))
                    }
                    Text("Aceitando, o app avisa no horário e quando você chegar no ponto de partida.").font(.caption).foregroundStyle(muted)
                } else {
                    if i.status == "accepted", let start = i.start, start.timeIntervalSinceNow < 3600, start.timeIntervalSinceNow > -3 * 3600 {
                        VStack(alignment: .leading, spacing: 10) {
                            Label(i.place.isEmpty ? "Para iniciar, chegue no local marcado" : "Para iniciar, chegue em \(i.place)", systemImage: "mappin.and.ellipse")
                                .font(.subheadline.weight(.medium)).foregroundStyle(ink)
                            Text("ou").font(.caption).foregroundStyle(muted)
                            Button {
                                dismiss()
                                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { AppRouter.shared.open(i.isGym ? "treino" : "run") }
                            } label: {
                                Label("Iniciar agora!", systemImage: "play.fill").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 6)
                            }
                            .buttonStyle(.borderedProminent).tint(.green)
                            .accessibilityIdentifier("invite.startNow")
                        }.padding(14).background(Color.green.opacity(0.08), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    }
                    Label(i.status == "accepted" ? "Confirmada" : i.status == "declined" ? "Recusada" : i.status == "cancelled" ? "Cancelado" : "Aguardando resposta", systemImage: "info.circle").foregroundStyle(muted)
                    if (outgoing && i.status == "pending") || i.status == "accepted" {
                        Button(i.status == "accepted" ? "Cancelar \(i.isGym ? "treino" : "corrida")" : "Cancelar convite", role: .destructive) {
                            Task {
                                do { try await social.cancel(i); dismiss() }
                                catch { cancelError = "Confira o estado do convite e tente novamente." }
                            }
                        }
                        if let cancelError { Text(cancelError).font(.caption).foregroundStyle(.red) }
                    }
                }
            } else {
                ProgressView().frame(maxWidth: .infinity)
            }
        }
        .padding(22).presentationDetents([.medium, .large])
        .task { if invite == nil { await social.loadInvites() } }
    }
}

/// Mesma atividade (mesmo tipo e minuto) que eu enxergo: quem já está convidado ou confirmado.
extension SocialStore {
    func sameActivity(_ i: RunInvite) -> [RunInvite] {
        let minute = Int((i.start ?? .distantPast).timeIntervalSince1970 / 60)
        return invites.filter { ($0.kind ?? "run") == (i.kind ?? "run") && Int(($0.start ?? .distantPast).timeIntervalSince1970 / 60) == minute && ["pending", "accepted"].contains($0.status) }
    }
}

/// Lista "Quem vai" de uma corrida/treino em grupo.
struct WhoIsGoing: View {
    @ObservedObject var social = SocialStore.shared
    var invite: RunInvite
    var body: some View {
        let me = GroupService.shared.userID
        let same: [RunInvite] = social.sameActivity(invite)
        let ids: [String] = Array(Set(same.flatMap { [$0.from_user, $0.to_user] }.filter { $0 != me })).sorted()
        if ids.count > 1 {
            VStack(alignment: .leading, spacing: 8) {
                Text("Quem vai").font(.subheadline.weight(.semibold)).foregroundStyle(muted)
                ForEach(ids, id: \.self) { id in row(id, same) }
            }
        }
    }
    private func row(_ id: String, _ same: [RunInvite]) -> some View {
        let confirmed: Bool = same.first { $0.from_user == id || $0.to_user == id }?.status == "accepted"
        let person: MemberProfile? = social.profile(id)
        return HStack(spacing: 10) {
            Avatar(member: person, size: 30)
            Text(person?.name ?? "Amigo").font(.subheadline).foregroundStyle(ink)
            Spacer()
            Text(confirmed ? "confirmado" : "pendente").font(.caption.weight(.semibold)).foregroundStyle(confirmed ? accentInk : muted)
        }
    }
}

/// Convidar amigos: escolher pessoas, horário e ponto de partida.
struct GroupRunSheet: View {
    @Environment(\.dismiss) var dismiss
    @ObservedObject var social = SocialStore.shared
    @ObservedObject var tracker = RunTracker.shared
    var preset: String? = nil
    var presetKind = "run"
    /// Adicionar gente depois: mesmo horário, local e treino do convite existente.
    var from: RunInvite? = nil
    @State private var chosen: Set<String> = []
    @State private var kind = "run"
    @State private var detail = ""
    @State private var message = ""
    @State private var time = Calendar.current.date(bySettingHour: 6, minute: 30, second: 0, of: Date.now.addingTimeInterval(Date.now.timeIntervalSince(Calendar.current.startOfDay(for: .now)) > 6.5 * 3600 ? 86400 : 0)) ?? .now
    @State private var place = ""
    @State private var camera: MapCameraPosition = .userLocation(fallback: .automatic)
    @State private var pin: CLLocationCoordinate2D?
    @State private var sending = false
    @State private var sent = false
    /// Quem já está nessa atividade (não aparece para convidar de novo).
    var going: Set<String> { guard let from else { return [] }; return Set(social.sameActivity(from).flatMap { [$0.from_user, $0.to_user] }) }
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Picker("Atividade", selection: $kind) { Text("Correr").tag("run"); Text("Treinar").tag("gym") }.pickerStyle(.segmented)
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Quem vai").font(.headline).foregroundStyle(ink)
                        if social.friends.isEmpty { Text("Siga pessoas em Grupo → Descobrir. Quem se segue de volta (ou é do seu grupo) aparece aqui.").font(.subheadline).foregroundStyle(muted) }
                        ForEach(social.friends) { f in
                            let already = going.contains(f.id)
                            Button { if chosen.contains(f.id) { chosen.remove(f.id) } else { chosen.insert(f.id) } } label: {
                                HStack(spacing: 12) {
                                    Avatar(member: f, size: 40)
                                    Text(f.name).foregroundStyle(ink)
                                    Spacer()
                                    if already { Text("Já convidado").font(.caption.weight(.semibold)).foregroundStyle(accentInk) }
                                    else { Image(systemName: chosen.contains(f.id) ? "checkmark.circle.fill" : "plus.circle").font(.title3).foregroundStyle(chosen.contains(f.id) ? accent : muted) }
                                }
                            }.buttonStyle(.plain).disabled(already)
                        }
                    }.panel()
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Quando").font(.headline).foregroundStyle(ink)
                        DatePicker("Horário", selection: $time, in: Date.now..., displayedComponents: [.date, .hourAndMinute])
                    }.panel()
                    VStack(alignment: .leading, spacing: 10) {
                        Text(kind == "gym" ? "Treino" : "Percurso").font(.headline).foregroundStyle(ink)
                        TextField(kind == "gym" ? "Ex.: Peito e tríceps" : "Ex.: 5 km", text: $detail).padding(12).background(paper, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        TextField("Mensagem (opcional)", text: $message).padding(12).background(paper, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }.panel()
                    VStack(alignment: .leading, spacing: 10) {
                        Text(kind == "gym" ? "Academia / local" : "Ponto de partida").font(.headline).foregroundStyle(ink)
                        TextField(kind == "gym" ? "Ex.: Smart Fit Praia da Costa" : "Ex.: Praia da Costa, quiosque 5", text: $place).padding(12).background(paper, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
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
                    if sent { Label("Convite enviado", systemImage: "checkmark.circle.fill").foregroundStyle(accentInk) }
                    if let p = social.problem { Text(p).font(.caption).foregroundStyle(Tone.rose.ink) }
                }.padding(20).padding(.bottom, 80)
            }
            .background(paper)
            .safeAreaInset(edge: .bottom) {
                Button(sending ? "Enviando…" : "Convidar \(chosen.count) \(chosen.count == 1 ? "pessoa" : "pessoas")") {
                    sending = true
                    Task {
                        do { try await social.invite(Array(chosen), at: time, place: place, coordinate: pin ?? tracker.fix?.coordinate, kind: kind, detail: detail, message: message); sent = true; try? await Task.sleep(for: .seconds(1)); dismiss() }
                        catch { social.problem = error.localizedDescription }
                        sending = false
                    }
                }.buttonStyle(SoftButtonStyle()).disabled(chosen.isEmpty || sending || sent)
                    .padding(.horizontal, 20).padding(.vertical, 10).background(paper.opacity(0.96))
            }
            .navigationTitle(from != nil ? "Adicionar pessoas" : kind == "gym" ? "Treino junto" : "Corrida em grupo").navigationBarTitleDisplayMode(.inline)
            .onAppear {
                kind = presetKind; if let preset { chosen = [preset] }
                if let i = from {
                    kind = i.isGym ? "gym" : "run"
                    if let start = i.start { time = max(start, .now.addingTimeInterval(60)) }
                    place = i.place; detail = i.detail ?? ""; message = i.message ?? ""
                    if let lat = i.lat, let lon = i.lon { pin = CLLocationCoordinate2D(latitude: lat, longitude: lon); camera = .region(MKCoordinateRegion(center: pin!, latitudinalMeters: 800, longitudinalMeters: 800)) }
                }
            }
            .sensoryFeedback(.success, trigger: sent)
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
    @State private var confirmCancel: RunInvite?
    @State private var addingTo: RunInvite?
    /// Esconde pendentes repetidos quando já há um confirmado com a mesma pessoa no mesmo horário.
    static func visible(_ all: [RunInvite], me: String?) -> [RunInvite] {
        let live = all.filter { $0.status == "pending" || $0.status == "accepted" }
            .filter { ($0.start ?? .distantPast) > Date.now.addingTimeInterval(-3600) }
        func key(_ i: RunInvite) -> String {
            let other = i.from_user == me ? i.to_user : i.from_user
            return "\(other)|\(i.kind ?? "run")|\(Int((i.start ?? .distantPast).timeIntervalSince1970 / 60))"
        }
        let confirmed = Set(live.filter { $0.status == "accepted" }.map(key))
        var seen = Set<String>()
        return live.filter { i in
            if i.status == "pending" && confirmed.contains(key(i)) { return false }
            let k = key(i) + i.status
            return seen.insert(k).inserted
        }
    }
    var body: some View {
        let me = GroupService.shared.userID
        VStack(spacing: 10) {
            ForEach(Self.visible(social.invites, me: me)) { i in
                row(i, me: me)
            }
        }
        .sheet(item: $opened) { InviteCard(inviteID: $0.id) }
        .sheet(item: Binding(get: { addingTo.map { InviteID(id: $0.id) } }, set: { if $0 == nil { addingTo = nil } })) { _ in if let i = addingTo { GroupRunSheet(from: i) } }
        .confirmationDialog(confirmCancel.map { $0.status == "accepted" ? "Cancelar \($0.isGym ? "o treino" : "a corrida")?" : "Cancelar o convite?" } ?? "",
                            isPresented: Binding(get: { confirmCancel != nil }, set: { if !$0 { confirmCancel = nil } }), titleVisibility: .visible) {
            if let i = confirmCancel {
                Button(i.status == "accepted" ? "Cancelar \(i.isGym ? "treino" : "corrida")" : (i.to_user == me ? "Recusar convite" : "Excluir convite"), role: .destructive) {
                    Task { await social.remove(i) }
                }
            }
            Button("Manter", role: .cancel) {}
        } message: { Text("A outra pessoa é avisada.") }
    }
    @ViewBuilder func row(_ i: RunInvite, me: String?) -> some View {
        let other = social.profile(i.from_user == me ? i.to_user : i.from_user)
        let name = other?.name.split(separator: " ").first.map(String.init) ?? "amigo"
        let what = i.isGym ? "Treino" : "Corrida"
        let accepted = i.status == "accepted"
        let incoming = i.to_user == me && !accepted
        let title: String = accepted ? "\(what) confirmad\(i.isGym ? "o" : "a") com \(name)" : incoming ? "\(name) te chamou para \(i.isGym ? "treinar" : "correr")" : "Aguardando \(name) responder"
        let when: String = i.start.map(SocialStore.when) ?? ""
        Button { opened = InviteID(id: i.id) } label: {
            HStack(spacing: 12) {
                ZStack(alignment: .bottomTrailing) {
                    Avatar(member: other, size: 44)
                    Image(systemName: accepted ? "checkmark.circle.fill" : incoming ? "envelope.circle.fill" : "clock.fill")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(.white, accepted ? accentInk : incoming ? Color.orange : muted)
                        .background(Circle().fill(.white).padding(1))
                        .offset(x: 4, y: 4)
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.headline).foregroundStyle(ink).lineLimit(1)
                    Text(when + (i.place.isEmpty ? "" : " · \(i.place)")).font(.caption).foregroundStyle(muted).lineLimit(1)
                    Text(accepted ? "Confirmad\(i.isGym ? "o" : "a")" : incoming ? "Toque para responder" : "Pendente")
                        .font(.caption2.weight(.bold)).textCase(.uppercase)
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background(Capsule().fill(accepted ? accentInk : incoming ? Color.orange : muted.opacity(0.25)))
                        .foregroundStyle(accepted || incoming ? .white : ink)
                }
                Spacer(minLength: 36)
            }
            .panel(accepted ? mint : incoming ? sand : .white)
            .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous)
                .strokeBorder(accepted ? accentInk.opacity(0.5) : incoming ? Color.orange.opacity(0.4) : muted.opacity(0.35), style: StrokeStyle(lineWidth: 1.5, dash: accepted || incoming ? [] : [6, 4])))
        }
        .buttonStyle(PressScale())
        .overlay(alignment: .trailing) {
            Menu {
                Button("Ver detalhes", systemImage: "info.circle") { opened = InviteID(id: i.id) }
                if accepted || !incoming { Button("Adicionar mais gente", systemImage: "person.badge.plus") { addingTo = i } }
                Button(accepted ? "Cancelar \(i.isGym ? "treino" : "corrida")" : incoming ? "Recusar" : "Excluir convite", systemImage: "trash", role: .destructive) { confirmCancel = i }
            } label: {
                Image(systemName: "ellipsis").font(.headline).foregroundStyle(muted).frame(width: 44, height: 44).contentShape(Rectangle())
            }.padding(.trailing, 6)
        }
        .contextMenu {
            Button(accepted ? "Cancelar \(what.lowercased())" : incoming ? "Recusar" : "Excluir convite", systemImage: "trash", role: .destructive) { confirmCancel = i }
        }
    }
}

/// Amigos correndo agora: rastro e bolinha de cada um, com a cor da pessoa.
@MainActor enum FriendsRunLayer {
    static func color(_ id: String) -> Color { Color(hex: SocialStore.shared.profile(id)?.color ?? "#3B82F6") }
}
