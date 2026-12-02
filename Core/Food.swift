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
        m.first { $0.n.hasPrefix("porção") } ?? m.first { $0.n == "unidade" } ?? m.first ?? FoodMeasure(n: "g", g: 100)
    }
    /// Líquidos usam ml (densidade ≈ 1, aproximação usual da tabela).
    var liquid: Bool { c.hasPrefix("Bebidas") || n.hasPrefix("Leite") || n.hasPrefix("Suco") || n.hasPrefix("Café, infusão") }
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
    /// Todas as palavras precisam aparecer. Ordem: começa com a busca > primeira palavra igual > outras.
    static func search(_ query: String, in items: [FoodItem], limit: Int = 40) -> [FoodItem] {
        let q = normalize(query).trimmingCharacters(in: .whitespaces)
        let words = q.split(whereSeparator: { $0 == " " || $0 == "," }).map(String.init).filter { !$0.isEmpty }
        guard !words.isEmpty else { return [] }
        func score(_ item: FoodItem) -> Int? {
            let name = normalize(item.n)
            guard item.usable, words.allSatisfy({ name.contains($0) }) else { return nil }
            var s = 0
            if name.hasPrefix(q) { s += 100 }
            if name.hasPrefix(words[0]) { s += 50 }
            if name.contains("cozid") || name.contains("grelhad") || name.contains("crua") || name.contains("cru,") { s += 5 }
            s -= name.count / 10
            return s
        }
        return items.compactMap { item in score(item).map { (item, $0) } }
            .sorted { $0.1 != $1.1 ? $0.1 > $1.1 : $0.0.n < $1.0.n }
            .prefix(limit).map(\.0)
    }
}
