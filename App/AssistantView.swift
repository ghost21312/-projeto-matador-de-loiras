import SwiftUI
import Speech
import AVFoundation

/// Ditado por voz (português), transcrito no próprio iPhone pelo reconhecimento de fala da Apple.
@MainActor final class Dictation: ObservableObject {
    @Published var text = ""
    @Published var recording = false
    @Published var problem: String?
    private let engine = AVAudioEngine()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "pt-BR"))

    func toggle(prefix: String) async {
        if recording { stop(); return }
        problem = nil
        let speech = await withCheckedContinuation { c in SFSpeechRecognizer.requestAuthorization { c.resume(returning: $0) } }
        guard speech == .authorized else { problem = "Permita o reconhecimento de fala nos Ajustes para ditar."; return }
        guard await AVAudioApplication.requestRecordPermission() else { problem = "Permita o microfone nos Ajustes para ditar."; return }
        guard let recognizer, recognizer.isAvailable else { problem = "Reconhecimento de fala indisponível agora."; return }
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.record, mode: .measurement, options: .duckOthers)
            try session.setActive(true, options: .notifyOthersOnDeactivation)
            let request = SFSpeechAudioBufferRecognitionRequest()
            request.shouldReportPartialResults = true
            request.addsPunctuation = true
            self.request = request
            let input = engine.inputNode
            input.removeTap(onBus: 0)
            input.installTap(onBus: 0, bufferSize: 1024, format: input.outputFormat(forBus: 0)) { buffer, _ in request.append(buffer) }
            engine.prepare()
            try engine.start()
            recording = true
            let base = prefix.isEmpty ? "" : prefix + " "
            task = recognizer.recognitionTask(with: request) { [weak self] result, error in
                Task { @MainActor in
                    guard let self else { return }
                    if let result { self.text = base + result.bestTranscription.formattedString }
                    if error != nil || result?.isFinal == true { self.stop() }
                }
            }
        } catch { problem = "Não foi possível usar o microfone."; stop() }
    }
    func stop() {
        guard recording || task != nil else { return }
        engine.stop(); engine.inputNode.removeTap(onBus: 0)
        request?.endAudio(); task?.cancel()
        request = nil; task = nil; recording = false
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}

struct ChatMessage: Identifiable, Equatable {
    var id = UUID()
    var mine: Bool
    var text: String
    var proposal: AssistantProposal?
    /// nil = aguardando; true = aplicada; false = recusada.
    var decided: Bool?
}

/// Chat do assistente: adiciona coisas na rotina e monta o treino personalizado, por texto ou voz.
struct AssistantView: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var updates: UpdateCenter
    @Environment(\.dismiss) var dismiss
    var start: String? = nil
    /// Manda a mensagem inicial sozinho (ex.: fim de uma atividade livre).
    var autoSend = false
    /// Conversa de check-in (a IA chamou a pessoa para saber como ela está).
    var checkIn = false
    /// Dentro da aba do leão (sem botão Fechar).
    var embedded = false
    @StateObject private var dictation = Dictation()
    @State private var messages: [ChatMessage] = [ChatMessage(mine: false, text: AssistantView.greeting())]
    @State private var input = ""
    @State private var thinking = false
    @State private var lastMissing: [String] = []
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        Color.clear.frame(height: 150)
                        ForEach(messages) { m in bubble(m).id(m.id) }
                        if messages.count == 1 && !checkIn { shortcuts }
                        if thinking { TypingDots().id("thinking") }
                    }.padding(16)
                }
                .scrollDismissesKeyboard(.interactively)
                .onChange(of: messages.count) { _, _ in withAnimation { proxy.scrollTo(messages.last?.id, anchor: .bottom) } }
                .onChange(of: thinking) { _, t in if t { withAnimation { proxy.scrollTo("thinking", anchor: .bottom) } } }
            }
            .background(Color.black.ignoresSafeArea())
            .overlay(alignment: .top) {
                // Cabeçalho com fundo próprio: as mensagens somem por baixo dele em vez de ficarem atrás do leão.
                LionHeader(thinking: thinking, listening: dictation.recording).padding(.top, 2).padding(.bottom, 26)
                    .frame(maxWidth: .infinity)
                    .background {
                        LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: 0.74), .init(color: .black.opacity(0), location: 1)],
                                       startPoint: .top, endPoint: .bottom)
                            .ignoresSafeArea(edges: .top).allowsHitTesting(false)
                    }
            }
            .safeAreaInset(edge: .bottom) { composer }
            .toolbar(.hidden, for: .navigationBar)
            .overlay(alignment: .topLeading) {
                if !embedded {
                    Button { dictation.stop(); dismiss() } label: {
                        Image(systemName: "xmark").font(.headline).foregroundStyle(.white).frame(width: 44, height: 44).background(.ultraThinMaterial, in: Circle())
                    }.padding(.leading, 16).padding(.top, 8).accessibilityLabel("Fechar")
                }
            }
            .environment(\.colorScheme, .dark)
            .onChange(of: dictation.text) { _, t in if dictation.recording { input = t } }
            .task {
                if Store.uiTesting, ProcessInfo.processInfo.arguments.contains("-mdl-demo-chat"), messages.count == 1 { messages += AssistantView.demo }
                if checkIn, messages.count == 1 {
                    let name = store.db.profile.name.split(separator: " ").first.map(String.init) ?? ""
                    messages = [ChatMessage(mine: false, text: AssistantView.checkInOpener(name: name))]
                    focused = true
                }
                if let start, messages.count == 1 { if autoSend { send(start) } else { input = start; focused = true } } }
        }
    }

    /// Abertura do check-in: varia sempre e, se alguém do grupo está na frente, dá aquela provocada.
    @MainActor static func checkInOpener(name: String) -> String {
        let hi = ["E aí\(name.isEmpty ? "" : ", " + name)! Tudo certo?", "Fala\(name.isEmpty ? "" : ", " + name)! Passando pra te ver.",
                  "Opa\(name.isEmpty ? "" : ", " + name)! Tem um minutinho?", "Salve\(name.isEmpty ? "" : ", " + name)! O Leo chegou 🦁"].randomElement()!
        var tease = ""
        let g = GroupService.shared
        let week = Set((0..<7).compactMap { Calendar.current.date(byAdding: .day, value: -$0, to: .now) }.map { Database.key($0, .current) })
        var points: [String: Int] = [:]
        for s in g.scores where week.contains(s.day) { points[s.user_id, default: 0] += s.points }
        if let me = g.me?.id, let mine = points[me], let top = points.filter({ $0.key != me }).max(by: { $0.value < $1.value }), top.value > mine,
           let rival = g.members.first(where: { $0.id == top.key })?.name.split(separator: " ").first {
            tease = [" Tô olhando aqui o ranking e o \(rival) tá \(top.value - mine) pontos na sua frente essa semana… se fosse eu, não deixava não 😏",
                     " Spoiler: o \(rival) tá te passando no ranking da semana (\(top.value) × \(mine)). Bora virar esse jogo?"].randomElement()!
        } else if let me = g.me?.id, let mine = points[me], points.count > 1, points.values.max() == mine {
            tease = [" Você tá liderando o grupo essa semana, hein! 👑 Não vai relaxar agora.", " Primeiro lugar no grupo essa semana 🔥 Bora manter?"].randomElement()!
        }
        let ask = [" Como você tá se sentindo hoje, de verdade?", " Como tá a rotina: tranquila, apertada ou sobrando tempo?",
                   " Me conta: tá conseguindo fazer tudo ou alguma coisa tá pesando?", " Como foi o dia? Deu pra seguir o plano?"].randomElement()!
        return hi + tease + ask
    }

    /// Boas-vindas genéricas (sem exemplos prontos), variando a cada vez.
    /// Conversa de exemplo, só para as capturas automáticas de tela.
    static let demo: [ChatMessage] = [
        ChatMessage(mine: true, text: "Almocei arroz, feijão, frango grelhado e salada"),
        ChatMessage(mine: false, text: "Anotei no almoço: umas 620 kcal e 42 g de proteína 💪 Ainda faltam 1.480 kcal pra sua meta de hoje."),
        ChatMessage(mine: true, text: "Quero começar a correr 3x por semana de manhã"),
        ChatMessage(mine: false, text: "Bora! Montei 3 corridas de 40 min às 6:30 e um hábito de água pra acompanhar. Confere aí:",
                    proposal: AssistantProposal(type: "routine", title: "Corrida de manhã",
                                                blocks: [AssistantBlock(title: "Corrida", start: 390, duration: 40, days: [2, 4, 6], emoji: "🏃")],
                                                habits: [HabitChoice(name: "Água", symbol: "drop.fill", unit: "copo", goal: 8)]))
    ]

    static func greeting() -> String {
        let name = (UserDefaults.standard.string(forKey: LionName.key)).flatMap { $0.isEmpty ? nil : $0 } ?? "Leo"
        return [
            "Oi! Sou o \(name) 🦁, seu assistente no Medellin. Cuido da sua rotina e dos seus horários, ajusto treino e dieta, registro o que você fez e tiro dúvidas sobre treino, corrida, alimentação e equipamentos. É só escrever ou falar.",
            "E aí! Aqui é o \(name) 🦁. Posso organizar seu dia, mudar o que precisar no app, acompanhar como você está indo e te dar dicas pra bater suas metas. Manda ver, por texto ou voz.",
            "Fala! \(name) na área 🦁. Tudo que você faz no app eu também consigo fazer por você: rotina, treino, dieta, corridas, metas e lembretes. E se bater alguma dúvida de saúde ou treino, pode perguntar.",
        ].randomElement()!
    }

    private var shortcuts: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Por onde começar").font(.caption.weight(.semibold)).foregroundStyle(muted)
            FlowLayout(spacing: 8) {
                ForEach(["Ajustar minha rotina", "Mexer no meu treino", "Ajustar minha dieta", "Registrar algo que fiz", "Como estou indo?"], id: \.self) { t in
                    Chip(title: t, selected: false) { send(t) }
                }
            }
        }
    }

    private func bubble(_ m: ChatMessage) -> some View {
        VStack(alignment: m.mine ? .trailing : .leading, spacing: 8) {
            if !m.text.isEmpty {
                Text(m.text).font(.body).foregroundStyle(.white)
                    .padding(.horizontal, 18).padding(.vertical, 12)
                    .background(m.mine ? Color(red: 0.22, green: 0.55, blue: 0.3) : Color(white: 0.14), in: RoundedRectangle(cornerRadius: 26, style: .continuous))
                    .frame(maxWidth: 330, alignment: m.mine ? .trailing : .leading)
            }
            if let p = m.proposal { ProposalCard(proposal: p, decided: m.decided) { ok in decide(m, ok) } modify: { input = "Quero mudar: "; focused = true } }
        }.frame(maxWidth: .infinity, alignment: m.mine ? .trailing : .leading)
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }

    private var composer: some View {
        VStack(spacing: 6) {
            if let p = dictation.problem { Text(p).font(.caption).foregroundStyle(Tone.rose.ink) }
            HStack(alignment: .bottom, spacing: 10) {
                TextField(dictation.recording ? "Ouvindo…" : "Mensagem para \(LionName.current)", text: $input, axis: .vertical).lineLimit(1...6).focused($focused)
                    .foregroundStyle(.white).padding(.vertical, 4)
                let empty = input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                if empty || dictation.recording {
                    Button { Task { await dictation.toggle(prefix: input) } } label: {
                        Image(systemName: dictation.recording ? "stop.fill" : "mic").font(.title3).foregroundStyle(dictation.recording ? .red : .white)
                            .frame(width: 34, height: 34).symbolEffect(.pulse, isActive: dictation.recording)
                    }.accessibilityLabel(dictation.recording ? "Parar ditado" : "Falar")
                } else {
                    Button { dictation.stop(); send(input) } label: {
                        Image(systemName: "arrow.up").font(.headline.bold()).foregroundStyle(.black).frame(width: 34, height: 34).background(.white, in: Circle())
                    }.disabled(thinking).accessibilityLabel("Enviar")
                }
            }
            .padding(.leading, 20).padding(.trailing, 8).padding(.vertical, 8)
            .background(Color(white: 0.11), in: RoundedRectangle(cornerRadius: 28, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 28, style: .continuous).strokeBorder(.white.opacity(0.08)))
        }.padding(.horizontal, 12).padding(.vertical, 8).background(Color.black.opacity(0.94))
    }

    private func send(_ raw: String) {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !thinking else { return }
        input = ""
        withAnimation(.spring(duration: 0.35)) { messages.append(ChatMessage(mine: true, text: text)) }
        guard Gemini.available else {
            messages.append(ChatMessage(mine: false, text: "A IA não está disponível agora. Entre num grupo (aba Grupo) ou coloque sua chave em Configurações → Inteligência artificial."))
            return
        }
        Gemini.consent = true
        thinking = true
        let db = store.db
        let context = Assistant.context(slots: db.slots.filter { $0.onlyDate == nil }.map { ($0.title, $0.start, $0.duration, $0.days) },
                                        habits: db.habits.filter(\.enabled).map(\.name),
                                        routines: (db.training?.routines ?? []).map(\.name), name: db.profile.name,
                                        extra: AssistantEdits.context(db) + "\n" + AssistantHistory.history(db))
        var turns: [Gemini.Turn] = [.init(role: "user", text: "Contexto do app:\n" + context)]
        for m in (checkIn ? messages[...] : messages.dropFirst()) {
            var t = m.text
            if let p = m.proposal, let data = try? JSONEncoder().encode(p), let json = String(data: data, encoding: .utf8) {
                t += "\n(anotação do app, não repetir no reply — card mostrado com: \(json))" + (m.decided == true ? " [a pessoa confirmou]" : m.decided == false ? " [a pessoa recusou]" : "")
            }
            turns.append(.init(role: m.mine ? "user" : "model", text: t))
        }
        let wantsOutdoor = OutdoorConditions.relevant(text)
        let baseTurns = turns
        Task {
            defer { thinking = false }
            var turns = baseTurns
            if wantsOutdoor, let c = await OutdoorConditions.current() { turns[0].text += "\nCondições agora perto da pessoa:\n" + c }
            if let a = FreeActivityCenter.shared.current { turns[0].text += "\nAtividade livre em andamento: \(a.title) desde \(a.start.formatted(date: .omitted, time: .shortened))" }
            do {
                let raw = try await Gemini.generate(model: updates.config.aiModel, system: Assistant.system + (checkIn ? "\n" + Assistant.checkIn : ""), turns: turns)
                let system = Assistant.system + (checkIn ? "\n" + Assistant.checkIn : "")
                var reply = Assistant.rescue((try? JSONDecoder().decode(AssistantReply.self, from: Gemini.cleanJSON(raw))) ?? AssistantReply(reply: raw, proposal: nil))
                // Disse que colocou mas não mandou a mudança: pede de novo, uma vez, já com a proposal.
                if reply.proposal == nil, Assistant.claimsChange(reply.reply) {
                    var retry = turns
                    retry.append(.init(role: "model", text: raw))
                    retry.append(.init(role: "user", text: "Você disse que mudou a rotina, mas não mandou a proposal. Repita a resposta com o JSON completo, incluindo \"proposal\" (hábito sem horário/N vezes por semana vai em habits com perWeek)."))
                    if let raw2 = try? await Gemini.generate(model: updates.config.aiModel, system: system, turns: retry),
                       let r2 = try? JSONDecoder().decode(AssistantReply.self, from: Gemini.cleanJSON(raw2)), Assistant.rescue(r2).proposal != nil { reply = Assistant.rescue(r2) }
                }
                withAnimation(.spring(duration: 0.4)) { messages.append(ChatMessage(mine: false, text: reply.reply, proposal: reply.proposal)) }
                if let feeling = reply.feeling {
                    store.save { $0.checkins = Array((($0.checkins ?? []) + [feeling.record()]).suffix(120)) }
                    store.replan(immediately: false)
                }
            } catch {
                // Erro técnico vira fala do Leo (sem "preencha os campos" nem código de erro no chat).
                let busy = "Eita, tô recebendo muita mensagem agora 😅 Me manda de novo daqui a uns segundos?"
                let text: String
                if let f = error as? Gemini.Failure {
                    switch f {
                    case .noKey: text = f.localizedDescription
                    case .rejected(let code) where code == 401: text = f.localizedDescription
                    default: text = busy
                    }
                } else { text = (error as? URLError) != nil ? "Parece que a internet caiu. Tenta de novo quando voltar." : busy }
                messages.append(ChatMessage(mine: false, text: text))
            }
        }
    }

    private func decide(_ m: ChatMessage, _ ok: Bool) {
        guard let i = messages.firstIndex(where: { $0.id == m.id }), let p = m.proposal else { return }
        lastMissing = []
        if ok { apply(p) }
        withAnimation(.spring(duration: 0.35)) {
            messages[i].decided = ok
            messages.append(ChatMessage(mine: false, text: doneText(p, ok)))
        }
    }

    private func doneText(_ p: AssistantProposal, _ ok: Bool) -> String {
        guard ok else { return "Beleza, descartei. Quer ajustar alguma coisa?" }
        if !lastMissing.isEmpty { return "Fiz o resto, mas não achei: \(lastMissing.joined(separator: ", ")). Me diz o nome exato como aparece no app." }
        if p.type == "edit" {
            // Mostra o horário que ficou de verdade na agenda (para pegar na hora se algo não bateu).
            let clock = { (m: Int) in String(format: "%02d:%02d", m / 60, m % 60) }
            let lines = (p.ops ?? []).compactMap { o -> String? in
                guard let target = o.target, o.op == "edit_block" || o.op == "move_once", o.start != nil else { return nil }
                let name = o.title ?? target
                guard let slot = store.db.slots.filter({ AssistantEdits.same($0.title, name) && !Slot.isCommute($0.title) })
                    .min(by: { abs($0.start - (o.start ?? 0)) < abs($1.start - (o.start ?? 0)) }) else { return nil }
                return slot.start == o.start ? "\(slot.title) às \(clock(slot.start)) ✅" : "\(slot.title) ficou às \(clock(slot.start)) (pedido: \(clock(o.start ?? 0))) — me avisa que eu ajusto"
            }
            return "Pronto, já mudei." + (lines.isEmpty ? " Confere em Hoje, na Agenda ou no Treino." : "\n" + lines.joined(separator: "\n"))
        }
        if p.type == "start" { return "Valendo! Tô contando o tempo. Quando sair, toca em Encerrar no card do Hoje que eu registro." }
        if p.type == "remove" { return "Pronto, tirei da sua rotina, da Agenda e de Hoje." }
        if p.extra != nil { return "Registrado! Os pontos extras já contam hoje e as áreas da vida foram atualizadas." }
        if p.type == "workout" { return "Pronto! O treino já está na aba Treino." }
        return "Pronto! Já está na sua Agenda e em Hoje."
    }

    /// Convite de corrida/academia para amigos pelo nome (do grupo ou seguidos).
    private func invite(_ o: AssistantOp) {
        let pool = SocialStore.shared.friends + GroupService.shared.members
        let ids = Array(Set((o.people ?? []).compactMap { name in pool.first { AssistantEdits.same($0.name, name) || AssistantEdits.same($0.handle ?? "", name) }?.id }))
        let cal = Calendar.current
        let day = AssistantEdits.dateFrom(o.date) ?? .now
        let minutes = o.start ?? (cal.component(.hour, from: .now) * 60 + 60)
        guard !ids.isEmpty, let when = cal.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: day) else {
            messages.append(ChatMessage(mine: false, text: "Não achei \((o.people ?? []).joined(separator: ", ")) entre seus amigos. Confere o nome como aparece no Grupo?"))
            return
        }
        let kind = FoodSearch.normalize(o.text ?? "").contains("acad") || FoodSearch.normalize(o.text ?? "").contains("gym") ? "gym" : "run"
        Task {
            do {
                try await SocialStore.shared.invite(ids, at: when, place: o.place ?? "A combinar", coordinate: nil, kind: kind, detail: o.title ?? "", message: o.summary ?? "")
                messages.append(ChatMessage(mine: false, text: "Convite enviado ✅ Te aviso quando responderem."))
            } catch {
                messages.append(ChatMessage(mine: false, text: "Não consegui enviar o convite: \(error.localizedDescription)"))
            }
        }
    }

    private func apply(_ p: AssistantProposal) {
        if p.type == "start" {
            let title = p.title ?? "Atividade"
            Task { await FreeActivityCenter.shared.start(title: title, emoji: p.emoji) }
            return
        }
        lastMissing = ProposalApplier.apply(p, store: store, asked: messages.last(where: \.mine)?.text ?? "")
        if p.type == "remove" || p.type == "edit" {
            for o in p.ops ?? [] {
                if o.op == "invite" { invite(o) }
                if o.op == "open", let route = o.text {
                    Task { try? await Task.sleep(for: .milliseconds(900)); dictation.stop(); if !embedded { dismiss() }; AppRouter.shared.open(route) }
                }
            }
        }
    }
}

/// Aplica uma proposta do Leo nos dados (sem interface). Usado pelo chat e pelos ajustes enviados para a conta.
enum ProposalApplier {
    /// Devolve os nomes que não encontrou. `asked`: a frase da pessoa (para "só hoje"/"amanhã").
    @MainActor @discardableResult static func apply(_ p: AssistantProposal, store: Store, asked: String = "") -> [String] {
        if let e = p.extra {
            let cal = Calendar.current
            let date = e.start.flatMap { cal.date(bySettingHour: $0 / 60, minute: $0 % 60, second: 0, of: .now) }.map { min($0, .now) } ?? Date.now.addingTimeInterval(-Double(max(0, e.minutes)) * 60)
            let item = ExtraActivity(date: date, title: e.title, emoji: e.emoji, minutes: e.minutes, intensity: e.intensity, kcal: e.kcal, points: e.points, effects: e.effects, why: e.why, sources: e.sources)
            store.save { $0.extras = ($0.extras ?? []) + [item] }
            return []
        }
        if p.type == "remove" || p.type == "edit" {
            var missing: [String] = []
            store.save { db in
                PersonalMigration.remove(p.remove ?? [], from: &db)
                missing = AssistantEdits.apply(p.ops ?? [], to: &db)
            }
            return missing
        }
        if p.type == "workout" {
            let routines = Assistant.routines(p, db: ExerciseDB.all)
            guard !routines.isEmpty else { return [] }
            store.save { db in var t = db.training ?? TrainingData(); t.routines = routines; t.split = p.title ?? "Treino personalizado"; db.training = t }
            return []
        }
        // A IA mandou "novo horário" para algo que já existe (ex.: academia, jantar)? Vira mudança no que existe,
        // ou mudança só no dia se a pessoa falou "hoje"/"amanhã" — nunca um segundo item igual.
        var p = p
        let snapshot = store.db
        var converted: [AssistantOp] = []
        var allMissing: [String] = []
        p.blocks = p.blocks?.filter { b in
            guard let name = AssistantEdits.existing(b.title, in: snapshot) else { return true }
            let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd"
            if let day = b.date.flatMap({ _ in b.oneOffDate }) ?? AssistantEdits.singleDay(in: asked) {
                converted.append(AssistantOp(op: "move_once", target: name, start: b.start, duration: b.duration, date: f.string(from: day), alarm: b.alarm))
            } else {
                converted.append(AssistantOp(op: "edit_block", target: name, start: b.start, duration: b.duration, alarm: b.alarm))
            }
            return false
        }
        if !converted.isEmpty {
            var missing: [String] = []
            store.save { db in missing = AssistantEdits.apply(converted, to: &db) }
            allMissing += missing
            if (p.blocks ?? []).isEmpty && (p.habits ?? []).isEmpty { return allMissing }
        }
        let alarms = Set((p.blocks ?? []).filter { $0.alarm == true }.map { FoodSearch.normalize($0.title) })
        // Compromissos de um dia só entram direto na agenda daquele dia (não viram rotina).
        let oneOff = (p.blocks ?? []).compactMap { b -> Slot? in
            guard let day = b.oneOffDate else { return nil }
            return Slot(title: b.title, start: b.start, duration: max(5, b.duration), days: [Calendar.current.component(.weekday, from: day)], remind: true, onlyDate: day, alarm: b.alarm)
        }
        p.blocks = p.blocks?.filter { $0.oneOffDate == nil }
        store.save { db in
            db.slots.append(contentsOf: oneOff)
            if let plan = db.lifePlan {
                PersonalMigration.rebuild(&db, answers: Assistant.apply(p, to: plan), alarms: alarms)
                // Pediu de novo = quer ver de novo: religa o que estava desligado e garante que existe.
                let wanted = Set(((p.habits ?? []).map(\.name) + (p.blocks ?? []).map(\.title)).map(FoodSearch.normalize))
                for i in db.habits.indices where wanted.contains(FoodSearch.normalize(db.habits[i].name)) {
                    db.habits[i].enabled = true
                    if let h = p.habits?.first(where: { FoodSearch.normalize($0.name) == FoodSearch.normalize(db.habits[i].name) }) {
                        // Meta com quantidade (ex.: 10 sites às 13:20): o block cria o hábito com 1; vale a quantidade pedida.
                        db.habits[i].perWeek = h.perWeek
                        if h.goal > 0 { db.habits[i].goal = h.goal }
                        if !h.unit.isEmpty { db.habits[i].unit = h.unit }
                    }
                }
                for h in p.habits ?? [] where !db.habits.contains(where: { FoodSearch.normalize($0.name) == FoodSearch.normalize(h.name) }) {
                    db.apply(Habit(name: h.name, symbol: h.symbol, unit: h.unit, goal: h.goal, area: h.area, weekdays: h.days, limit: h.limit, perWeek: h.perWeek))
                }
                PersonalMigration.refreshToday(&db)
            } else {
                for b in p.blocks ?? [] where b.oneOffDate == nil {
                    db.slots.append(Slot(title: b.title, start: b.start, duration: b.duration, days: b.days, remind: true, alarm: b.alarm))
                    db.apply(Habit(name: b.title, symbol: PlanBuilder.activitySymbol(b.title), unit: "feito", goal: 1, area: PlanBuilder.activityArea(b.title), weekdays: b.days))
                }
                for h in p.habits ?? [] {
                    db.apply(Habit(name: h.name, symbol: h.symbol, unit: h.unit, goal: h.goal, area: h.area, weekdays: h.days, limit: h.limit, perWeek: h.perWeek))
                }
            }
        }
        #if canImport(AlarmKit)
        if #available(iOS 26.0, *), !alarms.isEmpty { let db = store.db; Task { try? await WakeAlarm.sync(db) } }
        #endif
        return allMissing
    }
}


/// Card da proposta: o que vai entrar, com Confirmar / Modificar / Recusar.
struct ProposalCard: View {
    var proposal: AssistantProposal
    var decided: Bool?
    var decide: (Bool) -> Void
    var modify: () -> Void
    static let dayNames = ["dom", "seg", "ter", "qua", "qui", "sex", "sáb"]
    static func days(_ d: [Int]) -> String {
        let s = Set(d)
        if s.count == 7 { return "todo dia" }
        if s == Set(2...6) { return "seg a sex" }
        if s == Set([1, 7]) { return "fim de semana" }
        return d.sorted().map { dayNames[$0 - 1] }.joined(separator: ", ")
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                IconBadge(symbol: proposal.type == "start" ? "play.fill" : proposal.type == "edit" ? "pencil" : proposal.type == "remove" ? "trash.fill" : proposal.extra != nil ? "star.fill" : proposal.type == "workout" ? "dumbbell.fill" : "calendar.badge.plus", tone: proposal.type == "remove" ? .rose : proposal.type == "workout" ? .green : .lilac, size: 34)
                Text(proposal.type == "start" ? "Começar agora: \(proposal.emoji ?? "") \(proposal.title ?? "")" : proposal.type == "edit" ? (proposal.title ?? "Mudanças") : proposal.type == "remove" ? "Tirar da rotina" : proposal.extra != nil ? "Atividade extra" : proposal.title ?? (proposal.type == "workout" ? "Treino personalizado" : "Novo na rotina")).font(.headline).foregroundStyle(ink)
            }
            ForEach(proposal.remove ?? [], id: \.self) { name in
                Label(name, systemImage: "minus.circle.fill").font(.subheadline.weight(.semibold)).foregroundStyle(Tone.rose.ink)
            }
            ForEach(Array((proposal.ops ?? []).enumerated()), id: \.offset) { _, o in
                Label(o.summary ?? ([o.target, o.title].compactMap { $0 }.joined(separator: " → ")), systemImage: o.op.hasSuffix("remove") ? "minus.circle.fill" : o.op.hasSuffix("add") ? "plus.circle.fill" : "pencil.circle.fill")
                    .font(.subheadline.weight(.semibold)).foregroundStyle(o.op.hasSuffix("remove") ? Tone.rose.ink : ink)
            }
            if let e = proposal.extra {
                HStack(spacing: 10) {
                    Text(e.emoji ?? "⭐️").font(.largeTitle)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(e.title).font(.subheadline.weight(.semibold)).foregroundStyle(ink)
                        Text(["\(e.minutes) min", e.intensity, e.kcal.map { "≈ \($0) kcal" }].compactMap { $0 }.joined(separator: " · ")).font(.caption).foregroundStyle(muted)
                    }
                    Spacer()
                    Text("+\(e.points) pts").font(.headline).foregroundStyle(accentInk).padding(.horizontal, 10).padding(.vertical, 5).background(mint, in: Capsule())
                }
                EffectChips(effects: e.effects)
                if let why = e.why { Text(why).font(.caption).foregroundStyle(muted) }
                SourcesLine(keys: e.sources ?? [])
            }
            ForEach(Array((proposal.blocks ?? []).enumerated()), id: \.offset) { _, b in
                HStack(spacing: 10) {
                    Text(b.emoji ?? "📌").font(.title2)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(b.title).font(.subheadline.weight(.semibold)).foregroundStyle(ink)
                        Text("\(Self.days(b.days)) às \(String(format: "%02d:%02d", b.start / 60, b.start % 60)) · \(b.duration) min" + (b.alarm == true ? " · ⏰ alarme" : ""))
                            .font(.caption).foregroundStyle(muted)
                    }
                }
            }
            ForEach(Array((proposal.habits ?? []).enumerated()), id: \.offset) { _, h in
                Label("\(h.name): \(h.goal) \(h.unit) · \(Self.days(h.days))", systemImage: h.symbol.isEmpty ? "checkmark.circle" : h.symbol)
                    .font(.subheadline).foregroundStyle(ink)
            }
            ForEach(Array((proposal.routines ?? []).enumerated()), id: \.offset) { _, r in
                VStack(alignment: .leading, spacing: 6) {
                    Text(r.name + (r.detail.map { " · \($0)" } ?? "")).font(.subheadline.weight(.bold)).foregroundStyle(ink)
                    ForEach(Array(r.exercises.enumerated()), id: \.offset) { i, e in
                        if let g = e.group, i == 0 || r.exercises[i - 1].group != g {
                            Text(g.uppercased()).font(.caption2.weight(.heavy)).tracking(0.6).foregroundStyle(muted).padding(.top, 2)
                        }
                        HStack {
                            Text(e.name).font(.caption).foregroundStyle(ink)
                            Spacer()
                            Text("\(e.sets)×\(e.reps)" + (e.weight.map { " · \(ActiveWorkout.kg($0)) kg" } ?? "")).font(.caption.monospacedDigit()).foregroundStyle(muted)
                        }
                    }
                }.padding(10).background(paper, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            if proposal.type == "workout" { Text("Confirmar troca os treinos atuais da aba Treino por este.").font(.caption2).foregroundStyle(muted) }
            switch decided {
            case .some(true): Label("Aplicado", systemImage: "checkmark.circle.fill").font(.subheadline.weight(.semibold)).foregroundStyle(accentInk)
            case .some(false): Label("Recusado", systemImage: "xmark.circle").font(.subheadline).foregroundStyle(muted)
            case .none:
                HStack(spacing: 8) {
                    Button("Confirmar") { decide(true) }.buttonStyle(SoftButtonStyle())
                    Button("Modificar") { modify() }.buttonStyle(SoftButtonStyle(prominent: false))
                }
                Button("Recusar", role: .destructive) { decide(false) }.font(.subheadline).frame(maxWidth: .infinity)
            }
        }
        .padding(16).frame(maxWidth: 340, alignment: .leading)
        .background(.white, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(Color(red: 0.62, green: 0.35, blue: 1).opacity(0.35), lineWidth: 1.2))
        .shadow(color: Color(red: 0.62, green: 0.35, blue: 1).opacity(0.12), radius: 12, y: 4)
    }
}

/// Botão bem visível para abrir o assistente.
struct AssistantButton: View {
    var title = "Adicionar à rotina ou montar treino"
    var start: String? = nil
    @State private var open = false
    var body: some View {
        Button { open = true } label: {
            HStack(spacing: 12) {
                Image(systemName: "sparkles").font(.headline).foregroundStyle(.white).frame(width: 40, height: 40)
                    .background(LinearGradient(colors: [Color(red: 0.62, green: 0.35, blue: 1), accent], startPoint: .topLeading, endPoint: .bottomTrailing), in: Circle())
                VStack(alignment: .leading, spacing: 2) {
                    Text(LionName.current).font(.headline).foregroundStyle(ink)
                    Text(title).font(.caption).foregroundStyle(muted)
                }
                Spacer()
                Image(systemName: "mic.fill").foregroundStyle(accentInk)
            }.panel()
        }.buttonStyle(PressScale())
        .fullScreenCover(isPresented: $open) { AssistantView(start: start) }
    }
}
