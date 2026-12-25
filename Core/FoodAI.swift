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
    /// Aviso do app depois de conferir (valores trocados pela TACO, porção fora do comum…).
    var note: String? = nil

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
      Estime o tamanho MAIS PROVÁVEL, sem arredondar para baixo (subestimar atrapalha a dieta). Filé de frango grelhado comum = 100–130 g (≈ 32 g de proteína/100 g).
    - Nunca use valores de alimento cru para algo pronto. Proteína por 100 g de carne pronta raramente passa de 35 g.
    - Texto: respeite números e medidas que a pessoa disser (\"300 g de arroz\", \"uma colher cheia\", \"3 rodelas\", \"um fio de azeite\" ≈ 5 ml).
    - Bebidas: liquid=true, grams em ml. Copos: americano 190 ml, copo comum/médio 240 ml, xícara de café 50 ml, xícara de chá 200 ml, caneca 300 ml,
      copo Stanley pequeno 473 ml, copo Stanley médio (Quencher 887 ml), copo Stanley GRANDE padrão (Quencher 40 oz) 1,18 L. "Meio copo" = metade do volume.
    - Café com leite = ~metade café, metade leite (integral sem açúcar ≈ 32 kcal/100 ml; P 1,6; C 2,4; G 1,6). Pingado ≈ 80% café. Café preto ≈ 2 kcal/100 ml.
      Açúcar: colher de chá 5 g (20 kcal), colher de sopa 12 g. Achocolatado (Nescau/Toddy): colher de sopa ≈ 10 g (porção do rótulo 20 g ≈ 2 colheres) ≈ 380 kcal/100 g.
    - Leite integral ≈ 60 kcal/100 ml (P 3,1; C 4,6; G 3,2); desnatado ≈ 35. Fatia de pão de forma 25 g (≈ 63 kcal). Pão francês 50 g (≈ 150 kcal).
    - Porções comuns quando a pessoa não diz o tamanho: banana prata média 70 g sem casca (≈ 70 kcal), nanica 90 g; maçã 130 g; laranja 150 g;
      ovo 50 g; pão de queijo médio 30 g; coxinha média 80–100 g; fatia de pizza grande 110 g; colher de sopa de arroz 25 g, colher de servir 45 g;
      concha de feijão 140 g; bife/filé de frango, bife bovino ou de porco 100–120 g pronto. Item vago ("bife", "bife de frango") = tamanho médio.
    - Proteína: carne pronta tem 25–33 g/100 g. Um bife/filé médio dá 28–40 g de proteína; se a foto mostrar mais carne, estime o que está na foto.
    - Bebida alcoólica: kcal por 100 ml INCLUINDO o álcool (7 kcal/g): cerveja ≈ 43, vinho ≈ 85, destilado ≈ 230, caipirinha ≈ 150–200. Os macros não fecham as kcal, é normal.
      Tamanhos: cerveja sem tamanho = lata 350 ml; long neck 355 ml; garrafa 600 ml; chope/tulipa 300 ml; taça de vinho 150 ml; dose 50 ml.
    - Óleo e azeite: colher de sopa = 13 g (115 kcal); colher de chá = 4,5 g; "fio" = 4 g. Arroz e feijão feitos em casa levam óleo: arroz ≈ 150 kcal/100 g, feijão temperado ≈ 95–100.
    - Valores SEMPRE por 100 g (ou 100 ml), nunca da porção inteira: pizza ≈ 260 kcal/100 g, mesmo se a pessoa comeu 400 g.
    - Confira antes de responder: kcal ≈ 4×proteína + 4×carboidrato + 9×gordura; a soma total faz sentido para aquela refeição?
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

// MARK: - Conferência dos números da IA (TACO, conta das calorias e porções fora do comum)
extension FoodAI {
    private static let stop: Set<String> = ["de", "do", "da", "dos", "das", "com", "e", "a", "o", "em", "ao", "na", "no", "ou", "tipo", "pedaco", "porcao"]
    /// Palavras que não mudam o alimento (a TACO não usa).
    private static let loose: Set<String> = ["branco", "simples", "medio", "media", "grande", "pequeno", "pequena", "bem", "passado", "fresco", "natural", "tradicional"]
    private static func words(_ name: String) -> [String] {
        var t = FoodSearch.normalize(name)
        // Sinônimos para o jeito da TACO escrever.
        for (a, b) in [("file de frango", "frango peito"), ("peito de frango", "frango peito"), ("filezinho de frango", "frango peito"), ("bife", "carne bovina"),
                       ("ovos", "ovo"), ("ovo cozido", "ovo galinha inteiro cozido"), ("arroz branco", "arroz tipo 1 cozido"), ("carne moida", "carne bovina moido"), ("ovo frito", "ovo galinha inteiro frito"), ("feijao carioca", "feijao carioca"), ("batata doce", "batata doce")] {
            t = t.replacingOccurrences(of: a, with: b)
        }
        return t.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init).filter { $0.count > 1 && !stop.contains($0) }
    }
    /// Estado/parte que muda muito as calorias: só vale se a pessoa (ou a IA) escreveu.
    private static let special: [String] = ["po", "condensado", "desidratado", "figado", "coracao", "moela", "bucho", "lingua", "rim", "miolo", "tutano", "pele",
                                            "seca", "seco", "charque", "salgada", "salgado", "conserva", "defumado", "defumada", "linguica", "salsicha", "empanado", "empanada", "milanesa", "tablete", "instantaneo", "concentrado"]
    private static let rawWords: Set<String> = ["cru", "crua"]
    /// Palavras da TACO que não mudam o alimento (não contam como "a mais").
    private static let tacoFiller: Set<String> = ["sem", "tipo", "galinha", "vaca", "bovina", "suina", "trigo", "fluido", "uht", "1", "2"]
    /// Alimento da TACO que é claramente o mesmo: todas as palavras importantes batem, nada de cru/pó/miúdo que não foi dito,
    /// e sem ambiguidade (dois candidatos igualmente bons com calorias diferentes = não troca nada).
    static func reference(for name: String, in table: [FoodItem]) -> FoodItem? {
        let all = words(name)
        let need = all.filter { !loose.contains($0) }
        guard need.count >= 2 else { return nil }
        let said = Set(all)
        let stems = need.map(FoodSearch.stem)
        let matching = table.filter { item in
            guard item.usable, item.p != nil else { return false }
            let n = FoodSearch.normalize(item.n)
            let parts = Set(n.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init))
            // Cada palavra importante casa com o início de uma palavra da TACO ("coxa" não casa com "sobrecoxa").
            guard stems.allSatisfy({ s in parts.contains { $0.hasPrefix(s) } }) else { return false }
            // O alimento em si (antes da 1ª vírgula) tem que ter sido dito: "frango frito" não vira "Coxinha de frango".
            let head = n.split(separator: ",").first.map { $0.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init) } ?? []
            var saidStems = Set(said.map(FoodSearch.stem))
            // Corte de boi dito ("patinho grelhado") já diz que é carne bovina.
            if !said.isDisjoint(with: ["patinho", "alcatra", "picanha", "maminha", "acem", "cupim", "costela", "fraldinha", "musculo", "lagarto", "contra"]) { saidStems.insert("carne") }
            guard head.filter({ !stop.contains($0) }).allSatisfy({ saidStems.contains(FoodSearch.stem($0)) }) else { return false }
            // "sem pele" é o padrão quando ninguém fala de pele; "com pele" dito não aceita "sem pele".
            if n.contains("com pele") && !said.contains("pele") { return false }
            if n.contains("sem pele") && said.contains("pele") && !said.contains("sem") { return false }
            return !special.contains { parts.contains($0) && !said.contains($0) && !(($0 == "pele") && n.contains("sem pele")) }
        }
        // Cru só sai se existe a versão pronta (batata doce crua × cozida); fruta crua é o normal.
        func isRaw(_ item: FoodItem) -> Bool { !rawWords.isDisjoint(with: FoodSearch.normalize(item.n).split(whereSeparator: { !$0.isLetter }).map(String.init)) }
        let saysRaw = !rawWords.isDisjoint(with: said)
        let hasReady = matching.contains { !isRaw($0) }
        let candidates = saysRaw ? matching : matching.filter { !(isRaw($0) && hasReady) }
        func extra(_ item: FoodItem) -> Int {
            FoodSearch.normalize(item.n).split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
                .filter { !said.contains($0) && !tacoFiller.contains($0) && !stop.contains($0) }.count
        }
        let ranked = candidates.sorted { (extra($0), $0.n.count) < (extra($1), $1.n.count) }
        guard let best = ranked.first else { return nil }
        // Vários igualmente prováveis com calorias bem diferentes (ex.: "bife" = vários cortes): não dá para saber qual é.
        let tied = ranked.filter { extra($0) == extra(best) }.compactMap(\.k)
        if let lo = tied.min(), let hi = tied.max(), hi - lo > max(10, lo * 0.10) { return nil }
        // Sobrou um só, mas com corte/parte de carne que ninguém disse (costela, cupim, coxa…): não dá para saber.
        let cuts: Set<String> = ["costela", "cupim", "acem", "alcatra", "picanha", "maminha", "fraldinha", "musculo", "patinho", "lagarto", "contra", "file", "coxa", "sobrecoxa",
                                 "asa", "peito", "lombo", "pernil", "bisteca", "paleta", "inteiro", "inteira", "jalo", "preto", "fradinho", "rajado", "roxinho", "carioca"]
        let bestParts = Set(FoodSearch.normalize(best.n).split(whereSeparator: { !$0.isLetter }).map(String.init))
        if !bestParts.intersection(cuts).subtracting(said).isEmpty && ranked.count > 1 && ranked.dropFirst().contains(where: { abs(($0.k ?? 0) - (best.k ?? 0)) > max(10, (best.k ?? 0) * 0.10) }) { return nil }
        return best
    }

    static func alcoholic(_ name: String) -> Bool {
        let n = FoodSearch.normalize(name)
        // Comida feita com bebida (carne ao vinho, bolo de rum) e cerveja sem álcool não contam.
        if ["sem alcool", "zero alcool", "0,0", "0.0", "ao vinho", "ao rum", "molho de", "bolo", "carne", "frango", "vinagre", "pizza", "vitamina", "suco", "milkshake", "sorvete"].contains(where: { n.contains($0) }) { return false }
        let words = Set(n.split(whereSeparator: { !$0.isLetter }).map { FoodSearch.stem(String($0)) })
        let names = ["cerveja", "chopp", "chope", "vinho", "espumante", "champanhe", "caipirinha", "caipiroska", "caipivodka", "vodka", "vodca", "gin", "gim", "whisky", "whiskey",
                     "uisque", "cachaca", "pinga", "rum", "tequila", "licor", "drink", "sake", "saque", "prosecco", "champagne", "sidra", "catuaba", "corote", "conhaque", "aperol", "spritz", "jagermeister", "sangria", "quentao",
                     "mojito", "margarita", "negroni", "ipa", "lager", "pilsen", "stout", "weiss", "heineken", "brahma", "skol", "budweiser", "stella", "corona", "amstel",
                     "spaten", "longneck", "smirnoff", "beats", "gintonica", "campari", "martini", "absolut"]
        return names.contains { words.contains(FoodSearch.stem($0)) } || ["cuba libre", "long neck", "moscow mule", "gin tonica", "batida de"].contains { n.contains($0) }
    }
    /// Confere cada item: valores por 100 g batem com a TACO? As calorias fecham com os macros? A porção é comum?
    static func checked(_ r: AIMealResult, table: [FoodItem], typedAmounts: Bool) -> AIMealResult {
        var out = r
        out.items = r.items.map { item in
            var x = item
            var notes: [String] = []
            var fromTaco = false
            if let ref = reference(for: x.name, in: table), let rp = ref.p, let rk = ref.k {
                // Referência clara: diferença acima de 10% fica com a TACO (a IA erra para os dois lados).
                var off = abs(x.protein - rp) > max(2, rp * 0.05) || abs(x.kcal - rk) > max(10, rk * 0.03)
                // Acima da TACO só pelo óleo do preparo caseiro (arroz, feijão, refogado…, até +35%): a gordura a mais explica
                // a diferença de kcal; a TACO é sem óleo.
                let rf = ref.f ?? 0
                if off, abs(x.protein - rp) <= max(2, rp * 0.15), x.fat > rf, x.kcal > rk, x.kcal <= rk * 1.35,
                   abs((x.kcal - rk) - 9 * (x.fat - rf)) <= max(10, rk * 0.05) { off = false }
                fromTaco = true
                if off {
                    x.kcal = rk; x.protein = rp; x.carbs = ref.cb ?? x.carbs; x.fat = ref.f ?? x.fat
                    x.fiber = ref.fb ?? x.fiber; x.sugar = ref.su ?? x.sugar; x.saturated = ref.sf ?? x.saturated; x.sodium = ref.na ?? x.sodium
                    notes.append("valores corrigidos pela TACO (\(ref.n))")
                }
            }
            // 4 kcal/g de proteína e carboidrato, 9 de gordura (Atwater): mais de 25% de diferença = recalcula.
            // Bebida alcoólica não: o álcool (7 kcal/g) não está nos macros e a conta derrubaria as calorias.
            let atwater = 4 * x.protein + 4 * x.carbs + 9 * x.fat
            if !alcoholic(x.name), atwater > 20, abs(x.kcal - atwater) > atwater * 0.25 { x.kcal = atwater.rounded(); notes.append("calorias recalculadas pelos macros") }
            if !typedAmounts {
                let protein = x.scaled(x.protein)
                let meat = ["frango", "carne", "bife", "file", "peixe", "porco", "linguica", "costela", "picanha", "alcatra", "patinho", "tilapia", "salmao"].contains { FoodSearch.normalize(x.name).contains($0) }
                // Carne sem quantidade dita: porção acima de 200 g ganha aviso; proteína pronta não passa de 35 g/100 g.
                if meat && !fromTaco && x.protein > 37 { x.protein = 32; notes.append("proteína ajustada para carne pronta (32 g/100 g)") }
                // Porção grande: avisa, mas não corta (cortar sozinho esconde comida — o pior erro num cutting).
                if meat && x.grams > 200 { notes.append("porção grande de carne (\(Int(x.grams)) g): confira") }
                else if protein > 45 { notes.append("\(Int(protein)) g de proteína num item só: confira a porção") }
                else if !x.liquid && x.grams > 450 { notes.append("porção grande (\(Int(x.grams)) g): confira") }
            }
            x.note = notes.isEmpty ? nil : notes.joined(separator: " · ")
            return x
        }
        return out
    }
}
