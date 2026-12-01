import SwiftUI

/// Onboarding conversacional: uma pergunta por tela, seções com transição e IA nas respostas abertas.
struct Onboarding: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var updates: UpdateCenter
    @Environment(\.accessibilityReduceMotion) var reduce
    @Environment(\.dismiss) var dismiss
    var redoing = false
    @StateObject private var permissions = PermissionCenter()

    enum Step: Hashable {
        case name, ai, body, movement, goal, energy, split, trainDays, sleep, meals, work, study, weekend, relations, finance, scores, habits, photos, permissions, plan
        case section(String, String)
    }
    static let steps: [Step] = [.name, .ai, .body, .movement, .goal, .energy, .section("Perfil e dieta configurados", "Agora vamos falar de treino."),
                                .split, .trainDays, .section("Treino configurado", "Agora a sua rotina."), .sleep, .meals,
                                .section("Rotina configurada", "Agora vamos falar de trabalho e estudo."), .work, .study,
                                .section("Trabalho e estudo anotados", "Agora o que te faz bem."), .weekend, .relations, .finance,
                                .section("Áreas da vida anotadas", "Só mais alguns ajustes."), .scores, .habits, .photos, .permissions, .plan]

    @State private var index = 0
    @State private var forward = true
    @State private var profile = Profile(age: "")
    @State private var sex: Sex?
    @State private var level: ActivityLevel?
    @State private var bodyGoal: BodyGoal?
    @State private var kcalAdjust = 0
    @State private var answers = Onboarding.starter
    @State private var sections: [String: [PlanBlock]] = [:]
    @State private var split: SplitTemplate?
    @State private var trainingLater = false
    @State private var training = PlanBlock(title: "Academia", start: 1080, duration: 75, days: [2, 4, 6])
    @State private var prefs = NotifyPrefs()
    @State private var photos: [String: String] = [:]
    @State private var aiKey = ""
    @State private var aiEnabled = Gemini.available && Gemini.consent
    @State private var finishing = false

    static var starter: LifePlanAnswers {
        var a = LifePlanAnswers()
        a.goals = (0..<6).map { AreaGoal(area: $0, text: "", current: 5, target: 8) }
        a.meals = [PlanBlock(title: "Café da manhã", start: 450, duration: 20, days: Array(1...7)), PlanBlock(title: "Almoço", start: 720, duration: 45, days: Array(1...7)),
                   PlanBlock(title: "Jantar", start: 1170, duration: 30, days: Array(1...7))]
        return a
    }
    var step: Step { Self.steps[index] }
    var firstName: String { profile.name.split(separator: " ").first.map(String.init) ?? "" }

    var body: some View {
        VStack(spacing: 0) {
            topBar
            ZStack {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) { page }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(20).padding(.bottom, 120)
                }
                .scrollDismissesKeyboard(.interactively)
                .id(index)
                .transition(.asymmetric(insertion: .move(edge: forward ? .trailing : .leading).combined(with: .opacity),
                                        removal: .move(edge: forward ? .leading : .trailing).combined(with: .opacity)))
            }.frame(maxWidth: .infinity, maxHeight: .infinity).clipped()
        }
        .background(LinearGradient(colors: [paper, Color(red: 0.95, green: 0.97, blue: 0.95)], startPoint: .top, endPoint: .bottom).ignoresSafeArea())
        .safeAreaInset(edge: .bottom) { footer }
        .task { await permissions.refresh() }
        .onAppear(perform: prefill)
    }

    // MARK: Navegação
    private var topBar: some View {
        HStack(spacing: 12) {
            if index > 0 {
                Button { go(-1) } label: {
                    Image(systemName: "chevron.left").font(.headline).foregroundStyle(ink).frame(width: 40, height: 40).background(.white, in: Circle()).shadow(color: .black.opacity(0.05), radius: 6, y: 2)
                }.accessibilityLabel("Voltar").transition(.scale.combined(with: .opacity))
            } else if redoing {
                Button("Cancelar") { dismiss() }.font(.subheadline)
            }
            ProgressView(value: Double(index), total: Double(Self.steps.count - 1)).tint(accent)
        }.padding(.horizontal, 20).padding(.top, 8).padding(.bottom, 4)
        .animation(reduce ? nil : .spring(duration: 0.4), value: index)
    }
    private func go(_ delta: Int) {
        forward = delta > 0
        var next = index + delta
        while (0..<Self.steps.count).contains(next), skip(Self.steps[next]) { next += delta > 0 ? 1 : -1 }
        withAnimation(reduce ? .easeInOut(duration: 0.2) : .spring(duration: 0.5, bounce: 0.15)) { index = max(0, min(next, Self.steps.count - 1)) }
    }
    private func skip(_ s: Step) -> Bool {
        switch s {
        case .trainDays: return split == nil && trainingLater
        case .energy: return energyPlan == nil
        default: return false
        }
    }
    private var canContinue: Bool {
        switch step {
        case .name: return !profile.name.trimmingCharacters(in: .whitespaces).isEmpty
        case .photos: return Store.uiTesting || Care.photoKinds.allSatisfy { photos[$0] != nil }
        default: return true
        }
    }
    private var laterAllowed: Bool {
        switch step { case .split, .work, .study, .weekend, .relations, .finance, .ai, .body, .movement, .goal: return true; default: return false }
    }
    private var buttonTitle: String {
        switch step {
        case .name: return "Confirmar"
        case .plan: return "Começar a usar"
        case .energy: return "Usar essa meta"
        case .section: return "Vamos lá"
        default: return "Continuar"
        }
    }
    private var footer: some View {
        VStack(spacing: 8) {
            if step == .photos && !canContinue { Text("Todas as fotos são obrigatórias para o acompanhamento.").font(.caption).foregroundStyle(muted) }
            Button(buttonTitle) { step == .plan ? finish() : go(1) }
                .buttonStyle(SoftButtonStyle()).disabled(!canContinue || finishing)
            if laterAllowed {
                Button(step == .split ? "Configurar treino depois" : "Configurar depois") {
                    if step == .split { split = nil; trainingLater = true }
                    go(1)
                }.font(.subheadline).foregroundStyle(muted).accessibilityIdentifier("later")
            }
        }.padding(.horizontal, 20).padding(.vertical, 10).background(paper.opacity(0.96))
        .animation(.spring(duration: 0.3), value: laterAllowed)
    }

    // MARK: Telas
    @ViewBuilder private var page: some View {
        switch step {
        case .name: nameStep
        case .ai: aiStep
        case .body: bodyStep
        case .movement: movementStep
        case .goal: goalStep
        case .energy: energyStep
        case .section(let done, let next): SectionDone(done: done, next: next)
        case .split: splitStep
        case .trainDays: trainDaysStep
        case .sleep: sleepStep
        case .meals: mealsStep
        case .work: OpenSection(topic: "trabalho", title: "Você trabalha?", prompt: "Conte onde trabalha, dias, horários e o que quer melhorar no trabalho.",
                                example: "Ex.: Trabalho na Vargas de segunda a sexta, das 9h às 18h. Quero entregar no prazo e organizar meu cronograma.",
                                area: 2, ideas: ["Render mais", "Entregar no prazo", "Organizar cronograma", "Crescer na carreira", "Abrir meu negócio"],
                                yesNo: true, fallback: PlanBlock(title: "Trabalho", start: 540, duration: 480, days: Array(2...6)),
                                blocks: binding("trabalho"), goal: $answers.goals[2].text, habits: $answers.habits, aiEnabled: aiEnabled, model: updates.config.aiModel)
        case .study: OpenSection(topic: "estudo e faculdade", title: "Você estuda?", prompt: "Conte o que estuda, quando e o que quer alcançar.",
                                 example: "Ex.: Faço faculdade à noite, das 19h às 22h, e quero estudar inglês 30 min por dia.",
                                 area: 2, ideas: ["Passar em prova", "Aprender inglês", "Terminar a faculdade", "Fazer um curso", "Ler mais"],
                                 yesNo: true, fallback: PlanBlock(title: "Estudo", start: 1140, duration: 120, days: Array(2...6)),
                                 blocks: binding("estudo"), goal: $answers.goals[2].text, habits: $answers.habits, aiEnabled: aiEnabled, model: updates.config.aiModel)
        case .weekend: OpenSection(topic: "fim de semana e lazer", title: "No fim de semana, o que você gosta de fazer?", prompt: "Toque nas opções ou escreva do seu jeito.",
                                   example: "Ex.: Sábado vou à praia de manhã e saio com os amigos à noite. Domingo almoço com a família.",
                                   area: 0, ideas: ["Sair com amigos", "Praia", "Família", "Jogos", "Esporte", "Descansar", "Igreja", "Cinema", "Viajar", "Cozinhar"],
                                   yesNo: false, fallback: nil, weekendChips: true,
                                   blocks: binding("lazer"), goal: $answers.goals[0].text, habits: $answers.habits, aiEnabled: aiEnabled, model: updates.config.aiModel)
        case .relations: OpenSection(topic: "relacionamentos, amizades, família e vida social", title: "E seus relacionamentos?", prompt: "Amizades, família, vida social. O que quer melhorar?",
                                     example: "Ex.: Quero conversar melhor com pessoas novas e ver meus amigos mais vezes.",
                                     area: 4, ideas: ["Conversar melhor", "Conhecer pessoas", "Mais tempo com a família", "Mais confiança", "Ver amigos mais vezes"],
                                     yesNo: false, fallback: nil, blocks: binding("relações"), goal: $answers.goals[4].text, habits: $answers.habits, aiEnabled: aiEnabled, model: updates.config.aiModel)
        case .finance: OpenSection(topic: "finanças pessoais e renda", title: "E a parte financeira?", prompt: "Como está e onde quer chegar?",
                                   example: "Ex.: Ganho pouco e gasto tudo. Quero juntar uma reserva e anotar meus gastos.",
                                   area: 5, ideas: ["Juntar reserva", "Aumentar a renda", "Controlar gastos", "Quitar dívidas", "Investir"],
                                   yesNo: false, fallback: nil, blocks: binding("finanças"), goal: $answers.goals[5].text, habits: $answers.habits, aiEnabled: aiEnabled, model: updates.config.aiModel)
        case .scores: scoresStep
        case .habits: habitsStep
        case .photos:
            QuestionHeader(title: "Fotos de acompanhamento", subtitle: "Rosto e corpo em quatro poses. Ficam só neste iPhone e o app pede novas a cada \(store.db.care.photoInterval ?? 15) dias para comparar sua evolução.")
            PhotoSetGrid(files: $photos)
        case .permissions:
            QuestionHeader(title: "Permissões do iPhone", subtitle: "Toque em Ativar e o iPhone pergunta. Notificações e alarme são o que te avisam na hora certa (e evitam perder pontos).")
            ForEach(Permission.available) { PermissionCard(permission: $0, center: permissions) }
            if let note = permissions.note { Text(note).font(.caption).foregroundStyle(muted) }
        case .plan: planStep
        }
    }

    private func binding(_ key: String) -> Binding<[PlanBlock]> { Binding(get: { sections[key] ?? [] }, set: { sections[key] = $0 }) }

    private var nameStep: some View {
        VStack(alignment: .leading, spacing: 22) {
            Spacer(minLength: 40)
            Image(systemName: "hand.wave.fill").font(.system(size: 44)).foregroundStyle(Tone.sand.ink).symbolEffect(.bounce, value: index)
            VStack(alignment: .leading, spacing: 8) {
                Text("Olá! É bom te ver aqui.").font(.system(.largeTitle, design: .rounded).bold()).foregroundStyle(ink)
                Text("Pra começarmos, qual é o seu nome?").font(.title3).foregroundStyle(muted)
            }
            TextField("Seu nome", text: $profile.name).font(.title2.weight(.semibold)).textContentType(.givenName).submitLabel(.done)
                .padding(18).background(.white, in: RoundedRectangle(cornerRadius: 20, style: .continuous)).shadow(color: .black.opacity(0.05), radius: 10, y: 4)
                .onSubmit { if canContinue { go(1) } }.accessibilityIdentifier("nome")
        }
    }

    private var aiStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            QuestionHeader(title: "Prazer, \(firstName)! Quer ajuda da IA?", subtitle: "Em algumas perguntas você escreve do seu jeito e a IA (Gemini, do Google) organiza na sua ficha. Sem IA, você preenche os campos na mão.")
            if aiEnabled {
                Label("IA ativada neste iPhone.", systemImage: "checkmark.seal.fill").foregroundStyle(accentInk).panel(mint)
            } else if Gemini.proxyEnabled || updates.config.aiProxy == true {
                VStack(alignment: .leading, spacing: 12) {
                    Label("A IA do grupo já está pronta. Não precisa de chave.", systemImage: "sparkles").font(.subheadline.weight(.semibold)).foregroundStyle(accentInk)
                    Text(AIConsentText.body).font(.caption).foregroundStyle(muted)
                    Button("Ativar IA") { Gemini.consent = true; withAnimation(.spring(duration: 0.4)) { aiEnabled = true } }.buttonStyle(SoftButtonStyle())
                }.panel()
            } else {
                VStack(alignment: .leading, spacing: 12) {
                    Text("1. Abra o Google AI Studio e toque em Get API key (é grátis).").font(.subheadline).foregroundStyle(ink)
                    Link(destination: URL(string: "https://aistudio.google.com/apikey")!) { Label("Abrir Google AI Studio", systemImage: "arrow.up.right.square") }.font(.subheadline.weight(.semibold))
                    Text("2. Copie a chave e cole aqui:").font(.subheadline).foregroundStyle(ink)
                    SecureField("Chave do Gemini", text: $aiKey).textInputAutocapitalization(.never).autocorrectionDisabled()
                        .padding(12).background(paper, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    Text(AIConsentText.body).font(.caption).foregroundStyle(muted)
                    Button("Ativar IA") {
                        if Credential.set(aiKey.trimmingCharacters(in: .whitespacesAndNewlines), Gemini.keyAccount) { Gemini.consent = true; withAnimation(.spring(duration: 0.4)) { aiEnabled = true } }
                    }.buttonStyle(SoftButtonStyle()).disabled(aiKey.trimmingCharacters(in: .whitespaces).count < 20)
                }.panel()
            }
        }
    }

    private var bodyStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            QuestionHeader(title: "Agora, o básico do seu corpo", subtitle: "Com isso calculamos quanto você gasta por dia.")
            VStack(spacing: 0) {
                field("Idade", $profile.age, .numberPad, "anos"); Divider()
                field("Altura", $profile.height, .decimalPad, "cm"); Divider()
                field("Peso", $profile.weight, .decimalPad, "kg")
            }.panel()
            Text("Sexo biológico (a fórmula usa)").font(.headline).foregroundStyle(ink)
            HStack { ForEach(Sex.allCases, id: \.self) { s in Chip(title: s.label, selected: sex == s) { sex = s } } }
        }
    }
    private func field(_ title: String, _ text: Binding<String>, _ keyboard: UIKeyboardType, _ unit: String) -> some View {
        HStack {
            Text(title).foregroundStyle(ink)
            Spacer()
            TextField("0", text: text).keyboardType(keyboard).multilineTextAlignment(.trailing).font(.title3.weight(.semibold)).foregroundStyle(ink).frame(maxWidth: 120).accessibilityLabel(title)
            Text(unit).foregroundStyle(muted).frame(width: 40, alignment: .leading)
        }.padding(.vertical, 12)
    }

    private var movementStep: some View {
        VStack(alignment: .leading, spacing: 12) {
            QuestionHeader(title: "Quanto você se movimenta?", subtitle: "Conte treinos e o quanto anda ou trabalha em pé.")
            ForEach(ActivityLevel.allCases, id: \.self) { l in
                OptionCard(title: l.label, detail: "Fator " + String(format: "%.3g", l.factor).replacingOccurrences(of: ".", with: ","), selected: level == l) { level = l; profile.activity = l.label }
            }
        }
    }
    private var goalStep: some View {
        VStack(alignment: .leading, spacing: 12) {
            QuestionHeader(title: "Qual é o seu objetivo?", subtitle: nil)
            ForEach(BodyGoal.allCases, id: \.self) { g in
                OptionCard(title: g.label, detail: g.adjustment == 0 ? "Calorias de manutenção" : String(format: "%+.0f%% sobre a manutenção", g.adjustment * 100), selected: bodyGoal == g) { bodyGoal = g; profile.objective = g.label }
            }
        }
    }
    private var energyPlan: NutritionPlanData? {
        guard let sex, let level, let bodyGoal, let age = Int(profile.age),
              let h = Double(profile.height.replacingOccurrences(of: ",", with: ".")), let w = Double(profile.weight.replacingOccurrences(of: ",", with: ".")) else { return nil }
        return Energy.plan(sex: sex, weightKg: w, heightCm: h, age: age, activity: level, goal: bodyGoal)
    }
    @ViewBuilder private var energyStep: some View {
        if let plan = energyPlan {
            QuestionHeader(title: "\(firstName), aqui estão seus números", subtitle: nil)
            RevealCard(delay: 0.1, label: "Gasto em repouso (TMB)", value: plan.bmr, unit: "kcal/dia", detail: "O que seu corpo gasta só para funcionar.")
            RevealCard(delay: 0.8, label: "Gasto total estimado", value: plan.tdee, unit: "kcal/dia", detail: "TMB × fator de atividade.")
            RevealCard(delay: 1.5, label: plan.adjustment == 0 ? "Sua meta: manutenção" : (plan.adjustment < 0 ? "Sua meta com déficit de \(-plan.adjustment) kcal" : "Sua meta com superávit de \(plan.adjustment) kcal"),
                       value: plan.kcal + kcalAdjust, unit: "kcal/dia", detail: plan.goal.label, highlight: true)
            Stepper("Ajustar meta: \(kcalAdjust >= 0 ? "+" : "")\(kcalAdjust) kcal", value: $kcalAdjust, in: -300...300, step: 50).font(.subheadline).panel()
            HStack(spacing: 10) { macro("Proteína", plan.protein, .green); macro("Carbo", plan.carbs, .lilac); macro("Gordura", plan.fat, .sand) }
            Text("Fontes: TMB por Mifflin–St Jeor (Mifflin et al., 1990), a mais precisa para adultos segundo Frankenfield et al. (2005). Proteína 1,6–2,2 g/kg (Morton et al., 2018). Déficit moderado para preservar massa magra (Helms et al., 2014) e superávit moderado no ganho de massa (Iraki et al., 2019). São estimativas: acompanhe o peso por 2–3 semanas e ajuste.")
                .font(.caption2).foregroundStyle(muted)
        }
    }
    private func macro(_ name: String, _ grams: Int, _ tone: Tone) -> some View {
        VStack(spacing: 4) { Text("\(grams) g").font(.headline).foregroundStyle(tone.ink); Text(name).font(.caption).foregroundStyle(muted) }
            .frame(maxWidth: .infinity).padding(.vertical, 12).background(tone.fill, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private var splitStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            QuestionHeader(title: "Como você treina?", subtitle: "Escolha uma divisão. Os exercícios, séries e repetições você ajusta depois na aba Treino.")
            ForEach(SplitTemplate.allCases) { t in SplitCard(template: t, selected: split == t) { split = t; trainingLater = false } }
            OptionCard(title: "Treino personalizado", detail: "Você monta as rotinas com a base de exercícios na aba Treino.", selected: split == nil && !trainingLater) { split = nil; trainingLater = false }
        }
    }
    private var trainDaysStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            QuestionHeader(title: "Quando você treina?", subtitle: "Dias, horário e quanto tempo costuma durar.")
            VStack(alignment: .leading, spacing: 12) {
                DaysRow(days: $training.days)
                TimeRow(title: "Horário", minutes: $training.start)
                DurationRow(minutes: $training.duration)
            }.panel()
        }
    }

    private var sleepStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            QuestionHeader(title: "Que horas você quer acordar e dormir?", subtitle: "O alarme e os avisos usam esses horários. Marcar o acordar no horário vale pontos.")
            VStack(spacing: 12) { TimeRow(title: "Acordar", minutes: $answers.wake); Divider(); TimeRow(title: "Dormir", minutes: $answers.sleep) }.panel()
            Toggle(isOn: Binding(get: { answers.weekendWake != nil }, set: { on in answers.weekendWake = on ? answers.wake + 90 : nil; answers.weekendSleep = on ? min(answers.sleep + 30, 1439) : nil })) {
                Text("Horário diferente no fim de semana").foregroundStyle(ink)
            }.tint(accent).panel()
            if answers.weekendWake != nil {
                VStack(spacing: 12) {
                    TimeRow(title: "Acordar (sáb e dom)", minutes: Binding(get: { answers.weekendWake ?? answers.wake }, set: { answers.weekendWake = $0 }))
                    Divider()
                    TimeRow(title: "Dormir (sáb e dom)", minutes: Binding(get: { answers.weekendSleep ?? answers.sleep }, set: { answers.weekendSleep = $0 }))
                }.panel().transition(.move(edge: .top).combined(with: .opacity))
            }
            let hours = Double(answers.sleep < answers.wake ? answers.wake - answers.sleep : 1440 - answers.sleep + answers.wake) / 60
            Label(String(format: "%.1f h de sono por noite", hours).replacingOccurrences(of: ".", with: ","), systemImage: "moon.zzz.fill").font(.subheadline).foregroundStyle(muted)
        }.animation(.spring(duration: 0.35), value: answers.weekendWake != nil)
    }

    static let mealPresets: [(String, Int, Int)] = [("Café da manhã", 450, 20), ("Almoço", 720, 45), ("Lanche", 960, 20), ("Jantar", 1170, 30), ("Ceia", 1290, 15)]
    private var mealsStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            QuestionHeader(title: "Que horas você come?", subtitle: "Marque suas refeições e ajuste os horários.")
            FlowLayout { ForEach(Self.mealPresets, id: \.0) { m in
                Chip(title: m.0, symbol: "fork.knife", selected: answers.meals.contains { $0.title == m.0 }) {
                    if let i = answers.meals.firstIndex(where: { $0.title == m.0 }) { answers.meals.remove(at: i) }
                    else { answers.meals.append(PlanBlock(title: m.0, start: m.0 == "Café da manhã" ? answers.wake + 30 : m.1, duration: m.2, days: Array(1...7))) }
                }
            } }
            ForEach($answers.meals) { $meal in
                TimeRow(title: meal.title, minutes: $meal.start).panel().transition(.scale(scale: 0.96).combined(with: .opacity))
            }
        }.animation(.spring(duration: 0.35), value: answers.meals.map(\.title))
    }

    private var scoresStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            QuestionHeader(title: "De 0 a 10, como está cada área hoje?", subtitle: "E onde quer chegar. Isso alimenta a Evolução.")
            ForEach(answers.goals.indices, id: \.self) { i in
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 12) { IconBadge(symbol: Self.areaSymbols[i], tone: Self.areaTones[i], size: 32); Text(Database.areas[i]).font(.subheadline.weight(.semibold)).foregroundStyle(ink) }
                    if !answers.goals[i].text.isEmpty { Text(answers.goals[i].text).font(.caption).foregroundStyle(muted) }
                    scoreRow("Hoje", $answers.goals[i].current); scoreRow("Meta", $answers.goals[i].target)
                }.panel()
            }
        }
    }
    static let areaSymbols = ["sun.max.fill", "heart.fill", "flag.fill", "bolt.fill", "person.2.fill", "wallet.pass.fill"]
    static let areaTones: [Tone] = [.sand, .rose, .green, .sand, .lilac, .blue]
    private func scoreRow(_ title: String, _ value: Binding<Double>) -> some View {
        HStack {
            Text(title).font(.subheadline).foregroundStyle(muted).frame(width: 44, alignment: .leading)
            Slider(value: value, in: 0...10, step: 1).tint(accent)
            Text("\(Int(value.wrappedValue))").font(.subheadline.monospacedDigit().weight(.semibold)).foregroundStyle(ink).frame(width: 26)
        }
    }

    private var habitIdeas: [HabitChoice] {
        var list: [HabitChoice] = []
        func add(_ h: HabitChoice) { if !list.contains(where: { $0.name.caseInsensitiveCompare(h.name) == .orderedSame }) { list.append(h) } }
        if split != nil || !trainingLater { add(HabitChoice(name: "Academia", symbol: "dumbbell.fill", unit: "treino", goal: 1, area: 1, days: training.days)) }
        let kg = Double(profile.weight.replacingOccurrences(of: ",", with: ".")) ?? 70
        let glasses = max(1, Int((35.0 * kg / Double(max(profile.glass, 50))).rounded()))
        for h in [HabitChoice(name: "Água", symbol: "drop.fill", unit: "copos", goal: glasses, area: 1),
                  HabitChoice(name: "Higiene", symbol: "shower.fill", unit: "registro", goal: 1, area: 1),
                  HabitChoice(name: "Café", symbol: "cup.and.saucer.fill", unit: "porções", goal: 4, area: 1, limit: true),
                  HabitChoice(name: "Leitura", symbol: "book.fill", unit: "páginas", goal: 10, area: 2),
                  HabitChoice(name: "Cuidados com a pele", symbol: "sparkles", unit: "vez", goal: 1, area: 1),
                  HabitChoice(name: "Interação social", symbol: "person.2.fill", unit: "interação", goal: 1, area: 4),
                  HabitChoice(name: "Registrar gastos", symbol: "wallet.pass.fill", unit: "vez", goal: 1, area: 5),
                  HabitChoice(name: "Planejar o dia", symbol: "list.bullet.clipboard.fill", unit: "vez", goal: 1, area: 3),
                  HabitChoice(name: "Meditação", symbol: "brain.head.profile", unit: "min", goal: 10, area: 0)] { add(h) }
        for h in answers.habits { add(h) }
        return list
    }
    private var habitsStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            QuestionHeader(title: "Hábitos do dia a dia", subtitle: "Cada um vira um card em Hoje e conta pontos. Água sugerida: cerca de 35 ml por kg; ajuste à vontade.")
            FlowLayout { ForEach(habitIdeas, id: \.name) { h in
                Chip(title: h.name, symbol: h.symbol, selected: answers.habits.contains { $0.name == h.name }) {
                    if let i = answers.habits.firstIndex(where: { $0.name == h.name }) { answers.habits.remove(at: i) } else { answers.habits.append(h) }
                }
            } }
            ForEach($answers.habits) { $h in
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 12) { IconBadge(symbol: h.symbol, tone: h.limit ? .sand : .green, size: 34); Text(h.name).font(.headline).foregroundStyle(ink) }
                    Stepper(value: $h.goal, in: 1...500) { Text("\(h.limit ? "Limite" : "Meta"): \(h.goal) \(h.unit) por dia").font(.subheadline).foregroundStyle(ink) }
                    if h.name == "Água" { Stepper("Copo: \(profile.glass) ml", value: $profile.glass, in: 50...2000, step: 50).font(.subheadline) }
                    if h.name == "Café" { Stepper("Porção: \(profile.coffee) ml", value: $profile.coffee, in: 10...500, step: 10).font(.subheadline) }
                    DaysRow(days: $h.days)
                }.panel().transition(.scale(scale: 0.96).combined(with: .opacity))
            }
        }.animation(.spring(duration: 0.35), value: answers.habits.map(\.name))
    }

    private var finalAnswers: LifePlanAnswers {
        var a = answers
        a.activities = sections.keys.sorted().flatMap { sections[$0] ?? [] }
        if split != nil || !trainingLater { a.activities.append(training) }
        return a
    }
    @ViewBuilder private var planStep: some View {
        let plan = PlanBuilder.build(finalAnswers)
        QuestionHeader(title: "Pronto, \(firstName). Esse é o seu plano.", subtitle: "Dá para editar tudo depois na Agenda, em Meus hábitos e na aba Treino.")
        if !plan.conflicts.isEmpty {
            HStack(alignment: .top, spacing: 12) {
                IconBadge(symbol: "exclamationmark", tone: .rose, size: 32)
                Text("Não couberam no dia: \(plan.conflicts.joined(separator: ", ")). Volte e ajuste os horários, ou edite depois na Agenda.").font(.subheadline).foregroundStyle(ink)
            }.panel(rose)
        }
        VStack(alignment: .leading, spacing: 10) {
            Text("Segunda-feira").font(.headline).foregroundStyle(ink)
            ForEach(Array(plan.slots.filter { $0.days.contains(2) }.sorted { $0.start < $1.start }.enumerated()), id: \.element.id) { i, s in
                HStack { Text(s.clock).font(.subheadline.monospacedDigit()).foregroundStyle(muted).frame(width: 52, alignment: .leading); Text(s.title).font(.subheadline).foregroundStyle(ink); Spacer() }
                    .modifier(Stagger(index: i))
            }
        }.panel()
        if let e = energyPlan { LabeledContent("Meta diária") { Text("\(e.kcal + kcalAdjust) kcal · \(e.protein) g proteína").bold() }.font(.subheadline).panel() }
        if let split { LabeledContent("Treino") { Text(split.title).bold() }.font(.subheadline).panel() }
        VStack(alignment: .leading, spacing: 12) {
            Toggle("Lembretes da agenda", isOn: $prefs.enabled).tint(accent)
            if prefs.enabled { Stepper("Avisar \(prefs.leadMinutes) min antes", value: $prefs.leadMinutes, in: 0...60, step: 5) }
            if #available(iOS 26.0, *) { Toggle("Alarme para acordar", isOn: $prefs.wakeAlarm).tint(accent) }
            Toggle("Bloquear o app com Face ID", isOn: $prefs.faceLock).tint(accent)
        }.font(.subheadline).foregroundStyle(ink).panel()
    }

    // MARK: Dados
    private func prefill() {
        guard redoing, index == 0 else { return }
        profile = store.db.profile
        if let saved = store.db.lifePlan { answers = saved }
        if answers.goals.count != 6 { answers.goals = (0..<6).map { AreaGoal(area: $0, text: "", current: store.db.scores[$0].rounded(), target: store.db.goals[$0]) } }
        prefs = store.db.notify ?? prefs
    }

    private func finish() {
        finishing = true
        defer { finishing = false }
        let a = finalAnswers
        let plan = PlanBuilder.build(a)
        let slots = plan.slots.map { s -> Slot in var s = s; s.remind = s.title != "Banho e higiene"; return s }
        let weight = Double(profile.weight.replacingOccurrences(of: ",", with: "."))
        let records = Care.photoKinds.compactMap { kind in photos[kind].map { BodyRecord(weight: kind == "frente" ? weight : nil, photo: $0, kind: kind) } }
        let goals = a.goals.sorted { $0.area < $1.area }
        var nutrition = energyPlan
        if var n = nutrition { n.kcal += kcalAdjust; nutrition = n }
        let routines = split?.routines
        let splitName = split?.title
        store.save { db in
            db.profile = profile
            db.lifePlan = a
            db.slots = slots
            db.habits = plan.habits
            if goals.count == 6 { db.baseline = goals.map(\.current); db.goals = goals.map(\.target) }
            db.notify = prefs
            db.care.bodyRecords = (db.care.bodyRecords ?? []) + records
            if let nutrition { db.nutritionPlan = nutrition; db.kcalGoal = Double(nutrition.kcal) }
            if let routines { var t = db.training ?? TrainingData(); t.split = splitName; t.routines = routines; db.training = t }
            if db.first == nil { db.first = .now }
        }
        guard store.issue == nil else { return }
        store.replan(immediately: true)
        #if canImport(AlarmKit)
        if #available(iOS 26.0, *), prefs.wakeAlarm { let db = store.db; Task { try? await WakeAlarm.sync(db) } }
        #endif
        if redoing { dismiss() }
    }
}

// MARK: - Componentes do onboarding
/// Tela de transição entre seções.
struct SectionDone: View {
    var done: String
    var next: String
    @State private var shown = false
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Spacer(minLength: 80)
            Image(systemName: "checkmark").font(.system(size: 40, weight: .bold)).foregroundStyle(.white).frame(width: 84, height: 84)
                .background(accent, in: Circle()).shadow(color: accent.opacity(0.3), radius: 16, y: 8)
                .scaleEffect(shown ? 1 : 0.3).opacity(shown ? 1 : 0)
            Text(done).font(.system(.title, design: .rounded).bold()).foregroundStyle(ink).opacity(shown ? 1 : 0).offset(y: shown ? 0 : 12)
            Text(next).font(.title3).foregroundStyle(muted).opacity(shown ? 1 : 0).offset(y: shown ? 0 : 12)
        }
        .onAppear { withAnimation(.spring(duration: 0.6, bounce: 0.45).delay(0.15)) { shown = true } }
        .sensoryFeedback(.success, trigger: shown)
    }
}

/// Opção grande selecionável.
struct OptionCard: View {
    var title: String
    var detail: String
    var selected: Bool
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.headline).foregroundStyle(ink)
                    Text(detail).font(.caption).foregroundStyle(muted)
                }
                Spacer()
                Image(systemName: selected ? "checkmark.circle.fill" : "circle").font(.title2).foregroundStyle(selected ? accent : muted.opacity(0.4)).contentTransition(.symbolEffect(.replace))
            }.panel(selected ? mint.opacity(0.55) : .white)
            .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(selected ? accent : .clear, lineWidth: 2))
        }
        .buttonStyle(PressScale()).animation(.spring(duration: 0.3, bounce: 0.3), value: selected)
        .sensoryFeedback(.selection, trigger: selected)
        .accessibilityIdentifier("option." + title)
    }
}

/// Número que sobe de 0 até o valor (efeito de revelação).
struct CountingText: View, Animatable {
    var value: Double
    var animatableData: Double { get { value } set { value = newValue } }
    var body: some View { Text(Int(value.rounded()).formatted(.number.locale(Locale(identifier: "pt_BR")))) }
}

struct RevealCard: View {
    var delay: Double
    var label: String
    var value: Int
    var unit: String
    var detail: String
    var highlight = false
    @State private var shown = false
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label).font(.subheadline.weight(.semibold)).foregroundStyle(highlight ? accentInk : muted)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                CountingText(value: shown ? Double(value) : 0).font(.system(size: highlight ? 46 : 36, weight: .bold, design: .rounded)).foregroundStyle(ink)
                Text(unit).font(.subheadline).foregroundStyle(muted)
            }
            Text(detail).font(.caption).foregroundStyle(muted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .panel(highlight ? mint.opacity(0.7) : .white)
        .opacity(shown ? 1 : 0).offset(y: shown ? 0 : 24).scaleEffect(shown ? 1 : 0.97)
        .onAppear { withAnimation(.spring(duration: 1.1, bounce: 0.15).delay(delay)) { shown = true } }
        .sensoryFeedback(.impact(weight: .light), trigger: shown)
    }
}

/// Entrada escalonada de listas.
struct Stagger: ViewModifier {
    var index: Int
    @State private var shown = false
    @Environment(\.accessibilityReduceMotion) var reduce
    func body(content: Content) -> some View {
        // Opacidade mínima > 0 mantém o conteúdo tocável mesmo antes da animação terminar.
        content.opacity(shown ? 1 : 0.02).offset(x: shown ? 0 : 16)
            .onAppear { withAnimation(reduce ? nil : .spring(duration: 0.45).delay(Double(min(index, 14)) * 0.04)) { shown = true } }
    }
}

/// Pergunta aberta: opções rápidas, texto livre, IA (opcional) e campos editáveis.
struct OpenSection: View {
    var topic: String
    var title: String
    var prompt: String
    var example: String
    var area: Int
    var ideas: [String]
    var yesNo: Bool
    var fallback: PlanBlock?
    var weekendChips = false
    @Binding var blocks: [PlanBlock]
    @Binding var goal: String
    @Binding var habits: [HabitChoice]
    var aiEnabled: Bool
    var model: String?
    @State private var answer: Bool?
    @State private var text = ""
    @State private var thinking = false
    @State private var issue = ""
    static let weekendTimes: [String: (Int, Int, [Int])] = ["Sair com amigos": (1200, 180, [7]), "Praia": (540, 180, [7, 1]), "Família": (720, 120, [1]), "Jogos": (1080, 120, [7, 1]),
        "Esporte": (960, 90, [7]), "Descansar": (840, 120, [1]), "Igreja": (1080, 90, [1]), "Cinema": (1140, 150, [7]), "Viajar": (480, 600, [7]), "Cozinhar": (690, 60, [1])]

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            QuestionHeader(title: title, subtitle: prompt)
            if yesNo {
                HStack {
                    Chip(title: "Sim", selected: answer == true) { answer = true; if blocks.isEmpty, let fallback { blocks = [fallback] } }
                    Chip(title: "Não", selected: answer == false) { answer = false; blocks = [] }
                }
            }
            if !yesNo || answer == true {
                FlowLayout { ForEach(ideas, id: \.self) { idea in
                    Chip(title: idea, selected: weekendChips ? blocks.contains { $0.title == idea } : goal.contains(idea)) { tap(idea) }
                } }
                VStack(alignment: .leading, spacing: 10) {
                    TextField(example, text: $text, axis: .vertical).lineLimit(3...8).padding(14)
                        .background(.white, in: RoundedRectangle(cornerRadius: 18, style: .continuous)).shadow(color: .black.opacity(0.04), radius: 8, y: 3)
                    if aiEnabled {
                        Button { Task { await organize() } } label: {
                            HStack { if thinking { ProgressView().tint(accentInk) } else { Image(systemName: "sparkles") }; Text(thinking ? "Organizando…" : "Organizar com IA") }
                        }.buttonStyle(SoftButtonStyle(prominent: false)).disabled(thinking || text.trimmingCharacters(in: .whitespaces).count < 8)
                    } else if !text.isEmpty {
                        Text("Sem IA: seu texto vai como meta da área. Ajuste os horários abaixo.").font(.caption).foregroundStyle(muted)
                    }
                    if !issue.isEmpty { Text(issue).font(.caption).foregroundStyle(Tone.rose.ink) }
                }
                if !goal.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Meta anotada").font(.caption.weight(.semibold)).foregroundStyle(muted)
                        TextField("Meta", text: $goal, axis: .vertical).font(.subheadline).foregroundStyle(ink)
                    }.panel(mint.opacity(0.5)).transition(.scale(scale: 0.97).combined(with: .opacity))
                }
                ForEach($blocks) { $b in
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            TextField("Atividade", text: $b.title).font(.headline).foregroundStyle(ink)
                            Button { blocks.removeAll { $0.id == b.id } } label: { Image(systemName: "xmark").font(.caption.weight(.bold)).foregroundStyle(muted).frame(width: 30, height: 30).background(Tone.gray.fill, in: Circle()) }.accessibilityLabel("Remover")
                        }
                        TimeRow(title: "Início", minutes: $b.start)
                        DurationRow(minutes: $b.duration)
                        DaysRow(days: $b.days)
                    }.panel().transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
        }
        .animation(.spring(duration: 0.4), value: blocks.map(\.id))
        .animation(.spring(duration: 0.3), value: answer)
        .onAppear { if answer == nil && !blocks.isEmpty { answer = true } }
        .onDisappear { if !aiEnabled, !text.trimmingCharacters(in: .whitespaces).isEmpty, !goal.contains(text) { goal = goal.isEmpty ? text : goal + ". " + text } }
    }
    private func tap(_ idea: String) {
        if weekendChips, let t = Self.weekendTimes[idea] {
            if let i = blocks.firstIndex(where: { $0.title == idea }) { blocks.remove(at: i) } else { blocks.append(PlanBlock(title: idea, start: t.0, duration: t.1, days: t.2)) }
            return
        }
        if goal.contains(idea) { goal = goal.replacingOccurrences(of: idea, with: "").replacingOccurrences(of: ", ,", with: ",").trimmingCharacters(in: CharacterSet(charactersIn: ", ")) }
        else { goal = goal.isEmpty ? idea : goal + ", " + idea }
    }
    @MainActor private func organize() async {
        thinking = true; issue = ""; defer { thinking = false }
        do {
            let r = try await AIExtract.run(topic: topic, text: text, model: model)
            withAnimation(.spring(duration: 0.45)) {
                if !r.blocks.isEmpty { blocks = r.blocks }
                if let g = r.goal, !g.isEmpty { goal = g }
                for h in r.habits where !habits.contains(where: { $0.name.caseInsensitiveCompare(h.name) == .orderedSame }) { habits.append(h) }
            }
        } catch { issue = error.localizedDescription }
    }
}
