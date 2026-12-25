import Foundation

// MARK: - Alimentos (TACO + medidas caseiras do IBGE) e cálculo por porção

struct FoodMeasure: Codable, Hashable {
    var n: String
    var g: Double
}

/// Alimento da base (valores por 100 g). Campos curtos: formato de App/Foods.json.
struct FoodItem: Codable, Identifiable, Hashable {
    var id: Int
    var n: String
    var c: String
    var k: Double?
    var p: Double?
    var cb: Double?
    var f: Double?
    var fb: Double?
    var m: [FoodMeasure]
    /// Açúcares (g), gordura saturada (g) e sódio (mg), por 100 g, quando conhecidos.
    var su: Double? = nil
    var sf: Double? = nil
    var na: Double? = nil
    var name: String { n }
    var usable: Bool { k != nil }
    /// Porção sugerida: a do Guia Alimentar, ou "unidade", ou a primeira medida, ou 100 g.
    var defaultMeasure: FoodMeasure {
        // Feijão se serve de concha (a porção do Guia, 50 g, é um terço disso).
        (n.hasPrefix("Feijão") ? m.first { $0.n == "concha" } : nil)
            ?? m.first { $0.n.hasPrefix("porção") } ?? m.first { $0.n == "unidade" } ?? m.first ?? FoodMeasure(n: "g", g: 100)
    }
    /// Líquidos usam ml (densidade ≈ 1, aproximação usual da tabela). Leite em pó/condensado é pesado em gramas.
    var liquid: Bool {
        let parts = FoodSearch.normalize(n).split(whereSeparator: { !$0.isLetter }).map(String.init)
        if parts.contains("po") || parts.contains("condensado") { return false }
        return c.hasPrefix("Bebidas") || n.hasPrefix("Leite") || n.hasPrefix("Suco") || n.hasPrefix("Café, infusão")
    }
    /// Valor de alimento cru (a pessoa costuma pesar pronto): o app avisa.
    var isRaw: Bool { let l = FoodSearch.normalize(n); return l.hasSuffix(", cru") || l.hasSuffix(", crua") || l.contains(", cru,") || l.contains(", crua,") }
}

struct Nutrients: Equatable {
    var kcal: Double, protein: Double, carbs: Double, fat: Double, fiber: Double
    static func per100(_ f: FoodItem) -> Nutrients { Nutrients(kcal: f.k ?? 0, protein: f.p ?? 0, carbs: f.cb ?? 0, fat: f.f ?? 0, fiber: f.fb ?? 0) }
    /// Valores para uma quantidade em gramas, a partir dos valores por 100 g.
    func scaled(grams: Double) -> Nutrients {
        let r = max(0, grams) / 100
        return Nutrients(kcal: kcal * r, protein: protein * r, carbs: carbs * r, fat: fat * r, fiber: fiber * r)
    }
}

enum FoodSearch {
    /// Minúsculas e sem acento, para busca tolerante ("cafe com leite" acha "Café … leite").
    static func normalize(_ s: String) -> String {
        s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "pt_BR")).lowercased()
    }
    /// Palavras que não ajudam a achar o alimento na TACO ("peito de frango" = "Frango, peito").
    static let filler: Set<String> = ["de", "do", "da", "dos", "das", "com", "e", "o", "a", "em", "no", "na", "ao", "tipo", "branco", "branca", "comum", "normal", "caseiro", "caseira", "mais", "um", "uma"]
    /// Pronto para comer (o que a pessoa pesa no prato).
    static let readyWords = ["cozid", "grelhad", "assad", "frit", "refogad", "ensopad", "pronto", "torrad"]
    /// Estado ou parte que muda muito as calorias: vai para o fim, a não ser que a pessoa escreva.
    static let rawOrOdd = ["cru", "crua", "po", "condensado", "desidratado", "figado", "coracao", "moela", "bucho", "lingua", "miolo", "rim", "com pele", "milanesa", "empanado", "empanada", "tablete"]
    /// Alimentos do dia a dia que aparecem primeiro quando a busca é genérica ("leite", "pão", "arroz").
    static let staples = ["leite, de vaca, integral", "pao, trigo, frances", "arroz, tipo 1, cozido", "azeite, de oliva", "banana, prata", "feijao, carioca, cozido",
                          "ovo, de galinha, inteiro, cozido", "batata, inglesa, cozida", "queijo, minas, frescal", "frango, peito, sem pele, grelhado", "macarrao, trigo, cozido",
                          "carne, bovina, patinho, sem gordura, grelhado"]
    /// Busca mais comum → nome da TACO.
    static let synonyms: [String: String] = ["bife": "carne bovina grelhado", "file de frango": "frango peito", "frango file": "frango peito", "pao de forma": "pao trigo forma", "pao forma": "pao trigo forma", "paes de forma": "pao trigo forma", "filé de frango": "frango peito", "carne moida": "carne bovina moido",
                                             "frango desfiado": "frango peito cozido", "macarrao": "macarrao trigo cozido", "arroz branco": "arroz tipo 1 cozido",
                                             "ovo mexido": "ovo mexido usda", "ovos mexidos": "ovo mexido usda", "cafe com leite": "cafe com leite preparado",
                                             "mussarela": "queijo mozarela", "muçarela": "queijo mozarela", "tomate": "tomate cru"]
    /// Raiz da palavra: "moída" acha "moído", "cozida" acha "cozido".
    static func stem(_ w: String) -> String {
        var w = w
        // Plural: "feijões"/"pães" → "feijao"/"pao"; "ovos" → "ovo".
        if w.count > 3, w.hasSuffix("oes") || w.hasSuffix("aes") { w = String(w.dropLast(3)) + "ao" }
        if w.count > 4, w.hasSuffix("zes") || w.hasSuffix("res") { w.removeLast(2) }  // nozes → noz, flores → flor
        if w.count > 3, w.hasSuffix("s") { w.removeLast() }
        if w.count > 4, w.hasSuffix("a") || w.hasSuffix("o") { w.removeLast() }
        return w
    }
    /// Todas as palavras importantes precisam aparecer. Ordem: alimento do dia a dia e pronto antes de cru (quando existe a versão pronta),
    /// comum antes de miúdo/pó/condensado, começa com a busca > primeira palavra igual > nome mais curto.
    static func search(_ query: String, in items: [FoodItem], limit: Int = 40) -> [FoodItem] {
        let q = normalize(query).trimmingCharacters(in: .whitespaces)
        let primary = rank(q, in: items, limit: limit)
        guard let alt = synonyms[q] else { return primary }
        let extra = rank(alt, in: items, limit: limit).filter { e in !primary.contains { $0.id == e.id && $0.n == e.n } }
        return Array((extra + primary).prefix(limit))
    }
    private static func rank(_ q: String, in items: [FoodItem], limit: Int) -> [FoodItem] {
        let typed = q.split(whereSeparator: { $0 == " " || $0 == "," }).map(String.init).filter { !$0.isEmpty }
        let kept = typed.filter { !filler.contains($0) }
        let words = (kept.isEmpty ? typed : kept).map(stem)
        guard !words.isEmpty else { return [] }
        let matches = items.filter { item in item.usable && words.allSatisfy { normalize(item.n).contains($0) } }
        // "Batata, doce, crua" só vai pro fim se existe "Batata, doce, cozida"; banana crua (é assim que se come) não.
        func key(_ n: String) -> String { n.split(separator: ",").prefix(2).joined(separator: ",") }
        let readyKeys = Set(matches.map { normalize($0.n) }.filter { n in readyWords.contains { n.contains($0) } }.map(key))
        let saysBranco = typed.contains("branco") || typed.contains("branca")
        func score(_ item: FoodItem) -> Int {
            let name = normalize(item.n)
            let parts = Set(name.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init))
            var s = 0
            if name.hasPrefix(q) { s += 100 }
            // Palavra inteira igual ("maçã" é a fruta, não "macarrão").
            if typed.contains(where: { parts.contains($0) }) || words.contains(where: { parts.contains($0) }) { s += 40 }
            if name.hasPrefix(words[0]) { s += 50 }
            if staples.contains(where: { name.hasPrefix($0) }) { s += 20 }
            if readyWords.contains(where: { name.contains($0) }) { s += 12 }
            for w in rawOrOdd {
                let has = w.contains(" ") ? name.contains(w) : parts.contains(w)
                guard has, !q.contains(w) else { continue }
                if w == "cru" || w == "crua" { if readyKeys.contains(key(name)) { s -= 40 } } else { s -= 40 }
            }
            if saysBranco && parts.contains("integral") { s -= 30 }
            if parts.contains("peito") { s += 6 }
            s -= name.count / 10
            return s
        }
        return matches.map { ($0, score($0)) }
            .sorted { $0.1 != $1.1 ? $0.1 > $1.1 : $0.0.n < $1.0.n }
            .prefix(limit).map(\.0)
    }
}

/// Confere um rótulo (por 100 g) contra o alimento parecido da TACO: pega produto errado ou rótulo digitado errado.
enum LabelCheck {
    static func reference(for name: String, in items: [FoodItem]) -> FoodItem? {
        let q = FoodSearch.normalize(name)
        let words = q.split(separator: " ").filter { $0.count > 2 && !["com", "sem", "uht", "zero"].contains($0) }.prefix(3).joined(separator: " ")
        // "leite integral" não é "leite integral em pó": só aceita pó/condensado se a pessoa escreveu.
        let extras = ["po", "condensado", "cru", "crua"].filter { !q.split(separator: " ").contains(Substring($0)) }
        let asked = Set(q.split(separator: " ").map(String.init))
        let filler: Set<String> = ["de", "trigo", "vaca", "tipo", "1", "cozido", "cozida"]
        let candidates = FoodSearch.search(words, in: items, limit: 20).filter { item in
            let parts = FoodSearch.normalize(item.n).split(whereSeparator: { $0 == " " || $0 == "," }).map(String.init)
            return !extras.contains { parts.contains($0) }
        }
        // O mais "puro": menos palavras que a pessoa não disse ("pão de forma" = pão de trigo, não de aveia).
        func unasked(_ item: FoodItem) -> Int {
            FoodSearch.normalize(item.n).split(whereSeparator: { $0 == " " || $0 == "," }).map(String.init).filter { !asked.contains($0) && !filler.contains($0) }.count
        }
        return candidates.enumerated().min { (unasked($0.element), $0.offset) < (unasked($1.element), $1.offset) }?.element
    }
    /// Nil se o rótulo bate com a referência; senão, um aviso curto.
    static func warning(kcal: Double, carbs: Double, protein: Double, fat: Double, reference r: FoodItem) -> String? {
        guard let rk = r.k else { return nil }
        let kcalOff = abs(kcal - rk) > max(40, rk * 0.4)
        let carbsOff = abs(carbs - (r.cb ?? carbs)) > max(8, (r.cb ?? 0) * 0.6)
        let fatOff = abs(fat - (r.f ?? fat)) > max(6, (r.f ?? 0) * 0.8)
        guard kcalOff || carbsOff || fatOff else { return nil }
        return "Esse rótulo não parece \(r.n): a tabela TACO dá \(Int(rk.rounded())) kcal, \(fmt(r.cb)) g de carboidrato e \(fmt(r.f)) g de gordura por 100 g. Pode ser outro produto (ex.: bebida achocolatada) ou valor digitado errado."
    }
    private static func fmt(_ v: Double?) -> String { String(format: "%.1f", v ?? 0).replacingOccurrences(of: ".", with: ",") }
}
