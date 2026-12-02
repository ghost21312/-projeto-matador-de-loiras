import SwiftUI
import PhotosUI
import ImageIO
import UniformTypeIdentifiers

/// Imagem do servidor do grupo; GIF anima.
struct RemoteMedia: View {
    @ObservedObject var service = GroupService.shared
    var path: String?
    var placeholder: Color = Tone.gray.fill
    @State private var data: Data?
    var body: some View {
        ZStack {
            placeholder
            if let data { AnimatedImage(data: data).transition(.opacity) }
        }
        .task(id: path) {
            guard let path else { data = nil; return }
            let loaded = await service.data(path)
            withAnimation(.easeOut(duration: 0.3)) { data = loaded }
        }
    }
}

/// Mostra JPEG/PNG ou GIF animado (ImageIO), preenchendo o espaço.
struct AnimatedImage: UIViewRepresentable {
    var data: Data
    func makeUIView(context: Context) -> UIImageView {
        let view = UIImageView()
        view.contentMode = .scaleAspectFill
        view.clipsToBounds = true
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        view.setContentCompressionResistancePriority(.defaultLow, for: .vertical)
        view.setContentHuggingPriority(.defaultLow, for: .horizontal)
        view.setContentHuggingPriority(.defaultLow, for: .vertical)
        return view
    }
    func updateUIView(_ view: UIImageView, context: Context) { view.image = Self.image(data) }
    static func image(_ data: Data) -> UIImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return UIImage(data: data) }
        let count = CGImageSourceGetCount(source)
        guard count > 1 else { return UIImage(data: data) }
        var frames: [UIImage] = []
        var duration = 0.0
        for i in 0..<min(count, 200) {
            guard let cg = CGImageSourceCreateImageAtIndex(source, i, nil) else { continue }
            let props = CGImageSourceCopyPropertiesAtIndex(source, i, nil) as? [CFString: Any]
            let gif = props?[kCGImagePropertyGIFDictionary] as? [CFString: Any]
            let delay = (gif?[kCGImagePropertyGIFUnclampedDelayTime] as? Double) ?? (gif?[kCGImagePropertyGIFDelayTime] as? Double) ?? 0.1
            duration += max(delay, 0.02)
            frames.append(UIImage(cgImage: cg))
        }
        return UIImage.animatedImage(with: frames, duration: duration)
    }
}

/// Avatar redondo (foto/GIF ou inicial na cor da pessoa).
struct Avatar: View {
    var member: MemberProfile?
    var size: CGFloat = 34
    var body: some View {
        ZStack {
            Circle().fill(Color(hex: member?.color ?? "#999999"))
            if let path = member?.avatar_path { RemoteMedia(path: path, placeholder: Color(hex: member?.color ?? "#999999")).clipShape(Circle()) }
            else { Text(String((member?.name ?? "?").prefix(1))).font(.system(size: size * 0.42, weight: .bold)).foregroundStyle(.white) }
        }
        .frame(width: size, height: size)
        .overlay(Circle().strokeBorder(.white, lineWidth: size > 60 ? 4 : 1.5))
        .accessibilityHidden(true)
    }
}

/// Perfil de alguém do grupo: banner, foto, status do dia, treino e postagens.
struct ProfileView: View {
    @ObservedObject var service = GroupService.shared
    @Environment(\.dismiss) var dismiss
    var memberID: String
    @State private var avatarItem: PhotosPickerItem?
    @State private var bannerItem: PhotosPickerItem?
    @State private var bio = ""
    @State private var editingBio = false
    @State private var editing = false
    @State private var draftName = ""
    @State private var draftHandle = ""
    @State private var draftNote = ""
    @State private var uploading = false
    @State private var cropping: CropRequest?
    @State private var pickingAvatar = false
    @State private var pickingBanner = false
    @State private var importing: String?
    @State private var inviteKind: String?
    @ObservedObject var social = SocialStore.shared
    var member: MemberProfile? { service.members.first { $0.id == memberID } ?? social.profile(memberID) }
    var isMe: Bool { memberID == service.userID }
    var today: DailyStatus? { service.status(of: memberID) }
    var week: Int { service.weekTotals(containing: .now).first { $0.0.id == memberID }?.1 ?? 0 }
    var wins: Int { service.wins().first { $0.0.id == memberID }?.1 ?? 0 }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    header
                    if !isMe {
                        HStack(spacing: 10) {
                            Button { inviteKind = "run" } label: { Label("Chamar para correr", systemImage: "figure.run") }.buttonStyle(SoftButtonStyle(prominent: false))
                            Button { inviteKind = "gym" } label: { Label("Chamar para treinar", systemImage: "dumbbell.fill") }.buttonStyle(SoftButtonStyle(prominent: false))
                        }.padding(.horizontal, 16)
                        Button(social.following.contains(memberID) ? "Seguindo" : "Seguir") { Task { await social.toggleFollow(memberID) } }
                            .buttonStyle(SoftButtonStyle(prominent: !social.following.contains(memberID))).padding(.horizontal, 16)
                    }
                    HStack(spacing: 0) {
                        stat("\(today?.points ?? 0)", "pts hoje")
                        stat("\(week)", "na semana")
                        stat("\(wins)", "vitórias")
                    }.panel().padding(.horizontal, 16)
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Hoje").font(.headline).foregroundStyle(ink)
                        if let workout = today?.workout {
                            Label(workout, systemImage: "dumbbell.fill").font(.subheadline.weight(.semibold)).foregroundStyle(accentInk)
                        }
                        if let done = today?.done, !done.isEmpty {
                            FlowLayout(spacing: 6) {
                                ForEach(done, id: \.self) { item in
                                    Label(item, systemImage: "checkmark").font(.subheadline).padding(.horizontal, 12).padding(.vertical, 7)
                                        .background(mint, in: Capsule()).foregroundStyle(accentInk)
                                }
                            }
                        } else if today?.workout == nil {
                            Text(isMe ? "Marque seus hábitos em Hoje e eles aparecem aqui." : "Ainda não marcou nada hoje.").font(.subheadline).foregroundStyle(muted)
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading).panel().padding(.horizontal, 16)
                    let mine = service.posts.filter { $0.user_id == memberID }
                    if !mine.isEmpty {
                        Text("Postagens").font(.headline).foregroundStyle(ink).padding(.horizontal, 20)
                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)], spacing: 6) {
                            ForEach(mine) { p in
                                Color.clear.aspectRatio(1, contentMode: .fit)
                                    .overlay { RemoteMedia(path: p.image_path) }
                                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            }
                        }.padding(.horizontal, 16)
                    }
                }.padding(.bottom, 30)
            }
            .background(paper)
            .ignoresSafeArea(edges: .top)
            .task { await social.loadCounts([memberID]) }
            .sheet(item: Binding(get: { inviteKind.map { InviteID(id: $0) } }, set: { inviteKind = $0?.id })) { k in GroupRunSheet(preset: memberID, presetKind: k.id) }
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fechar") { dismiss() } } }
            .fileImporter(isPresented: Binding(get: { importing != nil }, set: { if !$0 { importing = nil } }), allowedContentTypes: [.gif, .image]) { result in
                let kind = importing ?? "avatar"
                importing = nil
                guard case .success(let url) = result else { return }
                guard let data = FileReader.read(url) else { service.problem = "Não foi possível abrir o arquivo (se estiver no iCloud, espere baixar e tente de novo)."; return }
                use(data, kind: kind)
            }
            .photosPicker(isPresented: $pickingAvatar, selection: $avatarItem, matching: .images)
            .photosPicker(isPresented: $pickingBanner, selection: $bannerItem, matching: .images)
            .fullScreenCover(item: $cropping) { req in
                PhotoCropper(image: req.image, aspect: req.kind == "banner" ? 2 : 1, circle: req.kind == "avatar") { cropped in
                    guard let jpg = cropped.jpegData(compressionQuality: 0.85) else { return }
                    uploading = true
                    Task { await service.run { try await service.uploadProfile(jpg, kind: req.kind) }; uploading = false }
                }
            }
            .onChange(of: avatarItem) { _, item in upload(item, kind: "avatar") }
            .onChange(of: bannerItem) { _, item in upload(item, kind: "banner") }
            .sheet(isPresented: $editing) { editSheet }
            .alert("Sua bio", isPresented: $editingBio) {
                TextField("Até 160 caracteres", text: $bio)
                Button("Salvar") { Task { await service.run { try await service.saveBio(bio) } } }
                Button("Cancelar", role: .cancel) {}
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Banner grande (imagem ou GIF) que se dissolve no fundo da página.
            ZStack(alignment: .top) {
                Color.clear.frame(height: 290)
                    .overlay { RemoteMedia(path: member?.banner_path, placeholder: Color(hex: member?.color ?? "#76B957").opacity(0.35)) }
                    .clipped()
                    .overlay(alignment: .bottom) { LinearGradient(colors: [.clear, paper.opacity(0.85), paper], startPoint: .top, endPoint: .bottom).frame(height: 130) }
                HStack {
                    if isMe {
                        Button { startEditing() } label: { circleIcon("pencil") }.accessibilityLabel("Editar perfil")
                    }
                    Spacer()
                    if isMe {
                        Menu {
                            Button("Banner da galeria", systemImage: "photo") { pickingBanner = true }
                            Button("Banner de Arquivos (imagem ou GIF)", systemImage: "folder") { importing = "banner" }
                            if member?.banner_path != nil { Button("Ajustar enquadramento do banner", systemImage: "crop") { adjust("banner") } }
                        } label: { circleIcon("photo.on.rectangle") }.accessibilityLabel("Trocar banner")
                    } else {
                        Button { Task { await social.star(memberID) } } label: { circleIcon(social.starredToday.contains(memberID) ? "star.fill" : "star") }
                            .disabled(social.starredToday.contains(memberID)).accessibilityLabel("Dar estrela")
                        Button { Task { await social.toggleFollow(memberID) } } label: { circleIcon(social.following.contains(memberID) ? "person.fill.checkmark" : "person.badge.plus") }
                            .accessibilityLabel(social.following.contains(memberID) ? "Deixar de seguir" : "Seguir")
                    }
                }.padding(.horizontal, 16).padding(.top, 64)
            }
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(member?.name ?? "").font(.system(size: 32, weight: .heavy, design: .rounded)).foregroundStyle(ink).lineLimit(2).minimumScaleFactor(0.6)
                    if let h = member?.handle, !h.isEmpty { Text("@" + h).font(.subheadline.weight(.medium)).foregroundStyle(muted) }
                    else if isMe { Button("Criar sua @tag") { startEditing() }.font(.subheadline) }
                    HStack(spacing: 22) {
                        count(social.followingCount[memberID] ?? 0, "Seguindo")
                        count(social.followers[memberID] ?? 0, "Seguidores")
                        count(social.stars[memberID] ?? 0, "Estrelas")
                    }.padding(.top, 10)
                }
                Spacer(minLength: 0)
                ZStack(alignment: .bottomTrailing) {
                    Avatar(member: member, size: 108)
                    if isMe {
                        Menu {
                            Button("Foto da galeria", systemImage: "photo") { pickingAvatar = true }
                            Button("Foto de Arquivos (imagem ou GIF)", systemImage: "folder") { importing = "avatar" }
                            if member?.avatar_path != nil { Button("Ajustar enquadramento", systemImage: "crop") { adjust("avatar") } }
                        } label: {
                            Image(systemName: "plus").font(.subheadline.bold()).foregroundStyle(.white).frame(width: 30, height: 30).background(accent, in: Circle())
                                .overlay(Circle().stroke(paper, lineWidth: 3))
                        }.accessibilityLabel("Trocar foto")
                    }
                }
                .overlay(alignment: .top) {
                    if let n = member?.note, !n.isEmpty {
                        Text(n).font(.caption.weight(.semibold)).foregroundStyle(ink).lineLimit(1)
                            .padding(.horizontal, 10).padding(.vertical, 6).background(.white, in: Capsule()).shadow(color: .black.opacity(0.12), radius: 6, y: 2)
                            .fixedSize().offset(y: -26)
                    }
                }
                .offset(y: -40).padding(.bottom, -40)
            }.padding(.horizontal, 20).padding(.top, -70)
            VStack(alignment: .leading, spacing: 6) {
                if let b = member?.bio, !b.isEmpty { Text(b).font(.subheadline).foregroundStyle(ink).fixedSize(horizontal: false, vertical: true) }
                else if isMe { Button("Adicionar bio") { startEditing() }.font(.subheadline) }
                if let c = member?.city, !c.isEmpty { Label(c, systemImage: "mappin.and.ellipse").font(.caption).foregroundStyle(muted) }
                if uploading || service.busy { ProgressView() }
                if let problem = service.problem { Text(problem).font(.caption).foregroundStyle(Tone.rose.ink) }
            }.padding(.horizontal, 20).padding(.top, 12)
        }
    }
    private func circleIcon(_ symbol: String) -> some View {
        Image(systemName: symbol).font(.system(size: 16, weight: .semibold)).foregroundStyle(.white)
            .frame(width: 42, height: 42).background(.black.opacity(0.35), in: Circle()).background(.ultraThinMaterial, in: Circle())
    }
    private func count(_ n: Int, _ title: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("\(n)").font(.system(.title3, design: .rounded).bold()).foregroundStyle(ink).contentTransition(.numericText())
            Text(title).font(.caption).foregroundStyle(muted)
        }
    }
    private func startEditing() {
        draftName = member?.name ?? ""; draftHandle = member?.handle ?? ""; bio = member?.bio ?? ""; draftNote = member?.note ?? ""; editing = true
    }
    private var editSheet: some View {
        NavigationStack {
            Form {
                Section("Nome") { TextField("Como aparece no perfil (aceita emoji e outros alfabetos)", text: $draftName) }
                Section {
                    HStack(spacing: 2) { Text("@").foregroundStyle(muted); TextField("sua.tag", text: $draftHandle).textInputAutocapitalization(.never).autocorrectionDisabled() }
                } header: { Text("@tag") } footer: { Text("3 a 24 letras, números, ponto ou _. Única no Medellin; é como os amigos te acham na busca.") }
                Section { TextField("Fale de você", text: $bio, axis: .vertical).lineLimit(3...6) } header: { Text("Bio") } footer: { Text("\(bio.count)/160") }
                Section { TextField("Ex.: Bora treinar?", text: $draftNote) } header: { Text("Recado (balão na foto)") } footer: { Text("\(draftNote.count)/40") }
            }
            .softBackground().navigationTitle("Editar perfil").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { editing = false } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Salvar") {
                        let n = draftName, h = draftHandle, b = bio, t = draftNote
                        Task { await service.run { try await service.saveProfileCard(name: n.isEmpty ? (member?.name ?? "") : n, handle: h, bio: b, note: t) }; if service.problem == nil { editing = false } }
                    }.fontWeight(.semibold).disabled(draftName.trimmingCharacters(in: .whitespaces).isEmpty || bio.count > 160 || draftNote.count > 40)
                }
            }
        }
    }
    private func stat(_ value: String, _ title: String) -> some View {
        VStack(spacing: 2) { Text(value).font(.system(.title3, design: .rounded).bold()).foregroundStyle(ink); Text(title).font(.caption).foregroundStyle(muted) }.frame(maxWidth: .infinity)
    }
    /// GIF sobe como está (animado); foto passa pelo ajuste de enquadramento.
    private func use(_ data: Data, kind: String) {
        if data.starts(with: [0x47, 0x49, 0x46]) {
            uploading = true
            Task { await service.run { try await service.uploadProfile(data, kind: kind) }; uploading = false }
        } else if let image = UIImage(data: data) { cropping = CropRequest(image: image, kind: kind) }
        else { service.problem = "Formato de imagem não reconhecido." }
    }
    /// Reabre a foto/banner atual para reenquadrar.
    private func adjust(_ kind: String) {
        guard let path = kind == "banner" ? member?.banner_path : member?.avatar_path else { return }
        Task {
            guard let data = await service.data(path) else { service.problem = "Não foi possível abrir a imagem atual."; return }
            if data.starts(with: [0x47, 0x49, 0x46]) { service.problem = "GIF não dá para reenquadrar; escolha outro arquivo."; return }
            if let image = UIImage(data: data) { cropping = CropRequest(image: image, kind: kind) }
        }
    }
    private func upload(_ item: PhotosPickerItem?, kind: String) {
        guard let item else { return }
        uploading = true
        Task {
            defer { uploading = false; avatarItem = nil; bannerItem = nil }
            guard let data = try? await item.loadTransferable(type: Data.self) else { service.problem = "Não foi possível abrir a imagem."; return }
            use(data, kind: kind)
        }
    }
}

/// Ajustar o enquadramento: arrastar e dar zoom com dois dedos dentro da moldura (círculo da foto ou faixa do banner).
struct PhotoCropper: View {
    var image: UIImage
    /// Largura ÷ altura da moldura.
    var aspect: CGFloat
    var circle: Bool
    var onDone: (UIImage) -> Void
    @Environment(\.dismiss) var dismiss
    @State private var scale: CGFloat = 1
    @State private var lastScale: CGFloat = 1
    @State private var offset: CGSize = .zero
    @State private var lastOffset: CGSize = .zero

    var body: some View {
        NavigationStack {
            GeometryReader { geo in
                let w = geo.size.width - 40, h = w / aspect
                let base = max(w / image.size.width, h / image.size.height)
                let shown = CGSize(width: image.size.width * base * scale, height: image.size.height * base * scale)
                ZStack {
                    Color.black.ignoresSafeArea()
                    Image(uiImage: image).resizable().frame(width: shown.width, height: shown.height).offset(offset)
                    // Escurece fora da moldura.
                    Rectangle().fill(.black.opacity(0.55)).ignoresSafeArea()
                        .mask {
                            Rectangle().ignoresSafeArea().overlay {
                                Group { if circle { Circle() } else { RoundedRectangle(cornerRadius: 16) } }
                                    .frame(width: w, height: h).blendMode(.destinationOut)
                            }.compositingGroup()
                        }
                        .allowsHitTesting(false)
                    Group { if circle { Circle().stroke(.white, lineWidth: 2) } else { RoundedRectangle(cornerRadius: 16).stroke(.white, lineWidth: 2) } }
                        .frame(width: w, height: h).allowsHitTesting(false)
                    VStack { Spacer(); Text("Arraste para mover · Pince para dar zoom").font(.footnote).foregroundStyle(.white.opacity(0.8)).padding(.bottom, 30) }
                }
                .frame(width: geo.size.width, height: geo.size.height)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture()
                        .onChanged { v in offset = clamp(CGSize(width: lastOffset.width + v.translation.width, height: lastOffset.height + v.translation.height), shown: shown, w: w, h: h) }
                        .onEnded { _ in lastOffset = offset }
                        .simultaneously(with: MagnifyGesture()
                            .onChanged { v in
                                scale = min(6, max(1, lastScale * v.magnification))
                                let s = CGSize(width: image.size.width * base * scale, height: image.size.height * base * scale)
                                offset = clamp(offset, shown: s, w: w, h: h)
                            }
                            .onEnded { _ in lastScale = scale; lastOffset = offset })
                )
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() }.tint(.white) }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Usar") { onDone(render(w: w, h: h, k: base * scale)); dismiss() }.fontWeight(.semibold).tint(.white)
                    }
                }
            }
            .toolbarBackground(.black, for: .navigationBar).toolbarColorScheme(.dark, for: .navigationBar)
            .navigationTitle(circle ? "Ajustar foto" : "Ajustar banner").navigationBarTitleDisplayMode(.inline)
        }
    }
    private func clamp(_ o: CGSize, shown: CGSize, w: CGFloat, h: CGFloat) -> CGSize {
        let mx = max(0, (shown.width - w) / 2), my = max(0, (shown.height - h) / 2)
        return CGSize(width: min(mx, max(-mx, o.width)), height: min(my, max(-my, o.height)))
    }
    /// Recorta exatamente o que está dentro da moldura.
    private func render(w: CGFloat, h: CGFloat, k: CGFloat) -> UIImage {
        // Moldura em coordenadas da imagem (pontos da UIImage).
        let cropW = w / k, cropH = h / k
        let cx = image.size.width / 2 - offset.width / k, cy = image.size.height / 2 - offset.height / k
        let crop = CGRect(x: cx - cropW / 2, y: cy - cropH / 2, width: cropW, height: cropH)
        let outW: CGFloat = circle ? 800 : 1600
        let out = CGSize(width: outW, height: (outW / aspect).rounded())
        let f = out.width / crop.width
        let format = UIGraphicsImageRendererFormat(); format.scale = 1
        return UIGraphicsImageRenderer(size: out, format: format).image { _ in
            image.draw(in: CGRect(x: -crop.minX * f, y: -crop.minY * f, width: image.size.width * f, height: image.size.height * f))
        }
    }
}

struct CropRequest: Identifiable { let id = UUID(); var image: UIImage; var kind: String }
