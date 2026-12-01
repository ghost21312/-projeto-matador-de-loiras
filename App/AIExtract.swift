import Foundation

/// Transforma uma resposta aberta do onboarding (trabalho, estudo, fim de semana…) em dados da ficha.
struct SectionResult: Decodable, Equatable {
    var blocks: [PlanBlock] = []
    var goal: String?
    var habits: [HabitChoice] = []
    enum CodingKeys: String, CodingKey { case blocks, goal, habits }
    init() {}
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        blocks = (try? c.decodeIfPresent([PlanBlock].self, forKey: .blocks)) ?? []
        goal = try? c.decodeIfPresent(String.self, forKey: .goal)
        habits = (try? c.decodeIfPresent([HabitChoice].self, forKey: .habits)) ?? []
    }
}

enum AIExtract {
    static func prompt(_ topic: String) -> String {
        """
        Você organiza respostas de uma pessoa para a ficha de um app de rotina (português do Brasil).
        Tema desta resposta: \(topic).
        Extraia só o que a pessoa disse. Não invente horários, lugares nem números: se não foram ditos, deixe de fora.
        Responda apenas com JSON:
        {"blocks":[{"title":"nome curto da atividade","start":minutos desde 00:00,"duration":minutos,"days":[1 = domingo … 7 = sábado]}],
         "goal":"o que a pessoa quer melhorar, em uma frase curta e objetiva, ou null",
         "habits":[{"name":"hábito diário mensurável ligado ao que ela quer","symbol":"nome de SF Symbol","unit":"vez|min|páginas|blocos de 1 h","goal":número por dia,"area":0 a 5,"days":[...],"limit":false}]}
        Áreas: 0 Felicidade, 1 Saúde, 2 Propósito/carreira/estudo, 3 Disciplina, 4 Relacionamentos, 5 Financeiro.
        No máximo 4 blocos e 3 hábitos. Títulos curtos, sem frases motivacionais.
        """
    }
    static func run(topic: String, text: String, model: String?) async throws -> SectionResult {
        let raw = try await Gemini.generate(model: model, system: prompt(topic), turns: [.init(role: "user", text: text)])
        guard let result = try? JSONDecoder().decode(SectionResult.self, from: Gemini.cleanJSON(raw)) else { throw Gemini.Failure.invalid }
        var clean = result
        clean.blocks = result.blocks.filter { (0..<1440).contains($0.start) && (5...720).contains($0.duration) && !$0.title.isEmpty }.prefix(4).map { $0 }
        clean.habits = Array(result.habits.prefix(3))
        return clean
    }
}
