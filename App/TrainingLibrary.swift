import SwiftUI

/// Base de exercícios embutida (free-exercise-db, domínio público).
enum ExerciseDB {
    static let all: [ExerciseInfo] = {
        guard let url = Bundle.main.url(forResource: "Exercises", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let list = try? JSONDecoder().decode([ExerciseInfo].self, from: data) else { return [] }
        return list
    }()
    static let byID: [String: ExerciseInfo] = Dictionary(all.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
    static func info(_ id: String) -> ExerciseInfo? { byID[id] }
    static func search(_ text: String, muscle: Muscle?) -> [ExerciseInfo] {
        let q = text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current).trimmingCharacters(in: .whitespaces)
        return all.filter { e in
            (muscle == nil || e.primary.contains(muscle!)) &&
            (q.isEmpty || e.name.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current).contains(q) || e.n.lowercased().contains(q))
        }
    }
}

/// Miniatura do exercício (baixada uma vez e mantida no cache de URL).
/// Tocar abre a demonstração (animação do movimento + vídeo no YouTube).
struct ExerciseThumb: View {
    var id: String
    var size: CGFloat = 52
    var exerciseName: String = ""
    var tappable = true
    @State private var demo: ExerciseInfo?
    var body: some View {
        Group {
            if id == "Pullups" && exerciseName.localizedCaseInsensitiveContains("gravitron") {
                Image("gravitron.jpg").resizable().scaledToFit()
            } else {
                AsyncImage(url: ExerciseDB.info(id)?.imageURL(), transaction: Transaction(animation: .easeOut(duration: 0.25))) { phase in
                    switch phase {
                    case .success(let image): image.resizable().scaledToFill()
                    default: ZStack { Tone.gray.fill; Image(systemName: "dumbbell.fill").foregroundStyle(muted) }
                    }
                }
            }
        }
        .frame(width: size, height: size).clipShape(RoundedRectangle(cornerRadius: size * 0.28, style: .continuous))
        .overlay(alignment: .bottomTrailing) {
            if tappable && size >= 34 && ExerciseDB.info(id) != nil {
                Image(systemName: "play.fill").font(.system(size: size * 0.16, weight: .bold)).foregroundStyle(.white)
                    .padding(size * 0.07).background(.black.opacity(0.55), in: Circle()).padding(2)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { if tappable, let info = ExerciseDB.info(id) { demo = info } }
        .sheet(item: $demo) { ExerciseDetail(exercise: $0, displayName: exerciseName) }
        .accessibilityLabel("Ver como fazer \(exerciseName.isEmpty ? (ExerciseDB.info(id)?.name ?? "") : exerciseName)")
        .accessibilityAddTraits(.isButton)
    }
}

/// Demonstração animada: alterna as fotos do começo e do fim do movimento, como um vídeo curto em loop.
struct ExerciseDemo: View {
    var exercise: ExerciseInfo
    @State private var frames: [UIImage] = []
    var body: some View {
        ZStack {
            Color.white
            if frames.isEmpty {
                ProgressView()
            } else {
                TimelineView(.periodic(from: .now, by: 0.9)) { ctx in
                    let i = Int(ctx.date.timeIntervalSinceReferenceDate / 0.9) % frames.count
                    Image(uiImage: frames[i]).resizable().scaledToFit()
                        .id(i).transition(.opacity)
                        .animation(.easeInOut(duration: 0.35), value: i)
                }
            }
        }
        .task(id: exercise.id) {
            var list: [UIImage] = []
            for i in 0..<max(1, min(exercise.i, 4)) {
                guard let url = exercise.imageURL(i), let (data, _) = try? await URLSession.shared.data(from: url), let img = UIImage(data: data) else { continue }
                list.append(img)
            }
            frames = list
        }
    }
}

/// Abre a busca do YouTube (no app, se instalado) com o nome do exercício em português.
enum VideoHelp {
    static func open(_ query: String) {
        let q = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? query
        if let url = URL(string: "https://www.youtube.com/results?search_query=\(q)") { UIApplication.shared.open(url) }
    }
}

/// Lista para escolher exercícios (busca + músculo).
struct ExercisePicker: View {
    var multiple = true
    var onPick: ([ExerciseInfo]) -> Void
    @Environment(\.dismiss) var dismiss
    @State private var text = ""
    @State private var muscle: Muscle?
    @State private var chosen: [ExerciseInfo] = []
    @State private var detail: ExerciseInfo?
    var results: [ExerciseInfo] { ExerciseDB.search(text, muscle: muscle) }
    var body: some View {
        NavigationStack {
            List {
                Section {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            Chip(title: "Todos", selected: muscle == nil) { muscle = nil }
                            ForEach(Muscle.allCases.sorted { $0.name < $1.name }, id: \.self) { m in Chip(title: m.name, selected: muscle == m) { muscle = m } }
                        }.padding(.vertical, 4)
                    }.listRowInsets(EdgeInsets(top: 4, leading: 12, bottom: 4, trailing: 12)).listRowBackground(Color.clear)
                }
                ForEach(results.prefix(150)) { e in
                    let picked = chosen.contains(e)
                    HStack(spacing: 12) {
                        ExerciseThumb(id: e.id)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(e.name).font(.subheadline.weight(.semibold)).foregroundStyle(ink)
                            Text((e.primary.map(\.name) + [Equipment.name(e.e)]).joined(separator: " · ")).font(.caption).foregroundStyle(muted)
                        }
                        Spacer()
                        Image(systemName: picked ? "checkmark.circle.fill" : "plus.circle").font(.title3).foregroundStyle(picked ? accent : muted)
                            .contentTransition(.symbolEffect(.replace))
                    }
                    .contentShape(Rectangle())
                    .onTapGesture {
                        withAnimation(.spring(duration: 0.25)) {
                            if picked { chosen.removeAll { $0 == e } } else if multiple { chosen.append(e) } else { onPick([e]); dismiss() }
                        }
                    }
                    .swipeActions(edge: .leading) { Button("Ver") { detail = e }.tint(.blue) }
                    .accessibilityAddTraits(picked ? .isSelected : [])
                }
                if results.isEmpty { Text("Nenhum exercício encontrado.").foregroundStyle(muted) }
            }
            .softBackground()
            .searchable(text: $text, prompt: "Buscar exercício")
            .navigationTitle("Exercícios").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
                if multiple { ToolbarItem(placement: .confirmationAction) { Button("Adicionar (\(chosen.count))") { onPick(chosen); dismiss() }.disabled(chosen.isEmpty) } }
            }
            .sheet(item: $detail) { ExerciseDetail(exercise: $0) }
        }
    }
}

struct ExerciseDetail: View {
    var exercise: ExerciseInfo
    var displayName: String = ""
    @Environment(\.dismiss) private var dismiss
    private var title: String { displayName.isEmpty ? exercise.name : displayName }
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    ExerciseDemo(exercise: exercise)
                        .frame(height: 280).clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                        .overlay(alignment: .topLeading) {
                            Label("Movimento", systemImage: "play.circle.fill").font(.caption.weight(.bold)).foregroundStyle(.white)
                                .padding(.horizontal, 10).padding(.vertical, 6).background(.black.opacity(0.55), in: Capsule()).padding(10)
                        }
                    Button { VideoHelp.open("como fazer \(title) execução correta") } label: {
                        Label("Assistir vídeo de execução", systemImage: "play.rectangle.fill")
                    }.buttonStyle(SoftButtonStyle())
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Principais: " + exercise.primary.map(\.name).joined(separator: ", ")).foregroundStyle(ink)
                        if !exercise.secondary.isEmpty { Text("Secundários: " + exercise.secondary.map(\.name).joined(separator: ", ")).foregroundStyle(muted) }
                        Text("Equipamento: " + Equipment.name(exercise.e)).foregroundStyle(muted)
                    }.font(.subheadline).panel()
                    Text("Animação com fotos do free-exercise-db (domínio público). O vídeo abre no YouTube.").font(.caption2).foregroundStyle(muted)
                }.padding(20)
            }.background(paper).navigationTitle(title).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fechar") { dismiss() } } }
        }.presentationDetents([.large])
    }
}

/// Trocar exercício: 3 opções que trabalham o mesmo músculo, ou escolher qualquer outro.
struct SwapExerciseSheet: View {
    var current: String
    var currentName: String
    var exclude: Set<String> = []
    var onPick: (ExerciseInfo) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var browsing = false
    private var info: ExerciseInfo? { ExerciseDB.info(current) }
    private var options: [ExerciseInfo] {
        guard let info else { return [] }
        return ExerciseSwap.alternatives(for: info, in: ExerciseDB.all, exclude: exclude)
    }
    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack(spacing: 12) {
                        ExerciseThumb(id: current, size: 44, exerciseName: currentName)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Agora").font(.caption).foregroundStyle(muted)
                            Text(currentName).font(.headline).foregroundStyle(ink)
                            if let info { Text(info.primary.map(\.name).joined(separator: ", ")).font(.caption).foregroundStyle(muted) }
                        }
                    }
                }
                Section {
                    if options.isEmpty { Text("Sem alternativas parecidas na base. Escolha outro abaixo.").font(.subheadline).foregroundStyle(muted) }
                    ForEach(options) { o in
                        HStack(spacing: 12) {
                            ExerciseThumb(id: o.id, size: 52, exerciseName: o.name)
                            Button { pick(o) } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(o.name).font(.subheadline.weight(.semibold)).foregroundStyle(ink).multilineTextAlignment(.leading)
                                        Text(Equipment.name(o.e) + " · " + o.primary.map(\.name).joined(separator: ", ")).font(.caption).foregroundStyle(muted)
                                    }
                                    Spacer()
                                    Text("Usar").font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                                        .padding(.horizontal, 14).padding(.vertical, 7).background(accent, in: Capsule())
                                }
                            }.buttonStyle(.plain)
                        }
                    }
                } header: { Text("Fazem quase a mesma função") } footer: { Text("Toque na foto para ver o movimento e o vídeo.") }
                Section { Button { browsing = true } label: { Label("Escolher outro exercício", systemImage: "magnifyingglass") } }
            }
            .navigationTitle("Trocar exercício").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } } }
            .sheet(isPresented: $browsing) { ExercisePicker(multiple: false) { list in if let o = list.first { pick(o) } } }
        }
    }
    private func pick(_ o: ExerciseInfo) { onPick(o); dismiss() }
}
