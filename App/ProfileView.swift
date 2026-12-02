import SwiftUI
import PhotosUI
import ImageIO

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
    var member: MemberProfile? { service.members.first { $0.id == memberID } }
    var isMe: Bool { memberID == service.userID }
    var today: DailyStatus? { service.status(of: memberID) }
    var week: Int { service.weekTotals(containing: .now).first { $0.0.id == memberID }?.1 ?? 0 }
    var wins: Int { service.wins().first { $0.0.id == memberID }?.1 ?? 0 }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    header
                    HStack(spacing: 0) {
                        stat("\(today?.points ?? 0)", "pts hoje")
                        stat("\(week)", "na semana")
                        stat("\(wins)", "vitórias")
                    }.panel()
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
                    }.frame(maxWidth: .infinity, alignment: .leading).panel()
                    let mine = service.posts.filter { $0.user_id == memberID }
                    if !mine.isEmpty {
                        Text("Postagens").font(.headline).foregroundStyle(ink)
                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)], spacing: 6) {
                            ForEach(mine) { p in
                                Color.clear.aspectRatio(1, contentMode: .fit)
                                    .overlay { RemoteMedia(path: p.image_path) }
                                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            }
                        }
                    }
                }.padding(.bottom, 30)
            }
            .background(paper)
            .ignoresSafeArea(edges: .top)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fechar") { dismiss() } } }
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
                    PhotosPicker(selection: $bannerItem, matching: .any(of: [.images])) {
                        Label("Banner", systemImage: "photo").font(.caption.weight(.semibold)).padding(.horizontal, 12).padding(.vertical, 7).background(.ultraThinMaterial, in: Capsule())
                    }.padding(12)
                }
            }
            HStack(alignment: .bottom) {
                ZStack(alignment: .bottomTrailing) {
                    Avatar(member: member, size: 96)
                    if isMe {
                        PhotosPicker(selection: $avatarItem, matching: .any(of: [.images])) {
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
                if isMe { Button(member?.bio?.isEmpty == false ? "Editar bio" : "Adicionar bio") { bio = member?.bio ?? ""; editingBio = true }.font(.subheadline) }
                if let problem = service.problem { Text(problem).font(.caption).foregroundStyle(Tone.rose.ink) }
                Text("Foto e banner aceitam imagem ou GIF.").font(.caption2).foregroundStyle(muted).opacity(isMe ? 1 : 0)
            }.padding(.horizontal, 20).padding(.top, 8)
        }
    }

    private func stat(_ value: String, _ title: String) -> some View {
        VStack(spacing: 2) { Text(value).font(.system(.title3, design: .rounded).bold()).foregroundStyle(ink); Text(title).font(.caption).foregroundStyle(muted) }.frame(maxWidth: .infinity)
    }
    private func upload(_ item: PhotosPickerItem?, kind: String) {
        guard let item else { return }
        uploading = true
        Task {
            defer { uploading = false; avatarItem = nil; bannerItem = nil }
            guard let data = try? await item.loadTransferable(type: Data.self) else { service.problem = "Não foi possível abrir a imagem."; return }
            await service.run { try await service.uploadProfile(data, kind: kind) }
        }
    }
}
