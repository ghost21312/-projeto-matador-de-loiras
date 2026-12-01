import SwiftUI

struct OnboardingChatResult {
    var answers: LifePlanAnswers
    var name: String?
    var objective: String?
}

private struct ChatLine: Identifiable { let id = UUID(); var fromAI: Bool; var text: String }

/// Resposta estruturada que pedimos ao Gemini a cada mensagem.
private struct ChatReply: Decodable {
    var message: String
    var options: [String]?
    var done: Bool?
    var plan: LifePlanAnswers?
    var name: String?
    var objective: String?
}

/// Onboarding conversado: a IA pergunta, a pessoa responde (texto ou opções rápidas),
/// e no fim a IA devolve o plano em JSON, que é validado e revisado antes de salvar.
struct OnboardingChat: View {
    @EnvironmentObject var updates: UpdateCenter
    var completion: (OnboardingChatResult?) -> Void
    @State private var turns: [Gemini.Turn] = []
    @State private var visible: [ChatLine] = []
    @State private var options: [String] = []
    @State private var input = ""
    @State private var busy = false
    @State private var issue = ""
    @State private var result: OnboardingChatResult?
    @State private var key = ""
    @State private var hasKey = Gemini.available
    @State private var consent = Gemini.consent

    static let system = """
    Você entrevista uma pessoa para configurar um app pessoal de rotina, hábitos e metas (iPhone, português do Brasil).
    Estilo: direto, simpático, frases curtas. Sem frases motivacionais, sem coach, sem emojis em excesso. Uma pergunta por vez.
    Cubra, nesta ordem, sem repetir o que já foi respondido:
    1) nome; 2) objetivo físico (Ganhar massa muscular, Perder gordura, Recomposição corporal, Manter peso, Melhorar condicionamento);
    3) horário de acordar e de dormir, e se muda no fim de semana; 4) refeições e horários;
    5) atividades fixas: trabalho, estudo, faculdade, treino e outras — horário, duração e dias;
    6) o que quer alcançar em cada área: Felicidade, Saúde física e mental, Propósito, Caráter e disciplina, Relacionamentos, Financeiro — e uma nota de 0 a 10 de como está hoje e a meta;
    7) hábitos que quer acompanhar e a meta diária (ex.: água em copos, leitura em páginas, limite de café em porções).
    Não invente dados: se a pessoa não informou algo, pergunte ou deixe de fora. Não dê diagnósticos nem conselhos médicos.
    Responda SEMPRE apenas com JSON neste formato:
    {"message": "texto para a pessoa", "options": ["até 6 respostas curtas sugeridas"], "done": false}
    Quando tiver o suficiente (ou a pessoa pedir para terminar), responda com "done": true, uma mensagem curta de resumo e:
    "name": "nome", "objective": "um dos objetivos acima",
    "plan": {"wake": minutos desde 00:00, "sleep": minutos, "weekendWake": minutos ou null, "weekendSleep": minutos ou null,
     "meals": [{"title": "Almoço", "start": 720, "duration": 45, "days": [1,2,3,4,5,6,7]}],
     "activities": [{"title": "Trabalho", "start": 540, "duration": 480, "days": [2,3,4,5,6]}],
     "goals": [{"area": 0 a 5 na ordem das áreas acima, "text": "o que quer alcançar", "current": 0-10, "target": 0-10}],
     "habits": [{"name": "Leitura", "symbol": "nome de SF Symbol", "unit": "páginas", "goal": 10, "area": 0 a 5, "days": [1,...,7], "limit": false}],
     "notes": "resumo da rotina em 1 a 3 frases"}
    Dias: 1 = domingo, 2 = segunda … 7 = sábado. Café e tempo de tela são hábitos com "limit": true.
    """

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if !hasKey { keySetup }
                else if !consent { consentCard }
                else { conversation }
            }
            .background(paper.ignoresSafeArea())
            .navigationTitle("Configurar com IA").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarLeading) { Button("Sair") { completion(nil) } } }
        }
    }

    private var keySetup: some View {
        ScrollView { VStack(alignment: .leading, spacing: 16) {
            QuestionHeader(title: "Chave do Gemini", subtitle: "A conversa usa a API gratuita do Google. Crie a chave no Google AI Studio (Get API key), copie e cole aqui. Ela fica só no Keychain deste iPhone.")
            Link(destination: URL(string: "https://aistudio.google.com/apikey")!) { Label("Abrir Google AI Studio", systemImage: "arrow.up.right.square") }
                .buttonStyle(SoftButtonStyle(prominent: false))
            SecureField("Colar chave", text: $key).textInputAutocapitalization(.never).autocorrectionDisabled()
                .padding(14).background(.white, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            Button("Salvar chave") {
                if Credential.set(key.trimmingCharacters(in: .whitespacesAndNewlines), Gemini.keyAccount) { withAnimation { hasKey = true } }
                else { issue = "Não foi possível salvar a chave." }
            }.buttonStyle(SoftButtonStyle()).disabled(key.trimmingCharacters(in: .whitespaces).count < 20)
            if !issue.isEmpty { Text(issue).font(.caption).foregroundStyle(Tone.rose.ink) }
        }.padding(20) }
    }

    private var consentCard: some View {
        ScrollView { VStack(alignment: .leading, spacing: 16) {
            QuestionHeader(title: "Antes de começar", subtitle: nil)
            VStack(alignment: .leading, spacing: 10) {
                Label("O que você digitar nesta conversa vai para o Gemini (Google).", systemImage: "arrow.up.circle")
                Label(AIConsentText.body, systemImage: "eye")
                Label("Evite dados sensíveis, como saúde detalhada, documentos ou finanças exatas.", systemImage: "hand.raised")
                Label("Nada é salvo no app até você revisar o plano.", systemImage: "checkmark.shield")
            }.font(.subheadline).foregroundStyle(ink).panel()
            Button("Concordo, começar") { Gemini.consent = true; withAnimation { consent = true } }.buttonStyle(SoftButtonStyle())
        }.padding(20) }
    }

    private var conversation: some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 10) {
                        ForEach(visible) { row in bubble(row.text, fromAI: row.fromAI).id(row.id) }
                        if busy { HStack { ProgressView().padding(14).background(.white, in: Capsule()); Spacer() }.id("typing") }
                        if let result { ready(result).id("ready") }
                        if !issue.isEmpty {
                            VStack(spacing: 8) {
                                Text(issue).font(.subheadline).foregroundStyle(ink)
                                Button("Tentar de novo") { Task { await send(nil) } }.font(.subheadline.weight(.semibold))
                            }.panel(rose).id("issue")
                        }
                    }.padding(16)
                }
                .onChange(of: visible.count) { _, _ in if let id = visible.last?.id { withAnimation { proxy.scrollTo(id, anchor: .bottom) } } }
                .onChange(of: busy) { _, b in if b { withAnimation { proxy.scrollTo("typing", anchor: .bottom) } } }
            }
            if result == nil {
                if !options.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) { ForEach(options, id: \.self) { o in Chip(title: o, selected: false) { input = o; Task { await send(o) } } } }.padding(.horizontal, 16)
                    }.padding(.vertical, 6)
                }
                HStack(spacing: 10) {
                    TextField("Responder…", text: $input, axis: .vertical).lineLimit(1...4)
                        .padding(12).background(.white, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                    Button { Task { await send(input) } } label: {
                        Image(systemName: "arrow.up").font(.headline).foregroundStyle(.white).frame(width: 42, height: 42).background(accent, in: Circle())
                    }.disabled(busy || input.trimmingCharacters(in: .whitespaces).isEmpty).accessibilityLabel("Enviar")
                }.padding(.horizontal, 16).padding(.bottom, 10).padding(.top, 4)
            }
        }
        .task { if turns.isEmpty { await send(nil, opening: true) } }
    }

    private func bubble(_ text: String, fromAI: Bool) -> some View {
        HStack {
            if !fromAI { Spacer(minLength: 40) }
            Text(text).font(.body).foregroundStyle(fromAI ? ink : .white)
                .padding(.horizontal, 14).padding(.vertical, 10)
                .background(fromAI ? Color.white : accent, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                .shadow(color: .black.opacity(fromAI ? 0.04 : 0), radius: 6, y: 2)
            if fromAI { Spacer(minLength: 40) }
        }.transition(.move(edge: .bottom).combined(with: .opacity))
    }

    private func ready(_ r: OnboardingChatResult) -> some View {
        let plan = PlanBuilder.build(r.answers)
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) { IconBadge(symbol: "checkmark", tone: .green); Text("Plano pronto").font(.headline).foregroundStyle(ink) }
            Text("\(plan.slots.filter { $0.days.contains(2) }.count) atividades na segunda · \(plan.habits.count) hábitos").font(.subheadline).foregroundStyle(muted)
            Button("Revisar e continuar") { completion(r) }.buttonStyle(SoftButtonStyle())
        }.panel()
    }

    @MainActor private func send(_ text: String?, opening: Bool = false) async {
        guard !busy else { return }
        issue = ""
        if let text, !text.trimmingCharacters(in: .whitespaces).isEmpty {
            turns.append(.init(role: "user", text: text))
            withAnimation(.spring(duration: 0.3)) { visible.append(ChatLine(fromAI: false, text: text)) }
            input = ""; options = []
        } else if opening {
            turns.append(.init(role: "user", text: "Olá, quero configurar o app."))
        }
        guard turns.count < 60 else { issue = "Conversa longa demais. Toque em Sair e continue pelas perguntas."; return }
        busy = true; defer { busy = false }
        do {
            var reply = try await ask()
            if reply == nil {
                turns.append(.init(role: "user", text: "Responda somente com o JSON no formato combinado."))
                reply = try await ask()
            }
            guard let reply else { throw Gemini.Failure.invalid }
            turns.append(.init(role: "model", text: reply.raw))
            withAnimation(.spring(duration: 0.3)) {
                visible.append(ChatLine(fromAI: true, text: reply.value.message))
                options = Array((reply.value.options ?? []).prefix(6))
            }
            if reply.value.done == true, let plan = reply.value.plan {
                withAnimation(.spring(duration: 0.35)) { result = OnboardingChatResult(answers: plan, name: reply.value.name, objective: reply.value.objective) }
            }
        } catch {
            issue = error.localizedDescription
        }
    }
    @MainActor private func ask() async throws -> (raw: String, value: ChatReply)? {
        let text = try await Gemini.generate(model: updates.config.aiModel, system: Self.system, turns: turns)
        guard let value = try? JSONDecoder().decode(ChatReply.self, from: Gemini.cleanJSON(text)) else { return nil }
        return (text, value)
    }
}
