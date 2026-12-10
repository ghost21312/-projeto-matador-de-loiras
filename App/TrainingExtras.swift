import SwiftUI
import Charts

struct ExerciseRef: Identifiable, Hashable { var id: String; var name: String }

/// Campo de carga com "fantasma": mostra em cinza a carga sugerida (da série anterior ou da última vez).
/// Um toque no fantasma preenche o valor e abre o teclado para ajustar.
struct GhostWeightField: View {
    var value: Double?
    var ghost: Double?
    var label: String
    var onChange: (Double?) -> Void
    @FocusState private var focused: Bool
    var body: some View {
        ZStack {
            QuickNumberField(value: value, decimal: true, label: label, focused: $focused) { onChange($0) }
                .opacity(value == nil && ghost != nil && !focused ? 0 : 1)
            if value == nil, let ghost, !focused {
                Button {
                    onChange(ghost)
                    focused = true
                } label: {
                    Text(ActiveWorkout.kg(ghost)).foregroundStyle(muted.opacity(0.55)).frame(maxWidth: .infinity, minHeight: 22)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(label): usar \(ActiveWorkout.kg(ghost)) kg")
            }
        }
        .padding(.vertical, 8)
        .background(paper, in: RoundedRectangle(cornerRadius: 10))
        .overlay {
            if value == nil && ghost != nil && !focused {
                RoundedRectangle(cornerRadius: 10).strokeBorder(style: StrokeStyle(lineWidth: 1, dash: [4, 3])).foregroundStyle(muted.opacity(0.35))
            }
        }
    }
}

/// Campo de número leve para o treino: digita no próprio campo (dá para apagar tudo e escrever outro número)
/// e só grava quando para de digitar ou sai do campo. Antes cada tecla salvava o app inteiro, por isso travava.
struct QuickNumberField: View {
    var value: Double?
    var decimal = false
    var label: String
    var focused: FocusState<Bool>.Binding
    var commit: (Double?) -> Void
    @State private var text = ""
    @State private var pending: Task<Void, Never>?
    static func show(_ v: Double?) -> String {
        guard let v else { return "" }
        return v == v.rounded() ? String(Int(v)) : String(format: "%.1f", v).replacingOccurrences(of: ".", with: ",")
    }
    var parsed: Double? { Double(text.replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespaces)) }
    var body: some View {
        TextField("–", text: $text)
            .keyboardType(decimal ? .decimalPad : .numberPad)
            .multilineTextAlignment(.center).monospacedDigit()
            .focused(focused)
            .accessibilityLabel(label)
            .onAppear { text = Self.show(value) }
            .onChange(of: value) { _, v in if !focused.wrappedValue { text = Self.show(v) } }
            .onChange(of: focused.wrappedValue) { _, isOn in
                if isOn {
                    // Seleciona para substituir: ao tocar, já pode digitar o número novo por cima.
                    DispatchQueue.main.async { UIApplication.shared.sendAction(#selector(UIResponder.selectAll(_:)), to: nil, from: nil, for: nil) }
                } else { save(now: true) }
            }
            .onChange(of: text) { _, _ in save(now: false) }
    }
    private func save(now: Bool) {
        pending?.cancel()
        let v = parsed
        if now {
            if text.isEmpty && !decimal { text = Self.show(value); return }
            if v != value { commit(v) }
            text = Self.show(v ?? (decimal ? nil : value))
            return
        }
        guard !text.isEmpty || decimal else { return }
        pending = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(700))
            guard !Task.isCancelled, v != value else { return }
            commit(v)
        }
    }
}

/// Etiqueta "Sugestão" com borda neon.
struct SuggestionTag: View {
    @State private var glow = false
    var body: some View {
        Text("SUGESTÃO").font(.system(size: 10, weight: .heavy)).tracking(0.8)
            .foregroundStyle(Color(red: 0.55, green: 0.25, blue: 0.95))
            .padding(.horizontal, 8).padding(.vertical, 3)
            .overlay(Capsule().strokeBorder(Color(red: 0.62, green: 0.35, blue: 1), lineWidth: 1.2))
            .shadow(color: Color(red: 0.62, green: 0.35, blue: 1).opacity(glow ? 0.8 : 0.3), radius: glow ? 6 : 2)
            .onAppear { withAnimation(.easeInOut(duration: 1.4).repeatForever()) { glow = true } }
    }
}

/// Gráfico de progressão de carga de um exercício.
struct ExerciseProgressView: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) var dismiss
    var ref: ExerciseRef
    @State private var metric = "Carga"
    var points: [TrainingMath.LiftPoint] { TrainingMath.progress(ref.id, in: store.db.training?.workouts ?? []) }
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack(spacing: 12) {
                        ExerciseThumb(id: ref.id, size: 52)
                        Text(ref.name).font(.title3.bold()).foregroundStyle(ink)
                    }
                    if points.isEmpty {
                        Text("Ainda sem cargas registradas. Marque as séries com o peso no treino e o gráfico aparece aqui.").font(.subheadline).foregroundStyle(muted).panel()
                    } else {
                        Picker("Métrica", selection: $metric) { Text("Carga").tag("Carga"); Text("1RM estimado").tag("1RM") }.pickerStyle(.segmented)
                        Chart(points, id: \.date) { p in
                            let v = metric == "Carga" ? p.weight : p.oneRM
                            AreaMark(x: .value("Dia", p.date), y: .value("kg", v)).foregroundStyle(LinearGradient(colors: [accent.opacity(0.25), accent.opacity(0.02)], startPoint: .top, endPoint: .bottom))
                            LineMark(x: .value("Dia", p.date), y: .value("kg", v)).foregroundStyle(accent).lineStyle(StrokeStyle(lineWidth: 3)).interpolationMethod(.monotone)
                            PointMark(x: .value("Dia", p.date), y: .value("kg", v)).foregroundStyle(accent)
                        }
                        .chartYScale(domain: .automatic(includesZero: false))
                        .frame(height: 220).panel()
                        let first = points.first!, last = points.last!
                        HStack(spacing: 0) {
                            tile("\(ActiveWorkout.kg(last.weight)) kg × \(last.reps)", "última vez")
                            tile("\(ActiveWorkout.kg(points.map(\.weight).max())) kg", "recorde")
                            tile((last.weight - first.weight >= 0 ? "+" : "") + "\(ActiveWorkout.kg(last.weight - first.weight)) kg", "desde o início")
                        }.panel()
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Histórico").font(.headline).foregroundStyle(ink)
                            ForEach(points.reversed(), id: \.date) { p in
                                HStack {
                                    Text(p.date.formatted(.dateTime.day().month(.abbreviated))).foregroundStyle(muted)
                                    Spacer()
                                    Text("\(ActiveWorkout.kg(p.weight)) kg × \(p.reps)").fontWeight(.semibold).foregroundStyle(ink)
                                }.font(.subheadline)
                            }
                        }.panel()
                        Text("Para progredir: quando fizer todas as séries com as repetições completas, aumente a carga um pouco (≈ 2,5 a 5%) na próxima vez. 1RM estimado pela fórmula de Epley.")
                            .font(.caption).foregroundStyle(muted)
                    }
                }.padding(20)
            }
            .background(paper).navigationTitle("Progresso").navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Fechar") { dismiss() } }
        }
    }
    private func tile(_ v: String, _ t: String) -> some View {
        VStack(spacing: 2) { Text(v).font(.system(.subheadline, design: .rounded).bold()).foregroundStyle(ink).lineLimit(1).minimumScaleFactor(0.7); Text(t).font(.caption2).foregroundStyle(muted) }.frame(maxWidth: .infinity)
    }
}

/// Cargas: último peso de cada exercício e a variação em relação à vez anterior.
struct LoadsCard: View {
    var workouts: [Workout]
    @State private var showing: ExerciseRef?
    @State private var expanded = false
    var body: some View {
        let list = TrainingMath.tracked(workouts)
        if !list.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Cargas").font(.headline).foregroundStyle(ink)
                    Spacer()
                    Image(systemName: "chart.line.uptrend.xyaxis").foregroundStyle(accentInk)
                }
                ForEach(list.prefix(expanded ? 60 : 6)) { t in
                    Button { showing = ExerciseRef(id: t.id, name: t.name) } label: {
                        HStack(spacing: 10) {
                            ExerciseThumb(id: t.id, size: 34)
                            Text(t.name).font(.subheadline).foregroundStyle(ink).lineLimit(1)
                            Spacer()
                            if let c = t.change, c != 0 {
                                Text((c > 0 ? "▲ " : "▼ ") + ActiveWorkout.kg(abs(c))).font(.caption.weight(.bold)).foregroundStyle(c > 0 ? accentInk : Tone.rose.ink)
                            }
                            Text("\(ActiveWorkout.kg(t.last.weight)) kg").font(.subheadline.weight(.semibold).monospacedDigit()).foregroundStyle(ink)
                            Image(systemName: "chevron.right").font(.caption).foregroundStyle(muted)
                        }
                    }.buttonStyle(.plain)
                }
                if list.count > 6 { Button(expanded ? "Mostrar menos" : "Ver todos (\(list.count))") { withAnimation { expanded.toggle() } }.font(.subheadline) }
            }.panel()
            .sheet(item: $showing) { ExerciseProgressView(ref: $0) }
        }
    }
}

/// Resumo explicando um plano de treino (antes de copiar ou para o próprio).
struct PlanBriefView: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) var dismiss
    var title: String
    var author: String?
    var days: Int
    var routines: [Routine]
    /// nil: só leitura (plano próprio).
    var onUse: (() -> Void)?
    var body: some View {
        let brief = TrainingMath.brief(routines, days: days, info: ExerciseDB.info)
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    VStack(alignment: .leading, spacing: 6) {
                        if let author { Text("Treino de \(author)").font(.subheadline.weight(.semibold)).foregroundStyle(accentInk) }
                        Text(title).font(.largeTitle.bold()).foregroundStyle(ink)
                        Text("\(routines.count) treinos em rodízio (\(routines.map(\.name).joined(separator: " → "))), \(days)x por semana. Cada um se repete ≈ \(String(format: "%.1f", brief.perWeek).replacingOccurrences(of: ".", with: ","))x por semana.")
                            .font(.subheadline).foregroundStyle(muted)
                    }
                    ForEach(Array(zip(routines, brief.sessions)), id: \.0.id) { pair in
                        let r = pair.0, s = pair.1
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Text(r.name).font(.title3.bold()).foregroundStyle(ink)
                                Spacer()
                                Text("\(s.sets) séries · ≈ \(s.minutes) min").font(.caption.weight(.semibold)).foregroundStyle(accentInk)
                                    .padding(.horizontal, 10).padding(.vertical, 5).background(mint, in: Capsule())
                            }
                            if !r.detail.isEmpty { Text(r.detail).font(.subheadline).foregroundStyle(muted) }
                            RoutineList(routine: r)
                        }.panel()
                    }
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Séries por semana em cada músculo").font(.headline).foregroundStyle(ink)
                        ForEach(brief.weekly.filter { $0.value >= 1 }.sorted { $0.value > $1.value }, id: \.key) { item in
                            let m = item.key, v = item.value
                            HStack {
                                Text(m.name).font(.subheadline).foregroundStyle(ink).frame(width: 120, alignment: .leading)
                                GeometryReader { g in Capsule().fill(v < 10 ? Tone.sand.ink.opacity(0.7) : (v > 20 ? Tone.rose.ink.opacity(0.7) : accent)).frame(width: g.size.width * min(1, v / 24)) }.frame(height: 10)
                                Text("\(Int(v.rounded()))").font(.subheadline.monospacedDigit().weight(.semibold)).foregroundStyle(ink).frame(width: 30, alignment: .trailing)
                            }
                        }
                        Text("A faixa mais estudada para crescer é de 10 a 20 séries por músculo por semana (meta-análises de Schoenfeld 2017 e Pelland 2024). Secundário conta meia série.")
                            .font(.caption).foregroundStyle(muted)
                        if !brief.low.isEmpty { Text("Pouco volume: \(brief.low.map(\.name).joined(separator: ", ")).").font(.caption.weight(.semibold)).foregroundStyle(Tone.sand.ink) }
                    }.panel()
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Como seguir").font(.headline).foregroundStyle(ink)
                        Label("Na hora do treino, o peso da última vez aparece em cinza. Toque nele para usar ou digite outro.", systemImage: "1.circle.fill")
                        Label("Fez todas as repetições em todas as séries? Suba um pouco a carga na próxima.", systemImage: "2.circle.fill")
                        Label("Última série perto da falha; descanse 1 a 2 min nos compostos.", systemImage: "3.circle.fill")
                        Label("O app sugere o próximo treino do rodízio na aba Treino.", systemImage: "4.circle.fill")
                    }.font(.subheadline).foregroundStyle(ink).panel()
                }.padding(20).padding(.bottom, 90)
            }
            .background(paper)
            .safeAreaInset(edge: .bottom) {
                if let onUse {
                    Button("Usar este treino") { onUse(); dismiss() }.buttonStyle(SoftButtonStyle())
                        .padding(.horizontal, 20).padding(.vertical, 10).background(paper.opacity(0.96))
                }
            }
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Fechar") { dismiss() } } }
        }
    }
}

/// Exercícios de uma rotina separados por seção (Peito, Ombro, Tríceps…).
struct RoutineList: View {
    var routine: Routine
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(routine.exercises.enumerated()), id: \.element.id) { i, e in
                if let g = e.group, i == 0 || routine.exercises[i - 1].group != g {
                    Text(g.uppercased()).font(.caption.weight(.heavy)).tracking(0.6).foregroundStyle(muted).padding(.top, i == 0 ? 0 : 6)
                }
                HStack(spacing: 10) {
                    ExerciseThumb(id: e.exercise, size: 36)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(e.name).font(.subheadline.weight(.medium)).foregroundStyle(ink)
                        Text("\(e.sets.count) × \(e.sets.first?.reps ?? 10)" + (e.sets.first?.weight.map { " · \(ActiveWorkout.kg($0)) kg" } ?? "")).font(.caption).foregroundStyle(muted)
                    }
                    Spacer()
                    if e.suggested == true { SuggestionTag() }
                }
                .padding(e.suggested == true ? 8 : 0)
                .overlay {
                    if e.suggested == true {
                        RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color(red: 0.62, green: 0.35, blue: 1).opacity(0.55), style: StrokeStyle(lineWidth: 1.2, dash: [5, 4]))
                    }
                }
            }
        }
    }
}

/// Treinos publicados pelo grupo: ver resumo, copiar, publicar o seu.
struct GroupPlansCard: View {
    @EnvironmentObject var store: Store
    @ObservedObject var service = GroupService.shared
    @State private var viewing: SharedPlan?
    @State private var sharing = false
    @State private var copied: String?
    var mine: [Routine] { store.db.training?.routines ?? [] }
    var body: some View {
        if service.configured, service.group != nil {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Treinos do grupo").font(.headline).foregroundStyle(ink)
                    Spacer()
                    if !mine.isEmpty { Button("Compartilhar o meu") { sharing = true }.font(.subheadline.weight(.semibold)) }
                }
                if service.plans.isEmpty {
                    Text("Ninguém publicou ainda. Publique o seu e o pessoal pode copiar com um toque.").font(.subheadline).foregroundStyle(muted)
                }
                ForEach(service.plans) { p in
                    let author = service.members.first { $0.id == p.user_id }
                    Button { viewing = p } label: {
                        HStack(spacing: 12) {
                            Avatar(member: author, size: 40)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(p.name).font(.subheadline.weight(.semibold)).foregroundStyle(ink)
                                Text("\(p.user_id == service.userID ? "Você" : author?.name ?? "Alguém") · \(p.routines.map(\.name).joined(separator: " / ")) · \(p.days)x/semana")
                                    .font(.caption).foregroundStyle(muted).lineLimit(1)
                            }
                            Spacer()
                            Text(p.user_id == service.userID ? "Seu" : "Ver").font(.caption.weight(.bold)).foregroundStyle(accentInk)
                                .padding(.horizontal, 10).padding(.vertical, 5).background(mint, in: Capsule())
                        }
                    }.buttonStyle(PressScale())
                    .contextMenu {
                        if p.user_id == service.userID { Button("Remover do grupo", systemImage: "trash", role: .destructive) { Task { await service.run { try await service.deletePlan(p) } } } }
                    }
                }
                if let copied { Label(copied, systemImage: "checkmark.circle.fill").font(.caption.weight(.semibold)).foregroundStyle(accentInk) }
                if let problem = service.problem { Text(problem).font(.caption).foregroundStyle(Tone.rose.ink) }
            }.panel()
            .sheet(item: $viewing) { p in
                PlanBriefView(title: p.name, author: p.user_id == service.userID ? nil : service.members.first { $0.id == p.user_id }?.name,
                              days: p.days, routines: p.routines, onUse: p.user_id == service.userID ? nil : { use(p) })
            }
            .task(id: service.group?.id) {
                // O PPL do Arthur vai para o grupo uma vez, para o pessoal poder copiar.
                guard PersonalPlan.isArthur(store.db.profile.name), !UserDefaults.standard.bool(forKey: "mdl.arthur.shared"),
                      store.db.training?.split == SplitTemplate.arthur.title, !mine.isEmpty else { return }
                try? await Task.sleep(for: .seconds(3))
                do { try await service.share(name: SplitTemplate.arthur.title, days: 5, routines: mine); UserDefaults.standard.set(true, forKey: "mdl.arthur.shared") } catch {}
            }
            .alert("Compartilhar com o grupo", isPresented: $sharing) {
                Button("Publicar") { publish() }
                Button("Cancelar", role: .cancel) {}
            } message: { Text("Seu treino (\(mine.map(\.name).joined(separator: " / "))) aparece para o grupo copiar. Ao editar, publique de novo para atualizar.") }
        }
    }
    private var planName: String {
        let first = (service.me?.name ?? store.db.profile.name).split(separator: " ").first.map(String.init) ?? "Meu"
        let split = store.db.training?.split ?? "treino"
        return split.localizedCaseInsensitiveContains(first) ? split : "\(split) do \(first)"
    }
    private func publish() {
        let routines = mine, days = TrainingPlanDays.days(store.db)
        Task { await service.run { try await service.share(name: planName, days: days, routines: routines) }; if service.problem == nil { copied = "Publicado no grupo." } }
    }
    private func use(_ p: SharedPlan) {
        // Ids novos para não misturar com o do autor.
        let routines = p.routines.map { r -> Routine in
            var r = r; r.id = UUID()
            r.exercises = r.exercises.map { var e = $0; e.id = UUID(); e.sets = e.sets.map { var s = $0; s.id = UUID(); s.weight = nil; return s }; return e }
            return r
        }
        store.save { db in var t = db.training ?? TrainingData(); t.routines = routines; t.split = p.name; db.training = t }
        withAnimation { copied = "\(p.name) agora é o seu treino." }
    }
}

enum TrainingPlanDays {
    /// Dias de treino por semana, pelo hábito de academia (padrão 5).
    static func days(_ db: Database) -> Int {
        db.habits.first { $0.enabled && ["academia", "treino", "musculação"].contains($0.role.lowercased()) }.map { max(1, min(7, $0.weekdays.count)) } ?? 5
    }
}
