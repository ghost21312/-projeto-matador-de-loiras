import SwiftUI

/// Treinador de corrida: plano por objetivo, treino do dia guiado por voz e ajuste para quem também faz academia.
enum RunCoachToday {
    static let orange = Color(red: 0.98, green: 0.42, blue: 0.13)
    /// Treino de perna no dia anterior (pelo nome da rotina ou dos grupos dos exercícios).
    static func legsYesterday(_ db: Database, on day: Date = .now) -> Bool {
        let cal = Calendar.current
        guard let y = cal.date(byAdding: .day, value: -1, to: day) else { return false }
        let words = ["perna", "leg", "inferior", "quadricep", "posterior", "gluteo"]
        return (db.training?.workouts ?? []).contains { w in
            guard cal.isDate(w.start, inSameDayAs: y) else { return false }
            let t = FoodSearch.normalize(w.routine)
            return words.contains { t.contains($0) }
        }
    }
    static func fiveK(_ db: Database) -> Double {
        guard let p = db.runCoach else { return 30 * 60 }
        return min(p.fiveK, RunCoach.estimate5K(db.runs ?? []) ?? p.fiveK)
    }
    static func sessions(_ db: Database) -> [RunCoach.Session] {
        guard let p = db.runCoach else { return [] }
        return RunCoach.plan(p, fiveK: fiveK(db))
    }
    /// Treino de hoje já ajustado (perna ontem, "não estou 100%").
    static func session(_ db: Database, on day: Date = .now) -> RunCoach.Session? {
        guard let p = db.runCoach else { return nil }
        let key = RunCoach.dayKey(day, .current)
        guard let s = sessions(db).first(where: { $0.key == key }) else { return nil }
        return RunCoach.adapt(s, legsYesterday: legsYesterday(db, on: day), notFeelingWell: (p.unwell ?? []).contains(key), fiveK: fiveK(db), goal: p.goal, weeks: p.weeks)
    }
    static func done(_ db: Database, _ key: String) -> Bool { db.runCoach?.done?[key] != nil }
    static func tone(_ k: RunCoach.Kind) -> Tone {
        switch k { case .intervals, .test: .rose; case .tempo: .sand; case .long: .lilac; case .runWalk: .green; case .easy, .recovery: .blue; case .rest: .gray }
    }
    /// Linha para o Leo saber do plano.
    static func context(_ db: Database) -> String? {
        guard let p = db.runCoach else { return nil }
        let week = (Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: p.start), to: .now).day ?? 0) / 7 + 1
        var t = "Plano de corrida: \(p.goal.title), semana \(min(max(1, week), p.weeks)) de \(p.weeks), 5 km em \(RunMath.clock(fiveK(db)))"
        if let s = session(db) { t += "; hoje: \(s.title) (\(s.detail))" + (done(db, s.key) ? " — já feito" : "") } else { t += "; hoje sem corrida no plano" }
        return t
    }
}

/// Cartão na aba Treino: treino de corrida de hoje ou convite para montar o plano.
struct RunCoachCard: View {
    @EnvironmentObject var store: Store
    @ObservedObject private var tracker = RunTracker.shared
    @Binding var running: Bool
    @State private var setup = false
    @State private var planOpen = false
    @State private var detail: RunCoach.Session?

    var body: some View {
        Group {
            if store.db.runCoach == nil { intro } else { today }
        }
        .sheet(isPresented: $setup) { RunCoachSetup().environmentObject(store) }
        .sheet(isPresented: $planOpen) { RunPlanView(running: $running).environmentObject(store) }
        .sheet(item: $detail) { s in SessionDetail(session: s) { tracker in tracker.planned = s; detail = nil; DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { running = true } }.presentationDetents([.large]) }
    }

    private var intro: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                ZStack {
                    Circle().fill(LinearGradient(colors: [RunCoachToday.orange, Color(red: 1, green: 0.62, blue: 0.25)], startPoint: .topLeading, endPoint: .bottomTrailing))
                    Image(systemName: "figure.run").font(.title3.weight(.bold)).foregroundStyle(.white)
                }.frame(width: 46, height: 46)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Treinador de corrida").font(.headline).foregroundStyle(ink)
                    Text("Plano semanal com tiros, ritmo e longão, guiado por voz").font(.caption).foregroundStyle(muted)
                }
            }
            HStack(spacing: 8) {
                chip("5 km", "flag.checkered"); chip("10 km", "flag.checkered"); chip("21 km", "flag.checkered"); chip("Híbrido", "dumbbell")
            }
            Button { setup = true } label: { Label("Montar meu plano", systemImage: "sparkles") }.buttonStyle(SoftButtonStyle())
        }.panel()
    }
    private func chip(_ t: String, _ s: String) -> some View {
        Label(t, systemImage: s).font(.caption.weight(.semibold)).foregroundStyle(RunCoachToday.orange)
            .padding(.horizontal, 10).padding(.vertical, 6).background(RunCoachToday.orange.opacity(0.1), in: Capsule())
    }

    @ViewBuilder private var today: some View {
        let db = store.db
        let s = RunCoachToday.session(db)
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label("Corrida de hoje", systemImage: "figure.run").font(.caption.weight(.bold)).foregroundStyle(RunCoachToday.orange)
                Spacer()
                Button { planOpen = true } label: { Text("Ver plano").font(.caption.weight(.semibold)) }.foregroundStyle(accentInk)
            }
            if let s {
                let tone = RunCoachToday.tone(s.kind)
                HStack(alignment: .top, spacing: 14) {
                    IconBadge(symbol: RunCoachToday.done(db, s.key) ? "checkmark" : s.kind.symbol, tone: RunCoachToday.done(db, s.key) ? .green : tone, size: 48)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(s.title).font(.title3.weight(.bold)).foregroundStyle(ink)
                        Text(s.detail).font(.subheadline).foregroundStyle(muted).fixedSize(horizontal: false, vertical: true)
                        if s.km > 0 { Text("≈ \(String(format: "%.1f", s.km).replacingOccurrences(of: ".", with: ",")) km").font(.caption.weight(.semibold)).foregroundStyle(tone.ink) }
                    }
                }
                if !s.segments.isEmpty { SegmentStrip(segments: s.segments).frame(height: 26) }
                if s.kind != .rest {
                    Button { detail = s } label: {
                        Label("Aquecimento e como fazer", systemImage: "play.circle.fill").font(.subheadline.weight(.semibold))
                    }.foregroundStyle(RunCoachToday.orange)
                }
                if let note = s.note {
                    Label(note, systemImage: "info.circle").font(.caption).foregroundStyle(Tone.sand.ink)
                        .padding(10).frame(maxWidth: .infinity, alignment: .leading).background(Tone.sand.fill, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                if RunCoachToday.done(db, s.key) {
                    Label("Feito hoje. Boa!", systemImage: "checkmark.seal.fill").font(.subheadline.weight(.semibold)).foregroundStyle(accentInk)
                } else if s.kind != .rest && tracker.state == .idle {
                    HStack(spacing: 10) {
                        Button { tracker.planned = s; running = true } label: { Label("Começar treino guiado", systemImage: "play.fill") }.buttonStyle(SoftButtonStyle())
                        Button { toggleUnwell(s.key) } label: {
                            Image(systemName: (db.runCoach?.unwell ?? []).contains(s.key) ? "heart.fill" : "bandage")
                                .font(.headline).frame(width: 48, height: 48)
                                .background(Tone.rose.fill, in: Circle()).foregroundStyle(Tone.rose.ink)
                        }.buttonStyle(PressScale()).accessibilityLabel("Não estou 100% hoje")
                    }
                }
            } else {
                HStack(spacing: 12) {
                    IconBadge(symbol: "bed.double.fill", tone: .gray, size: 44)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Sem corrida hoje no plano").font(.headline).foregroundStyle(ink)
                        Text(next(db).map { "Próxima: \($0.title) · \($0.date.formatted(.dateTime.weekday(.wide)))" } ?? "Plano concluído. Monte o próximo!").font(.caption).foregroundStyle(muted)
                    }
                }
            }
        }.panel()
    }
    private func next(_ db: Database) -> RunCoach.Session? {
        let today = RunCoach.dayKey(.now, .current)
        return RunCoachToday.sessions(db).first { $0.key > today }
    }
    private func toggleUnwell(_ key: String) {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        withAnimation(.spring(duration: 0.35)) {
            store.save { db in
                var list = db.runCoach?.unwell ?? []
                if list.contains(key) { list.removeAll { $0 == key } } else { list.append(key) }
                db.runCoach?.unwell = list
            }
        }
    }
}

/// Barra colorida com as etapas do treino (largura proporcional à distância/tempo).
struct SegmentStrip: View {
    var segments: [RunCoach.Segment]
    var body: some View {
        GeometryReader { g in
            let weights: [Double] = segments.map(Self.weight)
            let total: Double = max(0.01, weights.reduce(0, +))
            let usable: Double = Double(g.size.width) - Double(max(0, segments.count - 1)) * 2
            HStack(spacing: 2) {
                ForEach(Array(segments.enumerated()), id: \.offset) { i, s in
                    RoundedRectangle(cornerRadius: 4, style: .continuous).fill(color(s.part))
                        .frame(width: CGFloat(max(3, usable * weights[i] / total)), height: s.part == .work ? g.size.height : g.size.height * 0.55)
                }
            }.frame(maxHeight: .infinity, alignment: .bottom)
        }
        .accessibilityHidden(true)
    }
    static func weight(_ s: RunCoach.Segment) -> Double {
        if let m = s.meters { return max(0.05, m / 1000) }
        let secs: Double = s.seconds ?? 60
        return max(0.05, secs / 300)
    }
    func color(_ p: RunCoach.Segment.Part) -> Color {
        switch p {
        case .work: RunCoachToday.orange
        case .warmup, .cooldown: Tone.blue.ink.opacity(0.45)
        case .recover, .walk: Color.gray.opacity(0.3)
        case .steady: Tone.blue.ink.opacity(0.7)
        }
    }
}

/// Montar o plano: objetivo, semanas, dias, longão e ritmo atual.
struct RunCoachSetup: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var goal: RunCoach.Goal = .hybrid
    @State private var weeks = 8
    @State private var days: Set<Int> = [2, 4, 7]
    @State private var longDay = 7
    @State private var minutes = 30
    @State private var seconds = 0
    private let names = ["", "Dom", "Seg", "Ter", "Qua", "Qui", "Sex", "Sáb"]

    var body: some View {
        NavigationStack {
            Form {
                Section("Objetivo") {
                    ForEach(RunCoach.Goal.allCases) { g in
                        Button { withAnimation { goal = g; weeks = g.defaultWeeks } } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(g.title).foregroundStyle(ink)
                                    Text(g.detail).font(.caption).foregroundStyle(muted)
                                }
                                Spacer()
                                if goal == g { Image(systemName: "checkmark.circle.fill").foregroundStyle(RunCoachToday.orange) }
                            }
                        }
                    }
                }
                Section {
                    HStack(spacing: 6) {
                        ForEach([2, 3, 4, 5, 6, 7, 1], id: \.self) { d in
                            let on = days.contains(d)
                            Button {
                                withAnimation(.snappy) { if on { if days.count > 2 { days.remove(d) } } else { days.insert(d) } }
                                if !days.contains(longDay), let l = days.sorted().last { longDay = l }
                            } label: {
                                Text(names[d]).font(.caption.weight(.semibold)).frame(maxWidth: .infinity).padding(.vertical, 10)
                                    .background(on ? RunCoachToday.orange : Color.gray.opacity(0.12), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                    .foregroundStyle(on ? .white : ink)
                            }.buttonStyle(.plain)
                        }
                    }
                    Picker("Longão", selection: $longDay) { ForEach(days.sorted(), id: \.self) { Text(names[$0]).tag($0) } }
                    Stepper("\(weeks) semanas", value: $weeks, in: 4...20)
                } header: { Text("Dias de corrida (\(days.count) por semana)") } footer: {
                    Text(days.count >= 6 ? "Correndo quase todo dia: a maioria vira leve/regenerativo. Só 2 treinos fortes por semana." : "Treinos fortes ficam longe do longão e um do outro.")
                }
                Section {
                    HStack {
                        Text("Seus 5 km hoje")
                        Spacer()
                        Picker("min", selection: $minutes) { ForEach(15...60, id: \.self) { Text("\($0) min").tag($0) } }.labelsHidden()
                        Picker("s", selection: $seconds) { ForEach(Array(stride(from: 0, to: 60, by: 5)), id: \.self) { Text(String(format: "%02d s", $0)).tag($0) } }.labelsHidden()
                    }
                    let p = RunCoach.Paces(fiveKSeconds: Double(minutes * 60 + seconds))
                    LabeledContent("Leve", value: RunCoach.clock(p.easy) + "/km")
                    LabeledContent("Ritmo forte", value: RunCoach.clock(p.tempo) + "/km")
                    LabeledContent("Tiros", value: RunCoach.clock(p.interval) + "/km")
                } header: { Text("Ritmo") } footer: {
                    Text("Estimado pelas suas corridas recentes. Quando você correr mais rápido, os ritmos se ajustam sozinhos.")
                }
                Section("Academia + corrida") {
                    Label("No dia seguinte ao treino de perna, o treino forte vira leve automaticamente.", systemImage: "dumbbell")
                    Label("Mesmo dia: academia antes ou corrida leve, com algumas horas entre os dois.", systemImage: "clock")
                    Label("Sentiu dor ou cansaço? Toque no curativo: o treino vira regenerativo.", systemImage: "bandage")
                }.font(.footnote).foregroundStyle(muted)
            }
            .navigationTitle("Plano de corrida").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Criar") { save() }.fontWeight(.semibold) }
            }
            .onAppear(perform: load)
        }
    }
    private func load() {
        if let p = store.db.runCoach {
            goal = p.goal; weeks = p.weeks; days = Set(p.runDays); longDay = p.longDay
            minutes = Int(p.fiveK) / 60; seconds = Int(p.fiveK) % 60 / 5 * 5
        } else if let t = RunCoach.estimate5K(store.db.runs ?? []) {
            minutes = max(15, min(60, Int(t) / 60)); seconds = Int(t) % 60 / 5 * 5
        }
    }
    private func save() {
        let cal = Calendar.current
        // Começa na segunda desta semana (os dias que já passaram ficam como histórico).
        var start = cal.startOfDay(for: .now)
        while cal.component(.weekday, from: start) != 2 { start = cal.date(byAdding: .day, value: -1, to: start) ?? start }
        let plan = RunCoachPlan(goal: goal, start: start, weeks: weeks, runDays: days.sorted(), longDay: days.contains(longDay) ? longDay : (days.sorted().last ?? 7), fiveK: Double(minutes * 60 + seconds))
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        store.save { $0.runCoach = plan }
        dismiss()
    }
}

/// Plano inteiro por semana, com o status de cada treino.
struct RunPlanView: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @Binding var running: Bool
    @State private var detail: RunCoach.Session?
    @State private var editing = false
    @State private var confirmDelete = false

    var body: some View {
        NavigationStack {
            let all = RunCoachToday.sessions(store.db)
            let weeks = Dictionary(grouping: all, by: \.week).sorted { $0.key < $1.key }
            let today = RunCoach.dayKey(.now, .current)
            List {
                if let p = store.db.runCoach {
                    Section {
                        HStack(spacing: 14) {
                            PlanRing(value: Double(p.done?.count ?? 0) / Double(max(1, all.count)))
                                .frame(width: 58, height: 58)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(p.goal.title).font(.headline).foregroundStyle(ink)
                                Text("\(p.done?.count ?? 0) de \(all.count) treinos · 5 km em \(RunMath.clock(RunCoachToday.fiveK(store.db)))").font(.caption).foregroundStyle(muted)
                            }
                        }.padding(.vertical, 4)
                    }
                }
                ForEach(weeks, id: \.key) { w, list in
                    Section("Semana \(w)" + (w % 4 == 0 && w < (store.db.runCoach?.weeks ?? 0) ? " · mais leve" : "")) {
                        ForEach(list) { s in
                            let done = RunCoachToday.done(store.db, s.key)
                            Button { detail = s } label: {
                                HStack(spacing: 12) {
                                    IconBadge(symbol: done ? "checkmark" : s.kind.symbol, tone: done ? .green : RunCoachToday.tone(s.kind), size: 36)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(s.title).font(.subheadline.weight(.semibold)).foregroundStyle(ink)
                                        Text(s.date.formatted(.dateTime.weekday(.wide).day().month(.abbreviated))).font(.caption).foregroundStyle(muted)
                                    }
                                    Spacer()
                                    if s.key == today { Text("Hoje").font(.caption2.weight(.bold)).foregroundStyle(.white).padding(.horizontal, 8).padding(.vertical, 3).background(RunCoachToday.orange, in: Capsule()) }
                                    else if s.key < today && !done { Text("Perdido").font(.caption2).foregroundStyle(muted) }
                                }
                            }
                        }
                    }
                }
                Section {
                    Button("Editar plano") { editing = true }
                    Button("Apagar plano", role: .destructive) { confirmDelete = true }
                }
            }
            .navigationTitle("Plano de corrida").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fechar") { dismiss() } } }
            .sheet(item: $detail) { s in SessionDetail(session: s) { tracker in tracker.planned = s; dismiss(); DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { running = true } }.presentationDetents([.medium, .large]) }
            .sheet(isPresented: $editing) { RunCoachSetup().environmentObject(store) }
            .confirmationDialog("Apagar o plano de corrida?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Apagar", role: .destructive) { store.save { $0.runCoach = nil }; dismiss() }
            } message: { Text("Suas corridas continuam salvas.") }
        }
    }
}

private struct PlanRing: View {
    var value: Double
    var body: some View {
        ZStack {
            Circle().stroke(RunCoachToday.orange.opacity(0.15), lineWidth: 7)
            Circle().trim(from: 0, to: max(0.001, min(1, value))).stroke(RunCoachToday.orange, style: StrokeStyle(lineWidth: 7, lineCap: .round)).rotationEffect(.degrees(-90))
            Text("\(Int((value * 100).rounded()))%").font(.caption.weight(.bold).monospacedDigit()).foregroundStyle(ink)
        }
    }
}

/// Etapas do treino, com ritmo alvo de cada uma.
struct SessionDetail: View {
    var session: RunCoach.Session
    var start: (RunTracker) -> Void
    @ObservedObject private var tracker = RunTracker.shared
    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(session.detail).font(.subheadline).foregroundStyle(muted)
                        if !session.segments.isEmpty { SegmentStrip(segments: session.segments).frame(height: 24) }
                    }.padding(.vertical, 4)
                }
                Section("Como é esse treino") { Text(RunDrill.explain(session.kind)).font(.subheadline).foregroundStyle(muted) }
                if session.kind != .rest { RunDrillList(title: "Aquecimento (antes de correr)", drills: session.kind.hard ? RunDrill.warmup : Array(RunDrill.warmup.prefix(3))) }
                if !session.segments.isEmpty {
                    Section("Etapas") {
                        ForEach(Array(session.segments.enumerated()), id: \.offset) { _, s in
                            HStack {
                                Circle().fill(SegmentStrip(segments: []).color(s.part)).frame(width: 10, height: 10)
                                Text(s.label).foregroundStyle(ink)
                                Spacer()
                                Text(amount(s)).foregroundStyle(muted).monospacedDigit()
                                if let p = s.pace { Text(RunCoach.clock(p) + "/km").font(.subheadline.weight(.semibold).monospacedDigit()).foregroundStyle(ink).frame(width: 74, alignment: .trailing) }
                            }
                        }
                    }
                }
                if session.kind != .rest { RunDrillList(title: "Depois de correr", drills: RunDrill.cooldown) }
                if session.kind != .rest && tracker.state == .idle && Calendar.current.isDateInToday(session.date) {
                    Section { Button { start(tracker) } label: { Label("Começar treino guiado", systemImage: "play.fill") } }
                }
            }
            .navigationTitle(session.title).navigationBarTitleDisplayMode(.inline)
        }
    }
    private func amount(_ s: RunCoach.Segment) -> String {
        if let m = s.meters { return m >= 1000 ? String(format: "%.1f km", m / 1000).replacingOccurrences(of: ".", with: ",") : "\(Int(m)) m" }
        if let t = s.seconds { return t >= 60 ? "\(Int(t / 60)) min" + (Int(t) % 60 > 0 ? " \(Int(t) % 60) s" : "") : "\(Int(t)) s" }
        return ""
    }
}

// MARK: - Aquecimento e educativos de corrida

/// Educativo/aquecimento de corrida com passo a passo e vídeo.
struct RunDrill: Identifiable, Hashable {
    var id: String { name }
    var name: String
    var symbol: String
    var amount: String
    var steps: [String]
    var video: String
    static let warmup: [RunDrill] = [
        RunDrill(name: "Trote leve", symbol: "figure.run", amount: "3–5 min", steps: ["Corra bem devagar, conseguindo conversar.", "Ombros soltos e passos curtos.", "Serve para aquecer o corpo antes dos educativos."], video: "trote leve aquecimento corrida"),
        RunDrill(name: "Balanço de perna", symbol: "figure.flexibility", amount: "10 cada perna", steps: ["Apoie a mão numa parede ou poste.", "Balance a perna de frente para trás, sem forçar.", "Depois de lado a lado, cruzando na frente do corpo."], video: "balanço de perna aquecimento dinâmico corrida"),
        RunDrill(name: "Skipping alto", symbol: "figure.step.training", amount: "2 × 20 m", steps: ["Eleve os joelhos até a altura do quadril, alternando.", "Pise na ponta do pé, rápido e leve.", "Braços acompanham, cotovelo a 90°."], video: "skipping alto educativo corrida como fazer"),
        RunDrill(name: "Anfersen (calcanhar no glúteo)", symbol: "figure.run.circle", amount: "2 × 20 m", steps: ["Leve o calcanhar em direção ao glúteo, alternando.", "Joelho aponta para baixo, tronco reto.", "Passos curtos e rápidos."], video: "anfersen educativo corrida como fazer"),
        RunDrill(name: "Afundo com rotação", symbol: "figure.cross.training", amount: "6 cada lado", steps: ["Dê um passo à frente e desça o joelho de trás.", "Gire o tronco para o lado da perna da frente.", "Volte e troque de perna."], video: "afundo com rotação aquecimento corrida"),
        RunDrill(name: "Acelerações (strides)", symbol: "hare.fill", amount: "4 × 80 m", steps: ["Comece leve e acelere até ~90% no meio.", "Desacelere nos últimos metros.", "Volte andando. Deixa as pernas prontas para os tiros."], video: "strides aceleração corrida como fazer"),
    ]
    static let cooldown: [RunDrill] = [
        RunDrill(name: "Alongamento de panturrilha", symbol: "figure.cooldown", amount: "30 s cada", steps: ["Mãos na parede, uma perna esticada atrás.", "Calcanhar no chão, incline o corpo à frente."], video: "alongamento panturrilha após corrida"),
        RunDrill(name: "Alongamento de quadríceps", symbol: "figure.cooldown", amount: "30 s cada", steps: ["Em pé, segure o pé atrás, puxando o calcanhar ao glúteo.", "Joelhos juntos e quadril encaixado."], video: "alongamento quadríceps após corrida"),
    ]
    /// Como fazer cada tipo de treino.
    static func explain(_ k: RunCoach.Kind) -> String {
        switch k {
        case .easy: "Ritmo de conversa. É a base do condicionamento: a maior parte da semana deve ser assim."
        case .recovery: "Mais lento que o leve. Ajuda a recuperar das pernas e dos treinos fortes."
        case .intervals: "Tiros curtos e fortes com pausa entre eles. Melhoram velocidade e VO₂ máx. Aqueça bem antes."
        case .tempo: "Ritmo 'confortavelmente difícil' por vários minutos seguidos. Melhora a resistência no ritmo de prova."
        case .long: "A corrida mais longa da semana, bem tranquila. Constrói resistência."
        case .runWalk: "Alterna corrida leve e caminhada. Aos poucos os blocos de corrida aumentam."
        case .test: "Teste de 5 km no seu melhor. O tempo recalcula seus ritmos."
        case .rest: "Descanso faz parte do treino: é quando o corpo se adapta."
        }
    }
}

/// Lista de educativos com toque para ver o passo a passo e o vídeo.
struct RunDrillList: View {
    var title: String
    var drills: [RunDrill]
    @State private var open: RunDrill?
    var body: some View {
        Section(title) {
            ForEach(drills) { d in
                Button { open = d } label: {
                    HStack(spacing: 12) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 10, style: .continuous).fill(RunCoachToday.orange.opacity(0.12))
                            Image(systemName: d.symbol).foregroundStyle(RunCoachToday.orange)
                        }.frame(width: 36, height: 36)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(d.name).font(.subheadline.weight(.semibold)).foregroundStyle(ink)
                            Text(d.amount).font(.caption).foregroundStyle(muted)
                        }
                        Spacer()
                        Image(systemName: "play.circle.fill").font(.title3).foregroundStyle(RunCoachToday.orange)
                    }
                }
            }
        }
        .sheet(item: $open) { DrillSheet(drill: $0).presentationDetents([.medium, .large]) }
    }
}

private struct DrillSheet: View {
    var drill: RunDrill
    @Environment(\.dismiss) private var dismiss
    @State private var pulse = false
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    ZStack {
                        LinearGradient(colors: [RunCoachToday.orange.opacity(0.18), Color(red: 1, green: 0.85, blue: 0.6).opacity(0.25)], startPoint: .topLeading, endPoint: .bottomTrailing)
                        Image(systemName: drill.symbol).font(.system(size: 70, weight: .semibold)).foregroundStyle(RunCoachToday.orange)
                            .symbolEffect(.bounce, options: .repeating, value: pulse)
                    }
                    .frame(height: 160).clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                    Label(drill.amount, systemImage: "repeat").font(.subheadline.weight(.semibold)).foregroundStyle(ink)
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(Array(drill.steps.enumerated()), id: \.offset) { i, step in
                            HStack(alignment: .top, spacing: 10) {
                                Text("\(i + 1)").font(.caption.weight(.bold)).foregroundStyle(.white).frame(width: 22, height: 22).background(RunCoachToday.orange, in: Circle())
                                Text(step).font(.subheadline).foregroundStyle(ink).fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }.panel()
                    Button { VideoHelp.open(drill.video) } label: { Label("Assistir vídeo de como fazer", systemImage: "play.rectangle.fill") }.buttonStyle(SoftButtonStyle())
                }.padding(20)
            }
            .background(paper).navigationTitle(drill.name).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fechar") { dismiss() } } }
            .onAppear { pulse = true }
        }
    }
}
