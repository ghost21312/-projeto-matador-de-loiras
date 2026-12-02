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
                        HStack(spacing: 10) {
                            Button(social.following.contains(memberID) ? "Seguindo" : "Seguir") { Task { await social.toggleFollow(memberID) } }
                                .buttonStyle(SoftButtonStyle(prominent: !social.following.contains(memberID)))
                            Button { Task { await social.star(memberID) } } label: {
                                Label(social.starredToday.contains(memberID) ? "Estrela dada" : "Dar estrela", systemImage: social.starredToday.contains(memberID) ? "star.fill" : "star")
                            }.buttonStyle(SoftButtonStyle(prominent: false)).disabled(social.starredToday.contains(memberID))
                        }.padding(.horizontal, 16)
                    }
                    HStack(spacing: 0) {
                        stat("\(social.stars[memberID] ?? 0)", "estrelas")
                        stat("\(social.followers[memberID] ?? 0)", "seguidores")
                    }.panel().padding(.horizontal, 16)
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
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                guard let data = try? Data(contentsOf: url) else { service.problem = "Não foi possível abrir o arquivo."; return }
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
            .alert("Sua bio", isPresented: $editingBio) {
                TextField("Até 160 caracteres", text: $bio)
                Button("Salvar") { Task { await service.run { try await service.saveBio(bio) } } }
                Button("Cancelar", role: .cancel) {}
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 0) {
            ZStack(alignment: .bottomTrailing) {
                Color.clear.frame(height: 200)
                    .overlay { RemoteMedia(path: member?.banner_path, placeholder: Color(hex: member?.color ?? "#4ABF6B").opacity(0.35)) }
                    .clipped()
                if isMe {
                    Menu {
                        Button("Escolher da galeria", systemImage: "photo") { pickingBanner = true }
                        Button("Escolher de Arquivos (imagem ou GIF)", systemImage: "folder") { importing = "banner" }
                        if member?.banner_path != nil { Button("Ajustar enquadramento", systemImage: "crop") { adjust("banner") } }
                    } label: {
                        Label("Banner", systemImage: "photo").font(.caption.weight(.semibold)).padding(.horizontal, 12).padding(.vertical, 7).background(.ultraThinMaterial, in: Capsule())
                    }.padding(12)
                }
            }
            HStack(alignment: .bottom) {
                ZStack(alignment: .bottomTrailing) {
                    Avatar(member: member, size: 96)
                    if isMe {
                        Menu {
                            Button("Escolher da galeria", systemImage: "photo") { pickingAvatar = true }
                            Button("Escolher de Arquivos (imagem ou GIF)", systemImage: "folder") { importing = "avatar" }
                            if member?.avatar_path != nil { Button("Ajustar enquadramento", systemImage: "crop") { adjust("avatar") } }
                        } label: {
                            Image(systemName: "camera.fill").font(.caption).foregroundStyle(.white).frame(width: 30, height: 30).background(accent, in: Circle())
                        }.accessibilityLabel("Trocar foto")
                    }
                }
                Spacer()
                if uploading || service.busy { ProgressView().padding(.bottom, 10) }
            }.padding(.horizontal, 20).offset(y: -48).padding(.bottom, -48)
            VStack(alignment: .leading, spacing: 4) {
                Text(member?.name ?? "").font(.title2.bold()).foregroundStyle(ink)
                if let b = member?.bio, !b.isEmpty { Text(b).font(.subheadline).foregroundStyle(muted) }
                if let c = member?.city, !c.isEmpty { Label(c, systemImage: "mappin.and.ellipse").font(.caption).foregroundStyle(muted) }
                if isMe { Button(member?.bio?.isEmpty == false ? "Editar bio" : "Adicionar bio") { bio = member?.bio ?? ""; editingBio = true }.font(.subheadline) }
                if let problem = service.problem { Text(problem).font(.caption).foregroundStyle(Tone.rose.ink) }
                Text("Foto e banner aceitam imagem ou GIF.").font(.caption2).foregroundStyle(muted).opacity(isMe ? 1 : 0)
            }.padding(.horizontal, 20).padding(.top, 8)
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
