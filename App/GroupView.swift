import SwiftUI
import PhotosUI

/// Aba Grupo: ranking, vitórias e feed.
struct GroupView: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var updates: UpdateCenter
    @ObservedObject var service = GroupService.shared
    @State private var tab = "Ranking"
    @State private var posting = false
    @State private var myProfile = false
    @State private var relogin = false
    @ObservedObject private var account = CloudAccount.shared
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if service.configured && account.needsRelogin && !service.outsideGroup { reloginCard }
                if !service.configured { notConfigured }
                else {
                    Picker("Grupo", selection: $tab) { Text("Ranking").tag("Ranking"); Text("Feed").tag("Feed"); Text("Descobrir").tag("Descobrir"); Text("Notícias").tag("Notícias") }.pickerStyle(.segmented)
                    switch tab {
                    case "Descobrir": DiscoverView()
                    case "Notícias": NewsView()
                    default:
                        if service.group == nil { GroupSetup() }
                        else if tab == "Ranking" { RankingBoard(full: true) } else { feed }
                    }
                }
                if let problem = service.problem { Text(problem).font(.caption).foregroundStyle(Tone.rose.ink).panel(rose) }
            }.padding().padding(.bottom, 20)
            .animation(.spring(duration: 0.4), value: tab)
        }
        .background(paper).navigationTitle(service.group?.name ?? "Grupo")
        .toolbar {
            if service.group != nil && tab == "Feed" { Button { posting = true } label: { Image(systemName: "plus.app") }.accessibilityLabel("Nova postagem") }
            if let group = service.group { Menu { Text("Código: \(group.code)"); Button("Meu perfil", systemImage: "person.crop.circle") { myProfile = true }; ShareLink(item: "Entra no meu grupo do MDL com o código \(group.code)") { Label("Convidar", systemImage: "square.and.arrow.up") }
                Button("Sair do grupo", role: .destructive) { Task { await service.run { try await service.leave() } } } } label: { Image(systemName: "person.2") } }
        }
        .refreshable { await service.run { try await service.refresh() } }
        .task { service.configure(updates.config); service.scheduleSync(store.db); await service.run { try await service.refresh() } }
        .sheet(isPresented: $posting) { NewPost() }
        .sheet(isPresented: $myProfile) { if let me = service.userID { ProfileView(memberID: me) } }
        .sheet(isPresented: $relogin, onDismiss: { Task { await service.run { try await service.refresh() } } }) {
            NavigationStack { CloudAccountView().toolbar { Button("Fechar") { relogin = false } } }.environmentObject(store)
        }
    }

    private var reloginCard: some View {
        Button { relogin = true } label: {
            HStack(spacing: 12) {
                IconBadge(symbol: "person.crop.circle.badge.exclamationmark", tone: .rose, size: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Entre de novo na sua conta").font(.headline).foregroundStyle(ink)
                    Text("O app perdeu o login depois da atualização. Entre com @\(account.username) para ver seu grupo.").font(.caption).foregroundStyle(muted).multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").foregroundStyle(muted)
            }
        }.buttonStyle(.plain).panel()
    }

    private var notConfigured: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) { IconBadge(symbol: "trophy.fill", tone: .sand, size: 44); Text("Ranking com amigos").font(.headline).foregroundStyle(ink) }
            Text("O ranking e o feed precisam do servidor do grupo. Quando ele estiver ativo, este espaço liga sozinho, sem instalar nada.").font(.subheadline).foregroundStyle(muted)
            LabeledContent("Seus pontos hoje") { Text("\(DailyScore.score(day: store.db.day(.now), date: .now, slots: store.db.slots, rules: .competition).points) pts").bold() }
        }.panel()
    }

    @ViewBuilder private var feed: some View {
        if service.posts.isEmpty {
            VStack(spacing: 10) {
                IconBadge(symbol: "photo.on.rectangle.angled", tone: .lilac, size: 54)
                Text("Nenhuma postagem ainda").font(.headline).foregroundStyle(ink)
                Text("Poste o prato, o treino, o rolê. Só o grupo vê.").font(.subheadline).foregroundStyle(muted)
                Button("Postar") { posting = true }.buttonStyle(SoftButtonStyle())
            }.frame(maxWidth: .infinity).panel()
        }
        ForEach(service.posts) { PostCard(post: $0) }
    }
}

/// Perfil + criar/entrar no grupo.
struct GroupSetup: View {
    @EnvironmentObject var store: Store
    @ObservedObject var service = GroupService.shared
    @State private var name = ""
    @State private var color = "#4ABF6B"
    @State private var code = ""
    @State private var groupName = ""
    static let colors = ["#4ABF6B", "#3B82F6", "#A855F7", "#F97316", "#EF4444", "#EAB308", "#14B8A6", "#EC4899"]
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            QuestionHeader(title: "Entrar num grupo", subtitle: "Os pontos do seu dia (0 a 100) vão para o ranking. Seu diário, fotos de evolução e finanças não saem do iPhone.")
            VStack(alignment: .leading, spacing: 12) {
                TextField("Seu nome no grupo", text: $name).padding(12).background(paper, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                HStack(spacing: 10) { ForEach(Self.colors, id: \.self) { c in
                    Circle().fill(Color(hex: c)).frame(width: 30, height: 30).overlay(Circle().strokeBorder(.white, lineWidth: color == c ? 3 : 0)).shadow(color: .black.opacity(color == c ? 0.2 : 0), radius: 4)
                        .scaleEffect(color == c ? 1.15 : 1).onTapGesture { withAnimation(.spring(duration: 0.25, bounce: 0.4)) { color = c } }
                        .accessibilityLabel("Cor \(c)")
                } }
            }.panel()
            VStack(alignment: .leading, spacing: 10) {
                Text("Tenho um código").font(.headline).foregroundStyle(ink)
                TextField("Código de 6 letras", text: $code).textInputAutocapitalization(.characters).autocorrectionDisabled()
                    .padding(12).background(paper, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                Button("Entrar") { Task { await service.run { try await service.saveProfile(name: name, color: color); try await service.join(code); service.scheduleSync(store.db) } } }
                    .buttonStyle(SoftButtonStyle()).disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || code.count < 6 || service.busy)
            }.panel()
            VStack(alignment: .leading, spacing: 10) {
                Text("Criar um grupo").font(.headline).foregroundStyle(ink)
                TextField("Nome do grupo", text: $groupName).padding(12).background(paper, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                Button("Criar e gerar código") { Task { await service.run { try await service.saveProfile(name: name, color: color); try await service.createGroup(groupName); service.scheduleSync(store.db) } } }
                    .buttonStyle(SoftButtonStyle(prominent: false)).disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || groupName.trimmingCharacters(in: .whitespaces).isEmpty || service.busy)
            }.panel()
            if service.busy { ProgressView().frame(maxWidth: .infinity) }
        }
        .onAppear { if name.isEmpty { name = UserDefaults.standard.string(forKey: "mdl.group.name") ?? store.db.profile.name } }
    }
}

/// Ranking do dia (e da semana, aos sábados e domingos ou na aba Grupo).
struct RankingBoard: View {
    @EnvironmentObject var store: Store
    @ObservedObject var service = GroupService.shared
    @ObservedObject private var account = CloudAccount.shared
    @State private var relogin = false
    @State private var rejoining = false
    var full = false
    @State private var shown = false
    @State private var profile: String?
    var weekend: Bool { [1, 7].contains(Calendar.current.component(.weekday, from: .now)) }
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if service.outsideGroup { outside }
            board(title: "Ranking de hoje", rows: service.points(on: Database.key(.now, .current)), max: 100)
            if full || weekend {
                let week = service.weekTotals(containing: .now)
                board(title: weekend ? "Ranking semanal · vencedor" : "Ranking da semana", rows: week, max: 700, crown: weekend)
            }
            if full {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Vitórias semanais").font(.headline).foregroundStyle(ink)
                    ForEach(service.wins(), id: \.0.id) { row in
                        let m = row.0, n = row.1
                        HStack { Circle().fill(Color(hex: m.color)).frame(width: 10, height: 10); Text(m.name).foregroundStyle(ink); Spacer(); Text("\(n)").bold().foregroundStyle(ink).contentTransition(.numericText()) }.font(.subheadline)
                    }
                }.panel()
            }
        }
        .onAppear { withAnimation(.spring(duration: 0.8, bounce: 0.2).delay(0.1)) { shown = true } }
        .sheet(item: Binding(get: { profile.map(ProfileID.init) }, set: { profile = $0?.id })) { ProfileView(memberID: $0.id) }
        .sheet(isPresented: $relogin, onDismiss: { Task { await service.run { try await service.refresh() } } }) {
            NavigationStack { CloudAccountView().toolbar { Button("Fechar") { relogin = false } } }.environmentObject(store)
        }
    }

    /// Login trocado: com conta, entra de novo (volta com histórico). Sem conta, volta ao grupo pelo código.
    private var outside: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                IconBadge(symbol: "person.crop.circle.badge.exclamationmark", tone: .rose, size: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text(account.signedIn ? "Entre de novo na sua conta" : "Volte para o grupo").font(.headline).foregroundStyle(ink)
                    Text(account.signedIn ? "O app perdeu o login depois de reinstalar. Entre com @\(account.username) e seu grupo, pontos e perfil voltam." : "Este aparelho está com um login novo. Entre de novo no grupo para aparecer no ranking.")
                        .font(.caption).foregroundStyle(muted).fixedSize(horizontal: false, vertical: true)
                }
            }
            Button { relogin = true } label: {
                Label(account.signedIn ? "Entrar como @\(account.username)" : "Entrar na minha conta", systemImage: "person.crop.circle.badge.checkmark").frame(maxWidth: .infinity)
            }.buttonStyle(SoftButtonStyle())
            if !account.signedIn, let code = service.group?.code {
                Button { rejoining = true; Task { await service.run { try await service.join(code) }; rejoining = false } } label: {
                    Label(rejoining ? "Entrando…" : "Entrar de novo no grupo", systemImage: "person.2.fill").frame(maxWidth: .infinity)
                }.buttonStyle(SoftButtonStyle()).disabled(rejoining)
            }
        }.panel()
    }
    private func board(title: String, rows: [(MemberProfile, Int)], max: Int, crown: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack { Text(title).font(.headline).foregroundStyle(ink); Spacer(); if crown { Image(systemName: "crown.fill").foregroundStyle(Tone.sand.ink) } }
            if rows.isEmpty && service.outsideGroup { Text("Seu login neste aparelho saiu do grupo. Toque no aviso acima.").font(.subheadline).foregroundStyle(muted) }
            else if rows.isEmpty { Text("Ninguém no grupo ainda.").font(.subheadline).foregroundStyle(muted) }
            ForEach(Array(rows.enumerated()), id: \.element.0.id) { index, row in
                let m = row.0, p = row.1
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("\(index + 1)º").font(.subheadline.weight(.bold)).foregroundStyle(index == 0 ? Tone.sand.ink : muted).frame(width: 30, alignment: .leading)
                        Avatar(member: m, size: 28)
                        Text(m.name + (m.id == service.userID ? " (você)" : "")).font(.subheadline.weight(.semibold)).foregroundStyle(ink)
                        if index == 0 && p > 0 { Image(systemName: "crown.fill").font(.caption).foregroundStyle(Tone.sand.ink) }
                        Spacer()
                        Text("\(p) pts").font(.subheadline.monospacedDigit().weight(.bold)).foregroundStyle(ink).contentTransition(.numericText())
                    }
                    GeometryReader { geo in
                        Capsule().fill(Color(hex: m.color).opacity(0.15))
                            .overlay(alignment: .leading) { Capsule().fill(Color(hex: m.color)).frame(width: geo.size.width * (shown ? min(1, Double(p) / Double(max)) : 0)) }
                    }.frame(height: 10)
                }
                .contentShape(Rectangle())
                .onTapGesture { profile = m.id }
                .accessibilityAddTraits(.isButton).accessibilityHint("Abre o perfil")
            }
        }.panel()
    }
}

struct ProfileID: Identifiable { var id: String }

struct PostCard: View {
    @ObservedObject var service = GroupService.shared
    var post: FeedPost
    @State private var image: UIImage?
    @State private var showProfile = false
    var author: MemberProfile? { service.members.first { $0.id == post.user_id } }
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Avatar(member: author, size: 34).onTapGesture { showProfile = true }
                VStack(alignment: .leading, spacing: 1) {
                    Text(author?.name ?? "Alguém").font(.subheadline.weight(.semibold)).foregroundStyle(ink).onTapGesture { showProfile = true }
                    if let date = post.date { Text(date, style: .relative).font(.caption).foregroundStyle(muted) + Text(" atrás").font(.caption).foregroundStyle(muted) }
                }
                Spacer()
                if post.user_id == service.userID { Menu { Button("Apagar", role: .destructive) { Task { await service.run { try await service.delete(post) } } } } label: { Image(systemName: "ellipsis").foregroundStyle(muted).frame(width: 32, height: 32) } }
            }
            // A largura vem do card; a foto preenche e o excesso é cortado (não alarga a tela).
            Color.clear.frame(maxWidth: .infinity).frame(height: 340)
                .background(Tone.gray.fill)
                .overlay { if let image { Image(uiImage: image).resizable().scaledToFill().transition(.opacity) } else { ProgressView() } }
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                .contentShape(Rectangle())
            if !post.caption.isEmpty { Text(post.caption).font(.subheadline).foregroundStyle(ink) }
        }.panel()
        .task { let loaded = await service.image(post.image_path); withAnimation(.easeOut(duration: 0.3)) { image = loaded } }
        .sheet(isPresented: $showProfile) { ProfileView(memberID: post.user_id) }
    }
}

struct NewPost: View {
    @Environment(\.dismiss) var dismiss
    @ObservedObject var service = GroupService.shared
    @State private var file: String?
    @State private var caption = ""
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    PhotoSlotCard(title: "Foto", hint: "Prato, treino, rolê…", symbol: "photo", front: false, file: $file)
                    TextField("Legenda", text: $caption, axis: .vertical).lineLimit(1...5).padding(14).background(.white, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    if let problem = service.problem { Text(problem).font(.caption).foregroundStyle(Tone.rose.ink) }
                }.padding(20)
            }
            .background(paper).navigationTitle("Nova postagem").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { PhotoStore.remove(file); dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(service.busy ? "Enviando…" : "Publicar") {
                        guard let image = PhotoStore.image(file) else { return }
                        Task { await service.run { try await service.post(image, caption: caption) }; if service.problem == nil { PhotoStore.remove(file); dismiss() } }
                    }.disabled(file == nil || service.busy)
                }
            }
        }
    }
}
