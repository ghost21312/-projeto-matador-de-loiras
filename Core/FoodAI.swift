import Foundation

// MARK: - Comida pela IA (foto do prato ou texto) e histórico próprio

/// Item identificado pela IA. Valores nutricionais por 100 g (ou 100 ml).
struct AIFood: Codable, Equatable, Identifiable {
    var id = UUID()
    var name: String
    /// Quantidade estimada no prato/copo, em g (ou ml se `liquid`).
    var grams: Double
    var liquid: Bool
    var kcal: Double
    var protein: Double
    var carbs: Double
    var fat: Double
    var fiber: Double?
    var sugar: Double?
    var saturated: Double?
    /// mg por 100 g.
    var sodium: Double?
    /// Medidas caseiras úteis (ex.: "copo Stanley 473 ml").
    var measures: [FoodMeasure]
    /// Como a quantidade foi estimada (ex.: "≈ 4 colheres de servir").
    var basis: String?

    enum CodingKeys: String, CodingKey { case name, grams, liquid, kcal, protein, carbs, fat, fiber, sugar, saturated, sodium, measures, basis }
    init(name: String, grams: Double, liquid: Bool = false, kcal: Double, protein: Double, carbs: Double, fat: Double,
         fiber: Double? = nil, sugar: Double? = nil, saturated: Double? = nil, sodium: Double? = nil, measures: [FoodMeasure] = [], basis: String? = nil) {
        self.name = name; self.grams = grams; self.liquid = liquid; self.kcal = kcal; self.protein = protein; self.carbs = carbs; self.fat = fat
        self.fiber = fiber; self.sugar = sugar; self.saturated = saturated; self.sodium = sodium; self.measures = measures; self.basis = basis
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func num(_ k: CodingKeys) -> Double? {
            if let d = try? c.decode(Double.self, forKey: k) { return d }
            if let s = try? c.decode(String.self, forKey: k) { return Double(s.replacingOccurrences(of: ",", with: ".").filter { "0123456789.".contains($0) }) }
            return nil
        }
        name = (try? c.decode(String.self, forKey: .name))?.trimmingCharacters(in: .whitespaces) ?? ""
        grams = num(.grams) ?? 100
        liquid = (try? c.decode(Bool.self, forKey: .liquid)) ?? false
        kcal = num(.kcal) ?? 0; protein = num(.protein) ?? 0; carbs = num(.carbs) ?? 0; fat = num(.fat) ?? 0
        fiber = num(.fiber); sugar = num(.sugar); saturated = num(.saturated); sodium = num(.sodium)
        measures = ((try? c.decode([FoodMeasure].self, forKey: .measures)) ?? []).filter { !$0.n.isEmpty && $0.g > 0 && $0.g <= 3000 }
        basis = try? c.decode(String.self, forKey: .basis)
    }
    /// Valores coerentes: macros não negativos, kcal até 900/100 g, quantidade até 3 kg.
    var sane: Bool {
        !name.isEmpty && (0...900).contains(kcal) && [protein, carbs, fat].allSatisfy { (0...100).contains($0) }
            && protein + carbs + fat <= 101 && (1...3000).contains(grams)
    }
    /// Converte para o formato da base (por 100 g), com as medidas caseiras.
    var item: FoodItem {
        FoodItem(id: -10, n: name, c: liquid ? "Bebidas (IA)" : "IA", k: kcal, p: protein, cb: carbs, f: fat, fb: fiber, m: measures,
                 su: sugar, sf: saturated, na: sodium)
    }
    func scaled(_ v: Double?) -> Double { (v ?? 0) * grams / 100 }
}

struct AIMealResult: Decodable, Equatable {
    /// Resumo em uma ou duas frases do que foi visto/entendido.
    var summary: String
    var items: [AIFood]
    enum CodingKeys: String, CodingKey { case summary, items }
    init(summary: String, items: [AIFood]) { self.summary = summary; self.items = items }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        summary = (try? c.decode(String.self, forKey: .summary)) ?? ""
        items = ((try? c.decode([AIFood].self, forKey: .items)) ?? []).filter(\.sane).prefix(15).map { $0 }
    }
    var kcal: Double { items.reduce(0) { $0 + $1.scaled($1.kcal) } }
}

enum FoodAI {
    /// Instruções para a IA. Valores de referência: TACO/IBGE (Brasil); medidas visuais por objetos conhecidos.
    static let system = """
    Você é nutricionista brasileiro e estima refeições para um app de contagem de calorias. Responda só com JSON:
    {"summary":"1–2 frases dizendo o que você identificou e as quantidades",
     "items":[{"name":"nome comum em português, específico (ex.: \\"Arroz branco cozido\\", \\"Peito de frango grelhado\\", \\"Café com leite integral sem açúcar\\")",
       "grams":quantidade estimada em g (ou ml se líquido),"liquid":true|false,
       "kcal":kcal por 100 g,"protein":g/100 g,"carbs":g/100 g,"fat":g/100 g,"fiber":g/100 g,"sugar":g/100 g,"saturated":g/100 g,"sodium":mg/100 g,
       "measures":[{"n":"medida caseira","g":gramas ou ml}],
       "basis":"como estimou a quantidade, curto"}]}
    Regras:
    - Valores por 100 g de alimento PRONTO como está (cozido, grelhado, frito), preferindo a Tabela TACO/IBGE; para produtos de marca use o rótulo usual.
    - Separe cada alimento do prato num item. Inclua o que é fácil de esquecer: óleo/azeite por cima, manteiga, molhos, farofa, açúcar no café.
    - Quantidade pela foto: use referências (prato raso ≈ 26 cm, garfo ≈ 19 cm, colher de servir de arroz ≈ 45 g, concha de feijão ≈ 140 g,
      bife médio ≈ 100–120 g, filé de frango médio ≈ 120 g, ovo ≈ 50 g, pão francês 50 g, fatia de pão de forma 25 g, rodela de linguiça ≈ 12 g).
      Avalie altura/espessura da porção, não só a área. Carnes: estime pelo tamanho comparado ao prato e à espessura; diga no basis.
    - Texto: respeite números e medidas que a pessoa disser (\"300 g de arroz\", \"uma colher cheia\", \"3 rodelas\", \"um fio de azeite\" ≈ 5 ml).
    - Bebidas: liquid=true, grams em ml. Copos: americano 190 ml, copo comum 250 ml, xícara de café 50 ml, xícara de chá 200 ml, caneca 300 ml,
      copo Stanley pequeno 473 ml, copo Stanley Quencher 887 ml, garrafa Stanley 1,18 L.
    - Se a pessoa só disser o nome (ex.: \"café com leite\"), devolva 1 item com uma porção típica e 4–6 measures úteis (ex.: 50 ml, xícara, caneca, copo, copo Stanley).
    - Se houver uma correção da pessoa, ela manda: troque o alimento/quantidade como ela disse e mantenha o resto.
    - Sem texto fora do JSON. Se não for comida, items vazio e summary explicando.
    """

    static func request(description: String?, correction: String?, previous: AIMealResult?) -> String {
        var parts: [String] = []
        if let description, !description.isEmpty { parts.append("Descrição da pessoa: \(description)") }
        if let previous, let data = try? JSONEncoder().encode(previous.items.map(Plain.init)), let json = String(data: data, encoding: .utf8) {
            parts.append("Sua análise anterior: \(previous.summary)\nItens: \(json)")
        }
        if let correction, !correction.isEmpty { parts.append("Correção da pessoa (prioridade): \(correction)") }
        if parts.isEmpty { parts.append("Analise a foto da refeição.") }
        return parts.joined(separator: "\n\n")
    }
    /// Versão enxuta para reenviar à IA.
    private struct Plain: Encodable {
        var name: String; var grams: Double; var liquid: Bool; var kcal: Double; var protein: Double; var carbs: Double; var fat: Double
        init(_ f: AIFood) { name = f.name; grams = f.grams; liquid = f.liquid; kcal = f.kcal; protein = f.protein; carbs = f.carbs; fat = f.fat }
    }

    /// Alimentos já gerados pela IA que batem com a busca (para não chamar a IA de novo).
    static func saved(_ query: String, in foods: [FoodItem]) -> [FoodItem] {
        FoodSearch.search(query, in: foods, limit: 10)
    }
    /// Junta/atualiza no histórico pelo nome.
    static func remember(_ item: FoodItem, in list: [FoodItem]) -> [FoodItem] {
        var out = list.filter { FoodSearch.normalize($0.n) != FoodSearch.normalize(item.n) }
        out.insert(item, at: 0)
        return Array(out.prefix(300))
    }
}
