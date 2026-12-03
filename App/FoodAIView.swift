import SwiftUI
import PhotosUI

/// Chamada à IA para comida. Usa um modelo melhor em imagem e cai para o modelo padrão se ele não responder.
enum FoodAIService {
    static let visionModel = "gemini-flash-latest"
    static func analyze(image: UIImage?, description: String?, correction: String? = nil, previous: AIMealResult? = nil, model: String?) async throws -> AIMealResult {
        let text = FoodAI.request(description: description, correction: correction, previous: previous)
        let images = image.map { [resized($0)] } ?? []
        func run(_ m: String?) async throws -> AIMealResult {
            let raw = try await Gemini.generate(model: m, system: FoodAI.system, turns: [.init(role: "user", text: text)], images: images)
            guard let result = try? JSONDecoder().decode(AIMealResult.self, from: Gemini.cleanJSON(raw)) else { throw Gemini.Failure.invalid }
            // Confere com a TACO e marca porções fora do comum (a IA erra mais na quantidade que no alimento).
            let typed = [description, correction].compactMap { $0 }.joined().contains { $0.isNumber }
            return FoodAI.checked(result, table: FoodDB.all, typedAmounts: typed)
        }
        do { return try await run(visionModel) }
        catch Gemini.Failure.quota { throw Gemini.Failure.quota }
        catch { return try await run(model) }
    }
    /// Até 1280 px no lado maior (bom para a IA e leve para enviar).
    static func resized(_ image: UIImage) -> UIImage {
        let scale = min(1, 1280 / max(image.size.width, image.size.height))
        guard scale < 1 else { return image }
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let format = UIGraphicsImageRendererFormat(); format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
    }
}

extension Store {
    /// Guarda os alimentos da IA no histórico (busca local na próxima vez).
    func remember(_ items: [FoodItem]) {
        save { db in for item in items { db.customFoods = FoodAI.remember(item, in: db.customFoods ?? []) } }
    }
}

/// Resultado da IA para uma refeição: resumo, itens editáveis, correção por texto e adicionar tudo.
struct PlateAnalysisView: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var updates: UpdateCenter
    var image: UIImage?
    var description: String?
    var group: String
    var date: Date
    var done: () -> Void
    @State private var result: AIMealResult?
    @State private var loading = false
    @State private var problem: String?
    @State private var correction = ""
    @FocusState private var correcting: Bool

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let image {
                    Image(uiImage: image).resizable().scaledToFill().frame(height: 220).frame(maxWidth: .infinity).clipped()
                        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                        .overlay { if loading { ScanOverlay() } }
                } else if let description {
                    Text("“\(description)”").font(.subheadline.italic()).foregroundStyle(muted).panel()
                }
                if loading {
                    HStack(spacing: 12) { ProgressView(); Text(result == nil ? "Analisando a refeição…" : "Corrigindo…").foregroundStyle(ink) }.panel()
                }
                if let problem {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(problem).font(.subheadline).foregroundStyle(Tone.rose.ink)
                        Button("Tentar de novo") { Task { await analyze() } }.buttonStyle(SoftButtonStyle(prominent: false))
                    }.panel(rose)
                }
                if let result {
                    HStack(alignment: .top, spacing: 12) {
                        IconBadge(symbol: "sparkles", tone: .lilac, size: 36)
                        VStack(alignment: .leading, spacing: 4) {
                            Text("O que eu identifiquei").font(.caption.weight(.semibold)).foregroundStyle(Tone.lilac.ink)
                            Text(result.summary.isEmpty ? "Confira os itens abaixo." : result.summary).font(.subheadline).foregroundStyle(ink)
                        }
                    }.panel(lilac)
                    totals(result)
                    ForEach(Array(result.items.enumerated()), id: \.element.id) { i, item in itemCard(i, item) }
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Errou alguma coisa?").font(.headline).foregroundStyle(ink)
                        Text("Escreva do seu jeito e a IA refaz: “a carne é peito de frango”, “arroz foi umas 3 colheres”, “sem azeite”.").font(.caption).foregroundStyle(muted)
                        TextField("Corrigir…", text: $correction, axis: .vertical).focused($correcting).lineLimit(1...4)
                            .padding(12).background(paper, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        Button("Corrigir com IA") { correcting = false; Task { await analyze(correcting: true) } }
                            .buttonStyle(SoftButtonStyle(prominent: false)).disabled(correction.trimmingCharacters(in: .whitespaces).isEmpty || loading)
                    }.panel()
                    Text("Estimativa por IA (valores de referência da Tabela TACO). Ajuste as quantidades se souber o peso.").font(.caption2).foregroundStyle(muted)
                }
            }.padding(20).padding(.bottom, 90)
        }
        .background(paper)
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .bottom) {
            if let result, !result.items.isEmpty {
                Button("Adicionar \(result.items.count) \(result.items.count == 1 ? "item" : "itens") em \(group)") { add(result) }
                    .buttonStyle(SoftButtonStyle()).disabled(loading)
                    .padding(.horizontal, 20).padding(.vertical, 10).background(paper.opacity(0.96))
            }
        }
        .navigationTitle("Refeição com IA").navigationBarTitleDisplayMode(.inline)
        .task { if result == nil && !loading { await analyze() } }
        .animation(.spring(duration: 0.4), value: result)
    }

    private func totals(_ r: AIMealResult) -> some View {
        let p = r.items.reduce(0) { $0 + $1.scaled($1.protein) }, c = r.items.reduce(0) { $0 + $1.scaled($1.carbs) }, f = r.items.reduce(0) { $0 + $1.scaled($1.fat) }
        return VStack(spacing: 6) {
            Text("\(Int(r.kcal.rounded()))").font(.system(size: 48, weight: .bold, design: .rounded)).foregroundStyle(ink).contentTransition(.numericText())
            Text("kcal no total").font(.subheadline).foregroundStyle(muted)
            HStack(spacing: 10) {
                pill("Proteína", p, .green); pill("Carbo", c, .lilac); pill("Gordura", f, .sand)
            }.padding(.top, 4)
        }.frame(maxWidth: .infinity).panel()
    }
    private func pill(_ name: String, _ g: Double, _ tone: Tone) -> some View {
        VStack(spacing: 2) {
            Text("\(Int(g.rounded())) g").font(.headline).foregroundStyle(tone.ink)
            Text(name).font(.caption).foregroundStyle(muted)
        }.frame(maxWidth: .infinity).padding(.vertical, 10).background(tone.fill, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func itemCard(_ i: Int, _ item: AIFood) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                TextField("Alimento", text: Binding(get: { item.name }, set: { v in result?.items[i].name = v })).font(.subheadline.weight(.semibold)).foregroundStyle(ink)
                Button { withAnimation { _ = result?.items.remove(at: i) } } label: { Image(systemName: "trash").foregroundStyle(muted) }.accessibilityLabel("Remover \(item.name)")
            }
            HStack(spacing: 10) {
                Button { result?.items[i].grams = max(5, item.grams - (item.liquid ? 50 : 10)) } label: { Image(systemName: "minus").frame(width: 34, height: 34).background(Tone.gray.fill, in: Circle()) }
                TextField("", value: Binding(get: { item.grams }, set: { v in result?.items[i].grams = min(3000, max(1, v)) }), format: .number)
                    .keyboardType(.decimalPad).multilineTextAlignment(.center).font(.headline).frame(width: 70)
                Text(item.liquid ? "ml" : "g").foregroundStyle(muted)
                Button { result?.items[i].grams = item.grams + (item.liquid ? 50 : 10) } label: { Image(systemName: "plus").frame(width: 34, height: 34).background(mint, in: Circle()) }
                Spacer()
                Text("\(Int(item.scaled(item.kcal).rounded())) kcal").font(.subheadline.weight(.bold)).foregroundStyle(ink).contentTransition(.numericText())
            }.foregroundStyle(ink)
            Text("P \(Int(item.scaled(item.protein).rounded())) g · C \(Int(item.scaled(item.carbs).rounded())) g · G \(Int(item.scaled(item.fat).rounded())) g" + (item.basis.map { " · \($0)" } ?? ""))
                .font(.caption).foregroundStyle(muted)
            if let note = item.note { Label(note, systemImage: "exclamationmark.triangle.fill").font(.caption.weight(.semibold)).foregroundStyle(.orange) }
        }.panel()
    }

    @MainActor private func analyze(correcting: Bool = false) async {
        guard Gemini.available else { problem = "A IA não está disponível agora. Use a busca ou o cadastro manual."; return }
        Gemini.consent = true
        loading = true; problem = nil
        defer { loading = false }
        do {
            let r = try await FoodAIService.analyze(image: image, description: description, correction: correcting ? correction : nil,
                                                    previous: correcting ? result : nil, model: updates.config.aiModel)
            if r.items.isEmpty && !correcting { problem = r.summary.isEmpty ? "Não encontrei comida na imagem. Tente outra foto ou descreva." : r.summary }
            result = r
            if correcting { correction = "" }
        } catch { problem = error.localizedDescription }
    }

    private func add(_ r: AIMealResult) {
        let meals = r.items.map { f in
            Meal(name: f.name, group: group, date: date, grams: f.grams, kcal: f.kcal, protein: f.protein, carbs: f.carbs, fat: f.fat,
                 fiber: f.fiber, sugar: f.sugar, saturated: f.saturated, sodium: f.sodium)
        }
        let foods = r.items.map(\.item)
        store.save { db in
            db.meals += meals
            for item in foods { db.customFoods = FoodAI.remember(item, in: db.customFoods ?? []) }
        }
        if store.issue == nil { done() }
    }
}

/// Faixa de "escaneando" sobre a foto.
struct ScanOverlay: View {
    @State private var y: CGFloat = 0
    var body: some View {
        GeometryReader { g in
            LinearGradient(colors: [.clear, Color(red: 0.62, green: 0.35, blue: 1).opacity(0.55), .clear], startPoint: .top, endPoint: .bottom)
                .frame(height: 60).offset(y: y * (g.size.height - 60))
                .onAppear { withAnimation(.easeInOut(duration: 1.2).repeatForever(autoreverses: true)) { y = 1 } }
        }.allowsHitTesting(false)
    }
}

/// Descrever a refeição em texto livre.
struct DescribeMealSheet: View {
    @Environment(\.dismiss) var dismiss
    @State private var text = ""
    var onSend: (String) -> Void
    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 14) {
                Text("Escreva do seu jeito o que comeu e quanto. A IA calcula calorias e macros de cada item.").font(.subheadline).foregroundStyle(muted)
                TextField("Ex.: 3 colheres de arroz, uma concha de feijão, 3 rodelas de linguiça e um fio de azeite", text: $text, axis: .vertical)
                    .lineLimit(4...10).padding(14).background(.white, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                Spacer()
                Button("Analisar com IA") { onSend(text.trimmingCharacters(in: .whitespacesAndNewlines)); dismiss() }
                    .buttonStyle(SoftButtonStyle()).disabled(text.trimmingCharacters(in: .whitespaces).count < 3)
            }.padding(20).background(paper)
            .navigationTitle("Descrever refeição").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } } }
        }.presentationDetents([.medium, .large])
    }
}
