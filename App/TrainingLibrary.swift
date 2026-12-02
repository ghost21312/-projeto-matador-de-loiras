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
struct ExerciseThumb: View {
    var id: String
    var size: CGFloat = 52
    var exerciseName: String = ""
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
        .accessibilityHidden(true)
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
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    TabView {
                        ForEach(0..<max(1, exercise.i), id: \.self) { i in
                            AsyncImage(url: exercise.imageURL(i)) { $0.resizable().scaledToFit() } placeholder: { ProgressView() }
                        }
                    }.tabViewStyle(.page).frame(height: 260).background(.white, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Principais: " + exercise.primary.map(\.name).joined(separator: ", ")).foregroundStyle(ink)
                        if !exercise.secondary.isEmpty { Text("Secundários: " + exercise.secondary.map(\.name).joined(separator: ", ")).foregroundStyle(muted) }
                        Text("Equipamento: " + Equipment.name(exercise.e)).foregroundStyle(muted)
                    }.font(.subheadline).panel()
                    Text("Imagens: free-exercise-db (domínio público).").font(.caption2).foregroundStyle(muted)
                }.padding(20)
            }.background(paper).navigationTitle(exercise.name).navigationBarTitleDisplayMode(.inline)
        }.presentationDetents([.large])
    }
}
