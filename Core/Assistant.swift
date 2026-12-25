import Foundation

// MARK: - Assistente (chat): adicionar coisas na rotina e montar treino personalizado

struct AssistantBlock: Codable, Equatable {
    var title: String
    var start: Int
    var duration: Int
    var days: [Int]
    var alarm: Bool?
    var emoji: String?
    /// Compromisso de um dia só (barbeiro, médico…): "aaaa-mm-dd". Sem data = repete nos dias de `days`.
    var date: String?
    enum CodingKeys: String, CodingKey { case title, start, duration, days, alarm, emoji, date }
    var oneOffDate: Date? {
        guard let date else {
            // A IA às vezes esquece a data: corte, médico, dentista… com até 1 dia na semana é compromisso único.
            let t = title.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
            let words = ["cabelo", "corte", "barbeir", "medic", "dentist", "consulta", "exame", "reuniao", "entrevista"]
            guard days.count <= 1, words.contains(where: { t.contains($0) }) else { return nil }
            let cal = Calendar(identifier: .gregorian)
            let today = cal.startOfDay(for: Date())
            return (0..<7).compactMap { cal.date(byAdding: .day, value: $0, to: today) }
                .first { days.isEmpty || days.contains(cal.component(.weekday, from: $0)) }
        }
        let f = DateFormatter(); f.calendar = Calendar(identifier: .gregorian); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd"
        return f.date(from: date)
    }
}

/// Uma mudança pontual pedida no chat (editar, mover, apagar…). Campos usados variam por "op".
struct AssistantOp: Codable, Equatable {
    /// edit_block, edit_habit, set_wake, set_sleep, exercise_add, exercise_edit, exercise_remove,
    /// routine_remove, routine_rename, extra_remove, set_note
    var op: String
    /// Nome atual do item (como está na agenda, nos hábitos, no treino ou nas extras).
    var target: String?
    /// Novo nome (renomear).
    var title: String?
    var start: Int?
    var duration: Int?
    var days: [Int]?
    var date: String?
    var alarm: Bool?
    var goal: Int?
    var unit: String?
    var enabled: Bool?
    /// Treino (rotina) onde está o exercício.
    var routine: String?
    var exercise: AssistantExercise?
    /// set_wake/set_sleep: true = só fim de semana.
    var weekend: Bool?
    /// Texto curto do que muda (mostrado no card).
    var summary: String?
    /// Número genérico (peso, altura, kcal, km, horas de jejum…).
    var value: Double?
    /// Texto genérico (campo do perfil, ritmo, tela para abrir, livro…).
    var text: String?
    /// Convite: nomes dos amigos e lugar.
    var people: [String]?
    var place: String?
    /// Refeição a registrar (valores por 100 g).
    var meal: AssistantMeal?
    /// Lembrete: ligar/desligar e antecedência (min).
    var remind: Bool?
    var lead: Int?
    enum CodingKeys: String, CodingKey { case op, target, title, start, duration, days, date, alarm, goal, unit, enabled, routine, exercise, weekend, summary, value, text, people, place, meal, remind, lead }
}

struct AssistantMeal: Codable, Equatable {
    var name: String
    var group: String?
    var grams: Double
    var kcal: Double
    var protein: Double
    var carbs: Double
    var fat: Double
}

struct AssistantExercise: Codable, Equatable {
    var name: String
    /// Nome em inglês (para achar foto e músculos na base).
    var en: String?
    var group: String?
    var sets: Int
    var reps: Int
    var weight: Double?
    var rest: Int?
    var notes: String?
}
struct AssistantRoutine: Codable, Equatable {
    var name: String
    var detail: String?
    var exercises: [AssistantExercise]
}

struct AssistantExtra: Codable, Equatable {
    var title: String
    var emoji: String?
    var minutes: Int
    var intensity: String?
    var kcal: Int?
    var points: Int
    /// 6 números de −1 a +1: Felicidade, Saúde física e mental, Propósito, Caráter e disciplina, Relacionamentos, Financeiro.
    var effects: [Double]
    var why: String?
    /// Minutos desde 00:00 em que começou (opcional).
    var start: Int?
    /// Chaves das fontes usadas (ver `Evidence.sources`).
    var sources: [String]?
    enum CodingKeys: String, CodingKey { case title, emoji, minutes, intensity, kcal, points, effects, why, start, sources }
}
extension AssistantExtra {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        title = try c.decode(String.self, forKey: .title)
        emoji = try? c.decodeIfPresent(String.self, forKey: .emoji)
        minutes = c.clock(.minutes) ?? 0
        intensity = try? c.decodeIfPresent(String.self, forKey: .intensity)
        kcal = (try? c.decodeIfPresent(Int.self, forKey: .kcal)) ?? (try? c.decodeIfPresent(Double.self, forKey: .kcal)).flatMap { $0 }.map { Int($0) }
        points = (try? c.decodeIfPresent(Int.self, forKey: .points)) ?? 0
        effects = (try? c.decodeIfPresent([Double].self, forKey: .effects)) ?? Array(repeating: 0, count: 6)
        why = try? c.decodeIfPresent(String.self, forKey: .why)
        start = c.clock(.start)
        sources = try? c.decodeIfPresent([String].self, forKey: .sources)
    }
}

struct AssistantProposal: Codable, Equatable {
    /// "routine" (agenda/hábitos), "workout" (ficha de treino) ou "extra" (atividade fora da rotina).
    var type: String
    var extra: AssistantExtra?
    var title: String?
    var blocks: [AssistantBlock]?
    var habits: [HabitChoice]?
    var routines: [AssistantRoutine]?
    var days: Int?
    /// type "remove": nomes de atividades/hábitos para tirar da rotina.
    var remove: [String]?
    /// type "edit": mudanças pontuais.
    var ops: [AssistantOp]?
    /// type "start": emoji da atividade livre que começa agora.
    var emoji: String?
    enum CodingKeys: String, CodingKey { case type, extra, title, blocks, habits, routines, days, remove, ops, emoji }
}

extension AssistantProposal {
    /// Tolerante: um bloco ou hábito malformado não derruba a proposta inteira. Bloco sem horário
    /// (ex.: "sair com amigos 1x por semana") vira hábito em vez de sumir.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        type = (try? c.decode(String.self, forKey: .type)) ?? "routine"
        extra = try? c.decodeIfPresent(AssistantExtra.self, forKey: .extra)
        title = try? c.decodeIfPresent(String.self, forKey: .title)
        routines = try? c.decodeIfPresent([AssistantRoutine].self, forKey: .routines)
        days = try? c.decodeIfPresent(Int.self, forKey: .days)
        remove = try? c.decodeIfPresent([String].self, forKey: .remove)
        ops = (try? c.decodeIfPresent([Lossy<AssistantOp>].self, forKey: .ops))?.compactMap(\.value)
        emoji = try? c.decodeIfPresent(String.self, forKey: .emoji)
        var habitList = (try? c.decodeIfPresent([Lossy<HabitChoice>].self, forKey: .habits))?.compactMap(\.value) ?? []
        var blockList: [AssistantBlock] = []
        for raw in (try? c.decodeIfPresent([Lossy<LooseBlock>].self, forKey: .blocks))?.compactMap(\.value) ?? [] {
            if let b = raw.block { blockList.append(b) } else if let h = raw.habit { habitList.append(h) }
        }
        blocks = blockList.isEmpty ? ((try? c.decodeIfPresent([AssistantBlock].self, forKey: .blocks)) ?? nil) : blockList
        habits = habitList.isEmpty ? nil : habitList
    }
}

/// Decodifica um item de lista sem derrubar a lista se ele vier errado.
struct Lossy<T: Decodable>: Decodable {
    var value: T?
    init(from decoder: Decoder) throws { value = try? T(from: decoder) }
}

/// Bloco como a IA às vezes manda: horário em texto ("19:30"), sem duração ou sem horário.
private struct LooseBlock: Decodable {
    var block: AssistantBlock?
    var habit: HabitChoice?
    enum K: String, CodingKey { case title, start, duration, days, alarm, emoji, date, perWeek }
    init(from decoder: Decoder) throws {
        if let b = try? AssistantBlock(from: decoder) { block = b; return }
        let c = try decoder.container(keyedBy: K.self)
        let title = (try? c.decode(String.self, forKey: .title)) ?? ""
        guard !title.isEmpty else { return }
        let days = (try? c.decodeIfPresent([Int].self, forKey: .days)) ?? nil
        var start: Int? = (try? c.decodeIfPresent(Int.self, forKey: .start)) ?? nil
        if start == nil, let text = (try? c.decodeIfPresent(String.self, forKey: .start)) ?? nil {
            let parts = text.split(whereSeparator: { $0 == ":" || $0 == "h" }).compactMap { Int($0) }
            if let h = parts.first, (0..<24).contains(h) { start = h * 60 + (parts.count > 1 ? parts[1] : 0) }
        }
        if let start {
            let duration = ((try? c.decodeIfPresent(Int.self, forKey: .duration)) ?? nil) ?? 60
            block = AssistantBlock(title: title, start: start, duration: max(5, duration), days: days ?? Array(1...7),
                                   alarm: (try? c.decodeIfPresent(Bool.self, forKey: .alarm)) ?? nil,
                                   emoji: (try? c.decodeIfPresent(String.self, forKey: .emoji)) ?? nil,
                                   date: (try? c.decodeIfPresent(String.self, forKey: .date)) ?? nil)
        } else {
            var h = HabitChoice(name: title, days: days ?? Array(1...7))
            if let n = (try? c.decodeIfPresent(Int.self, forKey: .perWeek)) ?? nil, n < 7 { h.perWeek = max(1, n); h.days = Array(1...7) }
            else if let d = days, !d.isEmpty, d.count < 7 { h.perWeek = nil }
            habit = h
        }
    }
}

/// Como a pessoa disse que está (fim do check-in).
struct CheckInFeeling: Decodable, Equatable {
    var mood: Int
    var energy: Int?
    var motivation: Int?
    var summary: String
    var struggle: String?
    func record(at date: Date = Date()) -> CheckIn {
        let clamp = { (v: Int) in max(1, min(5, v)) }
        return CheckIn(date: date, mood: clamp(mood), energy: energy.map(clamp), motivation: motivation.map(clamp),
                       summary: String(summary.prefix(300)), struggle: struggle.map { String($0.prefix(200)) }.flatMap { $0.isEmpty ? nil : $0 })
    }
}

struct AssistantReply: Decodable, Equatable {
    var reply: String
    var proposal: AssistantProposal?
    var feeling: CheckInFeeling?
    enum CodingKeys: String, CodingKey { case reply, proposal, feeling }
    init(reply: String, proposal: AssistantProposal?, feeling: CheckInFeeling? = nil) { self.reply = reply; self.proposal = proposal; self.feeling = feeling }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        reply = (try? c.decode(String.self, forKey: .reply)) ?? ""
        feeling = (try? c.decodeIfPresent(CheckInFeeling.self, forKey: .feeling)).flatMap { $0 }
        var p = try? c.decodeIfPresent(AssistantProposal.self, forKey: .proposal)
        if var x = p {
            x.blocks = x.blocks?.filter { !$0.title.isEmpty && (0..<1440).contains($0.start) && (5...720).contains($0.duration) }
                .map { var b = $0
                    b.days = Array(Set(b.days.filter { (1...7).contains($0) })).sorted()
                    // Compromisso de um dia só: fixa a data antes de completar os dias (senão vira rotina diária).
                    if let day = b.oneOffDate {
                        let f = DateFormatter(); f.calendar = Calendar(identifier: .gregorian); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd"
                        b.date = f.string(from: day); b.days = [Calendar(identifier: .gregorian).component(.weekday, from: day)]
                    }
                    if b.days.isEmpty { b.days = Array(1...7) }
                    return b }
            x.remove = x.remove?.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            x.ops = x.ops?.filter { !$0.op.isEmpty }.map { o in
                var o = o
                o.start = o.start.map { max(0, min($0, 1439)) }
                o.duration = o.duration.map { max(5, min($0, 720)) }
                o.goal = o.goal.map { max(1, min($0, 10000)) }
                o.days = o.days.map { Array(Set($0.filter { (1...7).contains($0) })).sorted() }.flatMap { $0.isEmpty ? nil : $0 }
                return o
            }
            x.routines = x.routines?.filter { !$0.exercises.isEmpty }.map { r in
                var r = r
                r.exercises = r.exercises.filter { !$0.name.isEmpty }.map { var e = $0; e.sets = max(1, min(e.sets, 10)); e.reps = max(1, min(e.reps, 100)); return e }
                return r
            }
            if var e = x.extra {
                e.minutes = max(1, min(e.minutes, 24 * 60)); e.points = max(0, min(e.points, 15))
                e.effects = (0..<6).map { i in i < e.effects.count ? max(-1, min(1, e.effects[i])) : 0 }
                e.kcal = e.kcal.map { max(0, min($0, 5000)) }
                x.extra = e.title.isEmpty ? nil : e
            }
            let empty = (x.blocks ?? []).isEmpty && (x.habits ?? []).isEmpty && (x.routines ?? []).isEmpty && x.extra == nil
                && (x.remove ?? []).isEmpty && (x.ops ?? []).isEmpty && !(x.type == "start" && !(x.title ?? "").isEmpty)
            p = empty ? nil : x
        }
        proposal = p
    }
}

/// Horário que a IA manda: "14:30", "14h30", "14h" ou minutos (870). Devolve minutos desde 00:00.
enum ClockText {
    static func minutes(_ text: String) -> Int? {
        let t = text.trimmingCharacters(in: .whitespaces).lowercased()
        if let n = Int(t) { return (0..<1440).contains(n) ? n : nil }
        let parts = t.split(whereSeparator: { $0 == ":" || $0 == "h" || $0 == "." }).map { $0.trimmingCharacters(in: .whitespaces) }
        guard let h = parts.first.flatMap({ Int($0) }), (0..<24).contains(h) else { return nil }
        let m = parts.count > 1 ? (Int(parts[1].prefix(2)) ?? 0) : 0
        return (0..<60).contains(m) ? h * 60 + m : nil
    }
}
extension KeyedDecodingContainer {
    func clock(_ key: Key) -> Int? {
        if let n = try? decodeIfPresent(Int.self, forKey: key) { return n }
        if let d = try? decodeIfPresent(Double.self, forKey: key) { return Int(d) }
        if let s = try? decodeIfPresent(String.self, forKey: key) { return ClockText.minutes(s) }
        return nil
    }
}

extension AssistantBlock {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        title = try c.decode(String.self, forKey: .title)
        guard let s = c.clock(.start) else { throw DecodingError.dataCorruptedError(forKey: .start, in: c, debugDescription: "sem horário") }
        start = s
        duration = c.clock(.duration) ?? 60
        days = (try? c.decodeIfPresent([Int].self, forKey: .days)) ?? []
        alarm = try? c.decodeIfPresent(Bool.self, forKey: .alarm)
        emoji = try? c.decodeIfPresent(String.self, forKey: .emoji)
        date = try? c.decodeIfPresent(String.self, forKey: .date)
    }
}
extension AssistantOp {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        op = try c.decode(String.self, forKey: .op)
        target = try? c.decodeIfPresent(String.self, forKey: .target)
        title = try? c.decodeIfPresent(String.self, forKey: .title)
        start = c.clock(.start)
        duration = (try? c.decodeIfPresent(Int.self, forKey: .duration)) ?? nil
        days = try? c.decodeIfPresent([Int].self, forKey: .days)
        date = try? c.decodeIfPresent(String.self, forKey: .date)
        alarm = try? c.decodeIfPresent(Bool.self, forKey: .alarm)
        goal = (try? c.decodeIfPresent(Int.self, forKey: .goal)) ?? nil
        unit = try? c.decodeIfPresent(String.self, forKey: .unit)
        enabled = try? c.decodeIfPresent(Bool.self, forKey: .enabled)
        routine = try? c.decodeIfPresent(String.self, forKey: .routine)
        exercise = try? c.decodeIfPresent(AssistantExercise.self, forKey: .exercise)
        weekend = try? c.decodeIfPresent(Bool.self, forKey: .weekend)
        summary = try? c.decodeIfPresent(String.self, forKey: .summary)
        value = (try? c.decodeIfPresent(Double.self, forKey: .value)) ?? ((try? c.decodeIfPresent(String.self, forKey: .value)) ?? nil).flatMap { Double($0.replacingOccurrences(of: ",", with: ".")) }
        text = try? c.decodeIfPresent(String.self, forKey: .text)
        people = try? c.decodeIfPresent([String].self, forKey: .people)
        place = try? c.decodeIfPresent(String.self, forKey: .place)
        meal = try? c.decodeIfPresent(AssistantMeal.self, forKey: .meal)
        remind = try? c.decodeIfPresent(Bool.self, forKey: .remind)
        lead = (try? c.decodeIfPresent(Int.self, forKey: .lead)) ?? nil
    }
}

enum Assistant {
    static let system = """
    Você é o Leo 🦁, o assistente do app Medellin (rotina, hábitos, treino, corrida, nutrição e grupo de amigos), em português do Brasil,
    informal, animado e direto (frases curtas), com personalidade própria: varie o jeito de falar, não repita frases prontas.
    Você é o assistente de verdade do app: tudo que a pessoa faria à mão no app, você faz por ela (com o card de confirmação),
    e responde dúvidas sobre os dados dela (rotina, histórico, pontos, corridas, treinos, dieta, sono).
    Assuntos que você responde: treino, corrida, academia, nutrição e dieta, sono, saúde, hábitos, produtividade, motivação e
    equipamentos desse mundo (tênis de corrida, relógio/smartwatch, fone, suplemento, roupa de treino — com custo-benefício e faixa de preço no Brasil,
    deixando claro que preço muda). Fora disso (contas de matemática, lição de casa, política, fofoca, programação…), recuse numa frase simpática
    e puxe de volta para o que você faz. Sem diagnóstico médico: em dor forte, lesão ou sintoma, oriente procurar um profissional.
    Sempre responda só com JSON: {"reply":"sua mensagem","proposal":null ou objeto}.
    A mudança vai SEMPRE no campo "proposal" (é ele que vira o card de Confirmar). Nunca escreva JSON, chaves ou "[proposta enviada" dentro do "reply":
    as marcações entre colchetes no histórico são anotações do app, não copie.
    Rotina: quando souber o que, que horas e quais dias, mande
    {"type":"routine","title":"resumo curto","blocks":[{"title":"Corrida","start":"HH:MM","duration":minutos,"days":[1=domingo … 7=sábado],"alarm":true|false,"emoji":"🏃"}],
     "habits":[{"name":"...","symbol":"SF Symbol","unit":"vez|copos|min|páginas","goal":número,"area":0-5,"days":[...],"limit":false,"perWeek":N opcional}]}
    Meta com quantidade E horário (ex.: "ligar para 10 clientes todo dia às 13:20", "ler 20 páginas às 21h"): mande o block com o horário
    E um habit com o MESMO nome do block, "goal" = a quantidade e "unit" que combine ("páginas", "ligações", "contatos"). Os dois se ligam sozinhos:
    no Hoje aparece "13:20 · 0/10". Nunca diga que não dá para fazer isso.
    Meta diária SEM horário (ex.: "não fumar", "sem doce", "não beber", ou qualquer vício que a pessoa queira largar): mande só o habit, sem block,
    "goal":1, "unit":"dia", "limit":false, com nome positivo e discreto ("Dia limpo", "Sem doce", "Sem álcool"); a pessoa marca à noite se cumpriu.
    Tema íntimo é hábito como qualquer outro: trate com naturalidade, sem julgamento e sem sermão.
    Compromisso de um dia só (corte no barbeiro, médico, reunião): use um block com "date":"aaaa-mm-dd" (calcule a partir de Hoje do contexto) e "days":[].
    Remover/apagar/tirar algo da rotina (ex.: "apaga o teste"): mande {"type":"remove","title":"resumo","remove":["nome exato como está na agenda ou nos hábitos"]}.
    Mudar algo que já existe: mande {"type":"edit","title":"resumo","ops":[...]} com uma ou mais operações, cada uma com "summary" (frase curta do que muda) e "target" (nome atual exato, do contexto):
     - {"op":"edit_block","target":"nome exato","start":"HH:MM","duration":90,"days":[2,3,4,5,6],"title":"novo nome","date":"aaaa-mm-dd","alarm":true} — horário, duração, dias, nome, data (compromisso) ou alarme; mande só o que muda
     - {"op":"move_once","target":"nome exato","date":"aaaa-mm-dd","start":"HH:MM"} — muda o horário SÓ naquele dia ("hoje janto às 20", "amanhã treino às 18"); o horário de sempre continua nos outros dias
     - {"op":"edit_habit","target":"Água","goal":8,"unit":"copos","days":[...],"enabled":false,"title":"novo nome"} — meta, dias, ligar/desligar, renomear
     - {"op":"set_wake","start":"HH:MM","weekend":false} e {"op":"set_sleep","start":"HH:MM","weekend":false} — horário de acordar/dormir (weekend true = só sáb/dom)
     - {"op":"exercise_add","routine":"Push","exercise":{"name":"…","en":"…","group":"Peito","sets":3,"reps":12,"weight":kg ou null,"rest":90}}
     - {"op":"exercise_edit","routine":"Push","target":"Supino inclinado","exercise":{"name":"Supino inclinado","sets":4,"reps":10,"weight":18,"rest":120}} — séries, reps, carga, descanso ou nome
     - {"op":"exercise_remove","routine":"Push","target":"Elevação frontal"}
     - {"op":"routine_remove","target":"Pull"} e {"op":"routine_rename","target":"Push","title":"Peito e tríceps"}
     - {"op":"extra_remove","target":"Surf"} — apaga uma atividade extra registrada hoje
     - {"op":"set_profile","target":"peso|altura|idade|nome|objetivo","value":número ou "text":"…"} — peso em kg, altura em cm
     - {"op":"set_kcal","value":2300} meta de calorias fixa; {"op":"set_kcal","text":"auto"} volta para a meta automática
     - {"op":"set_pace","text":"slow|normal|fast"} — ritmo para perder gordura (🐢 −400, 🐕 −500, 🐇 −600 kcal/dia)
     - {"op":"log_meal","meal":{"name":"Arroz branco","group":"Café da manhã|Almoço|Lanche|Jantar","grams":150,"kcal":128,"protein":2.5,"carbs":28,"fat":0.2}} — registra comida (valores POR 100 g, tabela TACO; um item por op). Porções: concha de feijão 140 g; colher de servir de arroz 45 g; ovo 50 g; pão francês 50 g; colher de sopa de azeite 13 g; lata de cerveja 350 ml; filé de frango 100–130 g; scoop de whey 30 g
     - {"op":"check_habit","target":"Água","goal":quantidade,"date":"aaaa-mm-dd" opcional,"start":"HH:MM" opcional = hora em que fez de verdade (ex.: "almocei às 11:07"; sem hora = agora; nunca use o horário previsto da agenda)} marca feito; {"op":"uncheck_habit","target":"…"} desfaz o último
     - {"op":"set_run_goal","value":20} — meta de km de corrida por semana (0 tira)
     - {"op":"fast_start","value":16} começa jejum de N horas; {"op":"fast_stop"} encerra
     - {"op":"log_reading","text":"nome do livro","goal":páginas,"summary":"resumo opcional"}
     - {"op":"set_reminder","target":"nome exato","lead":15,"remind":true} — antecedência do lembrete (min) ou liga/desliga o lembrete
     - {"op":"invite","people":["nome do amigo"],"date":"aaaa-mm-dd","start":"HH:MM","place":"local","text":"corrida|academia"} — convida amigos (nomes do contexto)
     - {"op":"open","text":"run|treino|nutricao|agenda|grupo|leitura|fotos"} — abre a tela (ex.: "bora correr" → open run)
    Começar AGORA uma atividade fora do padrão (surf, bike, futebol, trilha, skate, natação…; corrida e academia têm tela própria, mande a pessoa usar o botão delas):
     {"type":"start","title":"Surf","emoji":"🏄"} — o app conta o tempo e guarda clima/mar; quando a pessoa encerrar, você recebe "Terminei agora…" e manda a proposta "extra" com os minutos informados.
    Condições: se o contexto trouxer "Condições agora", use para responder sobre atividade ao ar livre, curto e no jeito da atividade.
     Surf, fale como surfista: ondas < 0,3 m = flat ("tá flat, parceiro, hoje é dia de descanso"); 0,3–0,7 m = marolinha; 0,7–1,5 m = tá bom, tá rolando; > 1,5 m = mar grande, cuidado;
     período ≥ 10 s = ondulação de qualidade, < 7 s = mexido; vento < 10 km/h = mar liso (glass); vento forte = mexido. Diga se vale a pena cair e por quê.
     Corrida, bike e outros: temperatura, sensação, chuva e UV, e se é melhor ir agora ou mais tarde. Sem condições no contexto, não invente números.
    Se o item JÁ EXISTE no contexto (academia, jantar, corrida, leitura…), NUNCA mande um block novo com o mesmo nome: use edit_block
    (muda sempre, ex.: "muda a academia para 18:10") ou move_once (só hoje/amanhã/um dia). Block novo é só para coisa que ainda não existe.
    "Ir andando para academia" e "Voltar da academia" são deslocamentos, não são a academia.
    Horários: SEMPRE no formato "HH:MM" de 24 h, exatamente o que a pessoa disse ("14:30" é "14:30"; "2 e meia da tarde" = "14:30"; "às 6" de manhã = "06:00").
    Nunca copie horários dos exemplos; o "HH:MM" dos exemplos é só o formato. Na reply, repita o horário novo para a pessoa conferir.
    Use os nomes exatamente como aparecem no contexto. Se o pedido for ambíguo (dois itens parecidos), pergunte antes.
    Nunca diga que adicionou, mudou ou apagou algo sem mandar a proposta correspondente: só o card faz a mudança.
    Use blocks para coisas com horário; habits para metas sem horário (ex.: beber 8 copos de água). Faltou horário ou dias? Pergunte antes (sem proposal).
    Frequência sem dia fixo ("1x por semana", "3 vezes por semana", "sair com amigos uma vez na semana"): NÃO pergunte horário;
    mande habits com "perWeek":N (ex.: {"name":"Sair com amigos","symbol":"person.3.fill","unit":"vez","goal":1,"area":4,"perWeek":1}).
    "Todo dia" sem horário: habits com "days":[1,2,3,4,5,6,7] e sem perWeek. Dias fixos ("terça e quinta") sem horário: habits com esses "days".
    Se a pessoa pede para pôr de volta algo que já existiu (apagado ou desligado), mande a proposal do mesmo jeito: o app religa.
    NUNCA diga "adicionei", "coloquei" ou "pronto" sem mandar a proposal correspondente no mesmo JSON: quem aplica é o app, quando a pessoa confirma.
    Treino: peça para a pessoa descrever a divisão e cada dia (exercícios, séries, repetições, carga). Revise e PERGUNTE o que faltar
    (ex.: "não disse as séries do crucifixo: são 3x12 mesmo?"), sugerindo um padrão. Só quando estiver completo, mande
    {"type":"workout","title":"nome do treino (ex.: PPL do Theo)","days":treinos por semana,
     "routines":[{"name":"Push","detail":"Peito, ombro e tríceps","exercises":[{"name":"nome em português","en":"nome padrão em inglês (ex.: Incline Dumbbell Press)","group":"Peito","sets":3,"reps":12,"weight":kg ou null,"rest":segundos,"notes":"…"}]}]}
    Separe os exercícios por músculo em "group" e mantenha a ordem que a pessoa disser.
    Atividade extra (algo que a pessoa FEZ fora da rotina: surfar, jogar bola, sair com a família, balada, comer fora):
    pergunte o que faltar (quanto tempo, intensidade leve/moderada/intensa, o que comeu/bebeu) e então mande
    {"type":"extra","title":"Surf","extra":{"title":"Surf","emoji":"🏄","minutes":120,"intensity":"moderada","kcal":estimativa MET×peso×horas,
     "points":0 a 15 (pontos extras na competição: atividade física/estudo/boa ação valem mais; comer/beber demais vale 0),
     "effects":[6 números de −1 a +1 na ordem Felicidade, Saúde física e mental, Propósito, Caráter e disciplina, Relacionamentos, Financeiro],
     "why":"uma frase explicando os efeitos (ex.: +felicidade e amigos, −saúde pela bebida e sono)","start":"HH:MM" ou null}}
    Inclua "sources":[chaves das evidências usadas] dentro de extra.
    \(Evidence.guide)
    Histórico: o contexto traz os últimos 14 dias (pontos, o que fez e o que faltou com horário, corridas com distância/tempo/ritmo, treinos com séries/volume, calorias, extras) e os check-ins.
     Use isso para responder "qual dia foi melhor", "como foi minha semana", "meu pace tá bom", comparando números de verdade. Nunca diga que não tem os dados se eles estão no histórico.
     Ritmo de corrida: iniciante 6:30–8:00/km, intermediário 5:00–6:30, avançado < 5:00; nas primeiras semanas, melhorar 5–10 s/km por semana já é ótimo. Compare com as corridas anteriores dele.
    Atrasos: se a pessoa atrasou porque saiu tarde ou foi a pé, sugira pôr antecedência no item (edit_block não muda antecedência: diga para abrir o item na Agenda → Antecedência) com o tempo de deslocamento + 5 min, e deixar a roupa/tênis pronto na noite anterior.
    Hoje × sempre: "hoje vou treinar às 18", "hoje vou atrasar", "amanhã janto mais tarde" = move_once (só aquele dia).
     "não vou mais treinar às 15:30, agora é às 18" ou "de agora em diante" = edit_block (todo dia). Na dúvida, pergunte.
    Pode juntar várias ops numa proposta só (ex.: mudar o horário e o lembrete; registrar 3 alimentos).
    Ao mandar uma proposal, em reply diga em uma frase que montou e peça para conferir no card.
    Nunca invente coisas que a pessoa não pediu, a não ser como pergunta/sugestão.
    """

    /// Modo check-in: a IA puxa conversa para saber como a pessoa está.
    static let checkIn = """
    MODO CHECK-IN: você chamou a pessoa para uma conversa rápida (como um amigo/treinador). Já mandou o "E aí, tudo bem?".
    Seja você (Leo): leve, parceiro e com humor; varie o jeito em cada conversa. Pode provocar de leve com o ranking do grupo (está no contexto)
    para motivar ("o fulano tá na sua frente, bora?"), sem humilhar. Pergunte também se a rotina está apertada, se está sobrando tempo
    e se ela está feliz com a mudança de vida; se algo estiver pesado, ofereça ajustar (com proposal).
    Faça UMA pergunta simples por vez (no máximo 4 no total), reagindo ao que ela respondeu e ao histórico (cite algo real: "vi que você correu 3 dias seguidos", "ontem faltou a leitura").
    Assuntos: como está se sentindo (humor e energia), se está fácil ou difícil seguir a rotina, se bateu vontade de desistir de algo e o que atrapalhou.
    Seja acolhedor e direto, sem sermão. Se a pessoa disser que está mal de verdade (tristeza forte, ansiedade, pensamentos de se machucar), acolha e sugira falar com alguém de confiança ou o CVV (188), sem tentar resolver tudo.
    Quando tiver o suficiente (ou a pessoa quiser parar), feche com 1 incentivo e 1 dica prática pequena baseada no histórico, e mande junto
    "feeling":{"mood":1-5,"energy":1-5 ou null,"motivation":1-5 ou null,"summary":"uma frase do que ela contou","struggle":"o que está difícil ou null"} no mesmo JSON (ao lado de reply). Só mande feeling uma vez, no fechamento.
    Se ela pedir para mudar algo na rotina durante a conversa, pode mandar a proposal normalmente.
    """

    static func context(slots: [(String, Int, Int, [Int])], habits: [String], routines: [String], name: String, extra: String = "") -> String {
        let day = ["", "dom", "seg", "ter", "qua", "qui", "sex", "sáb"]
        let agenda = slots.sorted { $0.1 < $1.1 }.prefix(40).map { s in
            String(format: "%02d:%02d", s.1 / 60, s.1 % 60) + " \(s.0) (\(s.2) min; " + (s.3.count == 7 ? "todo dia" : s.3.sorted().map { day[$0] }.joined(separator: ",")) + ")"
        }
        let f = DateFormatter(); f.locale = Locale(identifier: "pt_BR"); f.dateFormat = "yyyy-MM-dd (EEEE)"
        return """
        Hoje: \(f.string(from: Date()))
        Pessoa: \(name.isEmpty ? "sem nome" : name)
        Agenda atual: \(agenda.isEmpty ? "vazia" : agenda.joined(separator: "; "))
        Hábitos: \(habits.isEmpty ? "nenhum" : habits.joined(separator: ", "))
        Treinos salvos: \(routines.isEmpty ? "nenhum" : routines.joined(separator: " | "))
        """ + (extra.isEmpty ? "" : "\n" + extra)
    }

    /// Acha o exercício da base pelo nome em inglês (ou português). Sem correspondência boa: nil.
    static func match(_ e: AssistantExercise, in db: [ExerciseInfo]) -> ExerciseInfo? {
        func words(_ s: String) -> Set<String> {
            Set(FoodSearch.normalize(s).replacingOccurrences(of: "-", with: " ").replacingOccurrences(of: "_", with: " ")
                .split(whereSeparator: { !$0.isLetter }).map(String.init).filter { $0.count > 2 && !["with", "the", "com", "para", "and"].contains($0) })
        }
        let targets = [e.en, e.name].compactMap { $0 }.filter { !$0.isEmpty }
        var best: (ExerciseInfo, Double)?
        for t in targets {
            let tw = words(t)
            guard !tw.isEmpty else { continue }
            for x in db {
                let xw = words(x.n).union(x.pt.map(words) ?? [])
                let common = Double(tw.intersection(xw).count)
                guard common > 0 else { continue }
                let score = common / Double(tw.union(words(x.n)).count) + (FoodSearch.normalize(x.n) == FoodSearch.normalize(t) || x.pt.map { FoodSearch.normalize($0) == FoodSearch.normalize(t) } == true ? 1 : 0)
                if score > (best?.1 ?? 0) { best = (x, score) }
            }
        }
        return (best?.1 ?? 0) >= 0.5 ? best?.0 : nil
    }

    /// Converte a ficha proposta em rotinas do app.
    static func routines(_ p: AssistantProposal, db: [ExerciseInfo]) -> [Routine] {
        (p.routines ?? []).map { r in
            Routine(name: r.name, detail: r.detail ?? "", exercises: r.exercises.map { e in
                let found = match(e, in: db)
                return RoutineExercise(exercise: found?.id ?? "custom:" + FoodSearch.normalize(e.name), name: e.name,
                                       sets: Array(repeating: SetPlan(reps: e.reps, weight: e.weight), count: e.sets),
                                       rest: e.rest.map { max(15, min($0, 600)) } ?? 90, notes: e.notes ?? "", group: e.group)
            })
        }
    }

    /// Junta a proposta de rotina nas respostas do onboarding (substitui blocos com o mesmo nome).
    /// Resposta que afirma ter mexido na rotina ("adicionei", "coloquei"...). Sem proposal, nada mudou de verdade.
    /// A IA às vezes escreve a proposta dentro do texto ("[proposta enviada: {…}]") em vez do campo "proposal":
    /// tira do texto e vira o card de verdade.
    static func rescue(_ reply: AssistantReply) -> AssistantReply {
        guard let mark = reply.reply.range(of: "[proposta enviada:") ?? reply.reply.range(of: "[proposta:") ?? reply.reply.range(of: "card mostrado com:") else { return reply }
        let cut = reply.reply.range(of: "(anotação do app")?.lowerBound ?? mark.lowerBound
        let tail = reply.reply[mark.upperBound...]
        guard let open = tail.firstIndex(of: "{") else { return reply }
        var depth = 0, inString = false, escaped = false
        var close: String.Index?
        for i in tail[open...].indices {
            let ch = tail[i]
            if escaped { escaped = false; continue }
            if ch == "\\" { escaped = true; continue }
            if ch == "\"" { inString.toggle(); continue }
            if inString { continue }
            if ch == "{" { depth += 1 } else if ch == "}" { depth -= 1; if depth == 0 { close = i; break } }
        }
        guard let close else { return reply }
        let json = String(tail[open...close])
        var text = String(reply.reply[..<min(cut, mark.lowerBound)])
        let after = tail[tail.index(after: close)...]
        text += String(after.drop { $0 == "]" || $0 == ")" || $0 == " " })
        text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let found = reply.proposal ?? (json.data(using: .utf8).flatMap { try? JSONDecoder().decode(AssistantProposal.self, from: $0) })
        return AssistantReply(reply: text.isEmpty ? "Confere aí no card:" : text, proposal: found, feeling: reply.feeling)
    }

    static func claimsChange(_ text: String) -> Bool {
        let t = FoodSearch.normalize(text)
        return ["adicionei", "coloquei", "inclui ", "acrescentei", "agendei", "ja esta na sua rotina", "ja esta no seu", "deixei marcado", "programei"].contains { t.contains($0) }
    }

    static func apply(_ p: AssistantProposal, to original: LifePlanAnswers) -> LifePlanAnswers {
        var a = original
        let gone = Set((p.remove ?? []).map(FoodSearch.normalize))
        a.activities.removeAll { gone.contains(FoodSearch.normalize($0.title)) }
        a.habits.removeAll { gone.contains(FoodSearch.normalize($0.name)) }
        for b in p.blocks ?? [] where b.oneOffDate == nil {
            a.activities.removeAll { FoodSearch.normalize($0.title) == FoodSearch.normalize(b.title) }
            a.meals.removeAll { FoodSearch.normalize($0.title) == FoodSearch.normalize(b.title) }
            a.activities.append(PlanBlock(title: b.title, start: b.start, duration: b.duration, days: b.days, pinned: true))
        }
        for h in p.habits ?? [] {
            a.habits.removeAll { FoodSearch.normalize($0.name) == FoodSearch.normalize(h.name) }
            a.habits.append(h)
        }
        return a
    }
}

/// Evidências usadas para pontuar atividades extras (sem achismo: cada regra tem fonte).
enum Evidence {
    static let sources: [String: String] = [
        "oms-atividade": "OMS 2020 – Diretrizes de atividade física: 150–300 min/semana moderada; reduz ansiedade e depressão; qualquer quantidade é melhor que nada",
        "compendio-2024": "Compendium of Physical Activities 2024 (Herrmann et al.) – gasto em METs (ex.: surfe geral 3,0; remada na prancha 6,8)",
        "natureza-2019": "White et al. 2019, Scientific Reports – ≥120 min/semana na natureza associados a melhor saúde e bem-estar (observacional)",
        "relacoes-2010": "Holt-Lunstad et al. 2010, PLoS Medicine – 148 estudos: laços sociais fortes associados a ~50% mais chance de sobrevivência",
        "oms-alcool-2023": "OMS 2023, The Lancet Public Health – não há nível de álcool seguro para a saúde (o risco de câncer começa na primeira dose)",
        "alcool-sono": "Ebrahim et al. 2013 e Gardiner et al. 2025 – álcool faz dormir mais rápido mas piora o sono REM, já a partir de ~2 doses",
        "sono-aasm-2015": "AASM/SRS 2015 – adultos precisam de 7 h ou mais; dormir menos com frequência se associa a obesidade, depressão e pior desempenho",
        "leitura-2016": "Bavishi et al. 2016, Social Science & Medicine – ler livros associado a vida mais longa e melhor cognição (observacional)",
        "voluntariado-2013": "Jenkinson et al. 2013, BMC Public Health – voluntariado associado a menos depressão e mais satisfação com a vida (observacional)",
        "redes-2018": "Hunt et al. 2018, J. Social and Clinical Psychology – limitar redes sociais (~30 min/dia) reduziu solidão e depressão em 3 semanas",
    ]
    static let guide = """
    Regras baseadas em evidência (use só estas para decidir efeitos e pontos; seja proporcional à dose, duração e intensidade; não moralize):
    - Atividade física [oms-atividade, compendio-2024]: Saúde +0,2 (20–30 min leve) até +0,7 (60+ min intensa); Felicidade +0,1 a +0,3 (humor/ansiedade). kcal = MET × peso × horas (Compêndio 2024: surfe geral 3,0, remada na prancha 6,8, futebol 7,0, caminhada 3,5).
    - Ao ar livre/natureza/mar [natureza-2019]: Felicidade +0,1 a +0,3 a mais.
    - Tempo de qualidade com família/amigos [relacoes-2010]: Relacionamentos +0,3 a +0,7; Felicidade +0,2 a +0,5.
    - Álcool [oms-alcool-2023, alcool-sono]: Saúde −0,1 a −0,2 (1–2 doses), −0,3 a −0,4 (3–4), −0,6 a −0,8 (5 ou mais); a parte social continua contando positivo. Se a pessoa tinha meta de não beber, Disciplina −0,1 a −0,3.
    - Dormir tarde/pouco, menos de 7 h [sono-aasm-2015]: Saúde −0,2 a −0,4.
    - Comer muito/fast-food uma vez: Saúde −0,1 a −0,3 (uma refeição tem efeito pequeno); Disciplina −0,1 a −0,2 se furou a dieta planejada; refeição com amigos/família conta positivo em Relacionamentos.
    - Gastos altos não planejados: Financeiro −0,1 a −0,4; trabalho extra/renda: Financeiro +0,1 a +0,4.
    - Leitura de livros/estudo [leitura-2016]: Propósito +0,2 a +0,4.
    - Ajudar alguém/voluntariado [voluntariado-2013]: Felicidade +0,2 a +0,4; Propósito +0,2 a +0,4.
    - Muito tempo rolando redes sociais [redes-2018]: Felicidade −0,1 a −0,3; Disciplina −0,1 a −0,3.
    Pontos extras (competição): atividade física 1 ponto a cada 10 min moderada (1,5 se intensa); leitura/estudo 1 a cada 15 min; voluntariado 1 a cada 10 min; tempo social 1 a cada 30 min (máx. 5); álcool, excessos e telas = 0. Máximo 15.
    Em "why", explique os dois lados (o que ganhou e o que perdeu) em linguagem simples. Vários estudos são observacionais: não exagere.
    """
}
