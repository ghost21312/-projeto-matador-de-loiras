import SwiftUI

/// Conversa estilo WhatsApp que monta a rotina: pergunta o que a pessoa já faz e o que quer fazer,
/// e no fim mostra a rotina para revisar. A IA organiza as respostas; sem IA, as opções marcadas montam o básico.
struct RoutineChat: View {
    @Binding var blocks: [PlanBlock]
    @Binding var goals: [AreaGoal]
    @Binding var habits: [HabitChoice]
    @Binding var done: Bool
    var context: String
    var aiEnabled: Bool
    var model: String?

    struct Question {
        var key: String
        var text: String
        var options: [String] = []
        var multi = false
        var placeholder: String? = nil
        var skippable = true
        var when: ([String: [String]]) -> Bool = { _ in true }
    }
    struct Line: Identifiable, Equatable { let id = UUID(); var bot: Bool; var text: String }

    static let workOptions = ["CLT / emprego fixo", "Negócio próprio ou projeto", "Freelancer / autônomo", "Estágio", "Não trabalho agora"]
    static let studyOptions = ["Escola / ensino médio", "Faculdade", "Curso técnico", "Estudo por conta (código, vídeos, cursos)", "Idiomas", "Não estudo agora"]
    static let wishOptions = ["Ler", "Correr", "Meditar", "Sair mais", "Estudar inglês", "Cozinhar", "Praticar um esporte"]
    static let dailyOptions = ["Água", "Café (limite)", "Leitura", "Cuidados com a pele", "Planejar o dia", "Registrar gastos"]
    static func works(_ a: [String: [String]]) -> Bool { !(a["trabalho"] ?? []).filter { $0 != "Não trabalho agora" }.isEmpty }
    static func studies(_ a: [String: [String]]) -> Bool { !(a["estudo"] ?? []).filter { $0 != "Não estudo agora" }.isEmpty }

    static let questions: [Question] = [
        Question(key: "inicio", text: "Agora é a parte da rotina. Vai me respondendo que eu vou montando tudo. Bora?", options: ["Bora"], skippable: false),
        Question(key: "trabalho", text: "Você trabalha hoje? Pode marcar mais de um.", options: workOptions, multi: true),
        Question(key: "trabalho_como", text: "Me conta como é: onde, quais dias e horários.", placeholder: "Ex.: Nexus, agência de marketing com o Theo, seg a sex das 9h às 13h", when: works),
        Question(key: "trabalho_meta", text: "E no trabalho, o que você quer melhorar?", options: ["Render mais", "Entregar no prazo", "Organizar o cronograma", "Conseguir clientes", "Crescer na carreira"], multi: true, placeholder: "Ou escreve do seu jeito", when: works),
        Question(key: "estudo", text: "E estudo? Marca o que fizer sentido pra você.", options: studyOptions, multi: true),
        Question(key: "estudo_como", text: "O que você estuda, quando e por quanto tempo?", placeholder: "Ex.: programação e vídeos de desenvolvimento pessoal, umas 1h à noite", when: studies),
        Question(key: "ja_faz", text: "O que você já faz toda semana? Esporte, igreja, sair, hobby, qualquer coisa.", placeholder: "Ex.: futebol quarta à noite, igreja domingo"),
        Question(key: "quer_fazer", text: "E o que você gostaria de começar a fazer na semana?", options: wishOptions, multi: true, placeholder: "Ou escreve outra coisa"),
        Question(key: "fim_de_semana", text: "Como costuma ser seu fim de semana?", placeholder: "Ex.: praia no sábado, almoço com a família no domingo"),
        Question(key: "relacoes", text: "Amizades, família, vida social: quer melhorar alguma coisa?", options: ["Conversar melhor", "Conhecer pessoas", "Mais tempo com a família", "Ver amigos mais vezes", "Mais confiança"], multi: true, placeholder: "Ou escreve do seu jeito"),
        Question(key: "financas", text: "E as finanças, onde você quer chegar?", options: ["Juntar reserva", "Aumentar a renda", "Controlar gastos", "Quitar dívidas", "Investir"], multi: true, placeholder: "Ou escreve do seu jeito"),
        Question(key: "habitos", text: "Última: quais hábitos pequenos você quer marcar todo dia?", options: dailyOptions, multi: true),
    ]

    @State private var lines: [Line] = []
    @State private var index = -1
    @State private var replies: [String: [String]] = [:]
    @State private var selected: [String] = []
    @State private var input = ""
    @State private var typing = false
    @State private var building = false
    @State private var editing: PlanBlock?

    var current: Question? { (0..<Self.questions.count).contains(index) ? Self.questions[index] : nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(lines) { line in bubble(line).transition(.move(edge: .bottom).combined(with: .opacity)) }
            if typing || building { typingBubble.transition(.opacity) }
            if done { review.transition(.move(edge: .bottom).combined(with: .opacity)) }
            if let q = current, !typing, !done { composer(q).transition(.move(edge: .bottom).combined(with: .opacity)) }
        }
        .animation(.spring(duration: 0.35), value: lines)
        .animation(.spring(duration: 0.35), value: typing)
        .animation(.spring(duration: 0.35), value: done)
        .onAppear { if lines.isEmpty && !done { advance() } }
        .sheet(item: $editing) { block in BlockEditor(block: block) { updated in
            if let i = blocks.firstIndex(where: { $0.id == updated.id }) { blocks[i] = updated }
        } onDelete: { blocks.removeAll { $0.id == block.id } } }
    }

    // MARK: Bolhas
    private func bubble(_ line: Line) -> some View {
        HStack {
            if !line.bot { Spacer(minLength: 50) }
            Text(line.text).font(.body).foregroundStyle(line.bot ? ink : .white)
                .padding(.horizontal, 14).padding(.vertical, 10)
                .background(line.bot ? Color.white : accent, in: UnevenRoundedRectangle(topLeadingRadius: 20, bottomLeadingRadius: line.bot ? 6 : 20, bottomTrailingRadius: line.bot ? 20 : 6, topTrailingRadius: 20, style: .continuous))
                .shadow(color: .black.opacity(line.bot ? 0.05 : 0), radius: 6, y: 2)
                .fixedSize(horizontal: false, vertical: true)
            if line.bot { Spacer(minLength: 50) }
        }
    }
    private var typingBubble: some View {
        HStack(spacing: 5) {
            ForEach(0..<3, id: \.self) { i in
                Circle().fill(muted.opacity(0.6)).frame(width: 7, height: 7)
                    .phaseAnimator([0.3, 1]) { c, v in c.opacity(v).scaleEffect(0.8 + 0.2 * v) } animation: { _ in .easeInOut(duration: 0.45).delay(Double(i) * 0.15) }
            }
            if building { Text("Montando sua rotina…").font(.caption).foregroundStyle(muted).padding(.leading, 4) }
        }
        .padding(.horizontal, 14).padding(.vertical, 12).background(.white, in: Capsule())
        .accessibilityLabel(building ? "Montando sua rotina" : "Digitando")
    }

    // MARK: Resposta
    private func composer(_ q: Question) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if !q.options.isEmpty {
                FlowLayout(spacing: 8) {
                    ForEach(q.options, id: \.self) { option in
                        Chip(title: option, selected: selected.contains(option)) {
                            if !q.multi { answer([option]); return }
                            if let i = selected.firstIndex(of: option) { selected.remove(at: i) } else { selected.append(option) }
                        }
                    }
                }
            }
            if q.placeholder != nil || q.multi {
                HStack(spacing: 10) {
                    if let p = q.placeholder {
                        TextField(p, text: $input, axis: .vertical).lineLimit(1...4).padding(12)
                            .background(.white, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                    } else { Spacer() }
                    Button { answer(selected + (input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? [] : [input])) } label: {
                        Image(systemName: "arrow.up").font(.headline).foregroundStyle(.white).frame(width: 42, height: 42).background(accent, in: Circle())
                    }.disabled(selected.isEmpty && input.trimmingCharacters(in: .whitespaces).isEmpty)
                    .accessibilityIdentifier("send").accessibilityLabel("Enviar")
                }
            }
            if q.skippable { Button("Pular") { answer([]) }.font(.subheadline).foregroundStyle(muted).accessibilityIdentifier("skip") }
        }.padding(.top, 6)
    }

    private func answer(_ values: [String]) {
        guard let q = current else { return }
        replies[q.key] = values
        lines.append(Line(bot: false, text: values.isEmpty ? "Pular" : values.joined(separator: ", ")))
        selected = []; input = ""
        advance()
    }

    private func advance() {
        var next = index + 1
        while next < Self.questions.count, !Self.questions[next].when(replies) { next += 1 }
        index = next
        typing = true
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(lines.isEmpty ? 300 : 650))
            typing = false
            if let q = current { lines.append(Line(bot: true, text: q.text)) } else { await build() }
        }
    }

    // MARK: Montagem
    private var transcript: String {
        Self.questions.compactMap { q in replies[q.key].map { "\(q.text)\nResposta: \($0.isEmpty ? "(pulou)" : $0.joined(separator: "; "))" } }.joined(separator: "\n\n")
    }
    private struct Built: Decodable {
        var activities: [PlanBlock]?
        var goals: [AreaGoal]?
        var habits: [HabitChoice]?
    }
    static let prompt = """
    Você monta a rotina semanal de uma pessoa num app (português do Brasil) a partir de uma conversa.
    Já existe na rotina (não repita): %@
    Regras: use só o que a pessoa disse. Quando ela não disse horário, use um horário típico e curto. Não invente compromissos.
    "Negócio próprio ou projeto" conta como trabalho. "Estudo por conta" é estudo em casa (código, vídeos, cursos).
    Responda só com JSON:
    {"activities":[{"title":"curto","start":minutos desde 00:00,"duration":minutos,"days":[1 = domingo … 7 = sábado]}],
     "goals":[{"area":0 a 5,"text":"meta curta e objetiva","current":5,"target":8}],
     "habits":[{"name":"curto","symbol":"SF Symbol","unit":"vez|min|páginas|copos|porções","goal":número por dia,"area":0 a 5,"days":[1,...,7],"limit":false}]}
    Áreas: 0 Felicidade, 1 Saúde, 2 Propósito/carreira/estudo, 3 Disciplina, 4 Relacionamentos, 5 Financeiro. Café é hábito com "limit": true.
    Hábitos são coisas DIÁRIAS e pequenas. Coisas que não são de todo dia (investir, cortar cabelo, pagar contas, faxina)
    entram como atividade no dia da semana certo, ou com "days" só nesses dias — nunca como hábito diário.
    No máximo 10 atividades e 8 hábitos. Títulos curtos, sem frases motivacionais.
    """

    @MainActor private func build() async {
        building = true
        defer { building = false }
        var result = local()
        if aiEnabled, let raw = try? await Gemini.generate(model: model, system: String(format: Self.prompt, context), turns: [.init(role: "user", text: transcript)]),
           let ai = try? JSONDecoder().decode(Built.self, from: Gemini.cleanJSON(raw)) {
            let valid = (ai.activities ?? []).filter { (0..<1440).contains($0.start) && (5...720).contains($0.duration) && !$0.title.isEmpty }
            if !valid.isEmpty { result.blocks = Array(valid.prefix(10)) }
            for g in ai.goals ?? [] where (0..<6).contains(g.area) && !g.text.isEmpty { result.goals[g.area] = g.text }
            let extra = (ai.habits ?? []).filter { h in !result.habits.contains { $0.name.caseInsensitiveCompare(h.name) == .orderedSame } }
            result.habits += extra.prefix(8)
        }
        blocks = result.blocks
        for (area, text) in result.goals where goals.indices.contains(area) { goals[area].text = text }
        for h in result.habits where !habits.contains(where: { $0.name.caseInsensitiveCompare(h.name) == .orderedSame }) { habits.append(h) }
        lines.append(Line(bot: true, text: "Pronto! Montei assim. Dá uma revisada: toca numa atividade para ajustar ou no × para tirar."))
        lines.append(Line(bot: true, text: "Qualquer coisa você personaliza depois na Agenda e em Meus hábitos."))
        done = true
    }

    /// Sem IA: as opções marcadas viram atividades e hábitos padrão; textos viram metas.
    private func local() -> (blocks: [PlanBlock], goals: [Int: String], habits: [HabitChoice]) {
        let weekdays = Array(2...6)
        var b: [PlanBlock] = []
        let work: [String: PlanBlock] = ["CLT / emprego fixo": PlanBlock(title: "Trabalho", start: 540, duration: 540, days: weekdays),
                                         "Negócio próprio ou projeto": PlanBlock(title: "Projeto / negócio", start: 540, duration: 240, days: weekdays),
                                         "Freelancer / autônomo": PlanBlock(title: "Freelas", start: 840, duration: 180, days: weekdays),
                                         "Estágio": PlanBlock(title: "Estágio", start: 780, duration: 360, days: weekdays)]
        let study: [String: PlanBlock] = ["Escola / ensino médio": PlanBlock(title: "Escola", start: 420, duration: 300, days: weekdays),
                                          "Faculdade": PlanBlock(title: "Faculdade", start: 1140, duration: 180, days: weekdays),
                                          "Curso técnico": PlanBlock(title: "Curso técnico", start: 1140, duration: 180, days: weekdays),
                                          "Estudo por conta (código, vídeos, cursos)": PlanBlock(title: "Estudo", start: 1260, duration: 60, days: Array(1...7)),
                                          "Idiomas": PlanBlock(title: "Idiomas", start: 1230, duration: 30, days: weekdays)]
        for r in replies["trabalho"] ?? [] { if let x = work[r] { b.append(x) } }
        for r in replies["estudo"] ?? [] { if let x = study[r] { b.append(x) } }
        let wish: [String: PlanBlock] = ["Correr": PlanBlock(title: "Corrida", start: 420, duration: 40, days: [3, 5, 7]),
                                         "Sair mais": PlanBlock(title: "Sair com amigos", start: 1200, duration: 180, days: [7]),
                                         "Cozinhar": PlanBlock(title: "Cozinhar", start: 690, duration: 60, days: [1]),
                                         "Praticar um esporte": PlanBlock(title: "Esporte", start: 1140, duration: 90, days: [4])]
        for r in replies["quer_fazer"] ?? [] { if let x = wish[r] { b.append(x) } }
        var h: [HabitChoice] = []
        let daily: [String: HabitChoice] = ["Água": HabitChoice(name: "Água", symbol: "drop.fill", unit: "copos", goal: 7, area: 1),
                                            "Café (limite)": HabitChoice(name: "Café", symbol: "cup.and.saucer.fill", unit: "porções", goal: 4, area: 1, limit: true),
                                            "Leitura": HabitChoice(name: "Leitura", symbol: "book.fill", unit: "páginas", goal: 10, area: 2),
                                            "Cuidados com a pele": HabitChoice(name: "Cuidados com a pele", symbol: "sparkles", unit: "vez", goal: 1, area: 1),
                                            "Planejar o dia": HabitChoice(name: "Planejar o dia", symbol: "list.bullet.clipboard.fill", unit: "vez", goal: 1, area: 3),
                                            "Registrar gastos": HabitChoice(name: "Registrar gastos", symbol: "wallet.pass.fill", unit: "vez", goal: 1, area: 5)]
        let wishHabits: [String: HabitChoice] = ["Ler": daily["Leitura"]!, "Meditar": HabitChoice(name: "Meditação", symbol: "brain.head.profile", unit: "min", goal: 10, area: 0),
                                                 "Estudar inglês": HabitChoice(name: "Inglês", symbol: "character.book.closed.fill", unit: "min", goal: 20, area: 2)]
        for r in (replies["habitos"] ?? []) { if let x = daily[r], !h.contains(where: { $0.name == x.name }) { h.append(x) } }
        for r in (replies["quer_fazer"] ?? []) { if let x = wishHabits[r], !h.contains(where: { $0.name == x.name }) { h.append(x) } }
        var g: [Int: String] = [:]
        func text(_ key: String) -> String { (replies[key] ?? []).joined(separator: ", ") }
        if !text("trabalho_meta").isEmpty { g[2] = text("trabalho_meta") }
        if !text("relacoes").isEmpty { g[4] = text("relacoes") }
        if !text("financas").isEmpty { g[5] = text("financas") }
        if !text("quer_fazer").isEmpty { g[0] = "Começar: " + text("quer_fazer") }
        return (b, g, h)
    }

    // MARK: Revisão
    private var review: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Sua semana").font(.headline).foregroundStyle(ink)
            if blocks.isEmpty { Text("Nenhuma atividade fixa além de sono, refeições e treino.").font(.subheadline).foregroundStyle(muted) }
            ForEach(blocks.sorted { $0.start < $1.start }) { b in
                HStack(spacing: 10) {
                    Text(String(format: "%02d:%02d", b.start / 60, b.start % 60)).font(.subheadline.monospacedDigit()).foregroundStyle(muted)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(b.title).font(.subheadline.weight(.semibold)).foregroundStyle(ink)
                        Text(Self.daysText(b.days) + " · \(b.duration) min").font(.caption).foregroundStyle(muted)
                    }
                    Spacer()
                    Button { blocks.removeAll { $0.id == b.id } } label: { Image(systemName: "xmark").font(.caption.weight(.bold)).foregroundStyle(muted).frame(width: 30, height: 30).background(Tone.gray.fill, in: Circle()) }
                        .accessibilityLabel("Remover \(b.title)")
                }.contentShape(Rectangle()).onTapGesture { editing = b }
            }
            if !habits.isEmpty {
                Text("Hábitos do dia").font(.headline).foregroundStyle(ink).padding(.top, 4)
                FlowLayout(spacing: 6) {
                    ForEach(habits) { h in
                        HStack(spacing: 6) {
                            Label(h.name, systemImage: h.symbol).font(.subheadline)
                            Button { habits.removeAll { $0.id == h.id } } label: { Image(systemName: "xmark").font(.caption2.weight(.bold)) }.accessibilityLabel("Remover \(h.name)")
                        }.padding(.horizontal, 12).padding(.vertical, 8).background(mint, in: Capsule()).foregroundStyle(accentInk)
                    }
                }
            }
        }.panel()
    }
    static func daysText(_ days: [Int]) -> String {
        let set = Set(days)
        if set == Set(1...7) { return "Todo dia" }
        if set == Set(2...6) { return "Seg a sex" }
        if set == [1, 7] { return "Fim de semana" }
        let names = ["dom", "seg", "ter", "qua", "qui", "sex", "sáb"]
        return days.sorted().map { names[$0 - 1] }.joined(separator: ", ")
    }
}

/// Ajuste rápido de uma atividade da conversa.
struct BlockEditor: View {
    @Environment(\.dismiss) var dismiss
    @State var block: PlanBlock
    var onSave: (PlanBlock) -> Void
    var onDelete: () -> Void
    var body: some View {
        NavigationStack {
            Form {
                TextField("Atividade", text: $block.title)
                TimeRow(title: "Início", minutes: $block.start)
                DurationRow(minutes: $block.duration)
                DaysRow(days: $block.days).listRowBackground(Color.clear)
                Button("Remover atividade", role: .destructive) { onDelete(); dismiss() }
            }
            .softBackground().navigationTitle("Ajustar").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Salvar") { onSave(block); dismiss() } }
            }
        }.presentationDetents([.medium])
    }
}
