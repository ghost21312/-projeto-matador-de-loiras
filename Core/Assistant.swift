import Foundation

// MARK: - Assistente (chat): adicionar coisas na rotina e montar treino personalizado

struct AssistantBlock: Codable, Equatable {
    var title: String
    var start: Int
    var duration: Int
    var days: [Int]
    var alarm: Bool?
    var emoji: String?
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
}

struct AssistantReply: Decodable, Equatable {
    var reply: String
    var proposal: AssistantProposal?
    enum CodingKeys: String, CodingKey { case reply, proposal }
    init(reply: String, proposal: AssistantProposal?) { self.reply = reply; self.proposal = proposal }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        reply = (try? c.decode(String.self, forKey: .reply)) ?? ""
        var p = try? c.decodeIfPresent(AssistantProposal.self, forKey: .proposal)
        if var x = p {
            x.blocks = x.blocks?.filter { !$0.title.isEmpty && (0..<1440).contains($0.start) && (5...720).contains($0.duration) }
                .map { var b = $0; b.days = Array(Set(b.days.filter { (1...7).contains($0) })).sorted(); if b.days.isEmpty { b.days = Array(1...7) }; return b }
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
            p = empty ? nil : x
        }
        proposal = p
    }
}

enum Assistant {
    static let system = """
    Você é o assistente do app MDL (rotina, hábitos e treino), em português do Brasil, informal e direto (frases curtas).
    Você ajuda a: (1) adicionar ou mudar coisas na rotina/agenda (ex.: correr todo dia às 6:30), (2) montar o treino de academia personalizado da pessoa.
    Sempre responda só com JSON: {"reply":"sua mensagem","proposal":null ou objeto}.
    Rotina: quando souber o que, que horas e quais dias, mande
    {"type":"routine","title":"resumo curto","blocks":[{"title":"Corrida","start":minutos desde 00:00,"duration":minutos,"days":[1=domingo … 7=sábado],"alarm":true|false,"emoji":"🏃"}],
     "habits":[{"name":"...","symbol":"SF Symbol","unit":"vez|copos|min|páginas","goal":número,"area":0-5,"days":[...],"limit":false}]}
    Use blocks para coisas com horário; habits para metas sem horário (ex.: beber 8 copos de água). Faltou horário ou dias? Pergunte antes (sem proposal).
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
     "why":"uma frase explicando os efeitos (ex.: +felicidade e amigos, −saúde pela bebida e sono)","start":minutos desde 00:00 ou null}}
    Seja justo e realista: coisas boas têm efeitos positivos moderados (0,2 a 0,8); excessos (álcool, comer muito, dormir tarde) tiram de Saúde e às vezes de Disciplina/Financeiro.
    Ao mandar uma proposal, em reply diga em uma frase que montou e peça para conferir no card.
    Nunca invente coisas que a pessoa não pediu, a não ser como pergunta/sugestão.
    """

    static func context(slots: [(String, Int, Int, [Int])], habits: [String], routines: [String], name: String) -> String {
        let day = ["", "dom", "seg", "ter", "qua", "qui", "sex", "sáb"]
        let agenda = slots.sorted { $0.1 < $1.1 }.prefix(40).map { s in
            String(format: "%02d:%02d", s.1 / 60, s.1 % 60) + " \(s.0) (\(s.2) min; " + (s.3.count == 7 ? "todo dia" : s.3.sorted().map { day[$0] }.joined(separator: ",")) + ")"
        }
        return """
        Pessoa: \(name.isEmpty ? "sem nome" : name)
        Agenda atual: \(agenda.isEmpty ? "vazia" : agenda.joined(separator: "; "))
        Hábitos: \(habits.isEmpty ? "nenhum" : habits.joined(separator: ", "))
        Treinos salvos: \(routines.isEmpty ? "nenhum" : routines.joined(separator: ", "))
        """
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
    static func apply(_ p: AssistantProposal, to original: LifePlanAnswers) -> LifePlanAnswers {
        var a = original
        for b in p.blocks ?? [] {
            a.activities.removeAll { FoodSearch.normalize($0.title) == FoodSearch.normalize(b.title) }
            a.meals.removeAll { FoodSearch.normalize($0.title) == FoodSearch.normalize(b.title) }
            a.activities.append(PlanBlock(title: b.title, start: b.start, duration: b.duration, days: b.days))
        }
        for h in p.habits ?? [] {
            a.habits.removeAll { FoodSearch.normalize($0.name) == FoodSearch.normalize(h.name) }
            a.habits.append(h)
        }
        return a
    }
}
