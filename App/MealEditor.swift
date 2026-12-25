import SwiftUI
import PhotosUI

/// Base de alimentos embutida (TACO 4ª ed. + medidas caseiras do IBGE).
enum FoodDB {
    static let all: [FoodItem] = {
        guard let url = Bundle.main.url(forResource: "Foods", withExtension: "json"), let data = try? Data(contentsOf: url),
              let list = try? JSONDecoder().decode([FoodItem].self, from: data) else { return [] }
        return list.filter(\.usable)
    }()
}

struct PlateRequest: Identifiable, Hashable { var id = UUID(); var image: UIImage?; var text: String? }

/// Alimento escolhido para adicionar (da TACO, de um produto ou de um registro anterior).
struct FoodChoice: Identifiable, Hashable {
    var id = UUID()
    var name: String
    var detail: String
    var per100: FoodItem
    var defaultGrams: Double?
}

/// Adicionar refeição: uma busca única, resultados prontos, quantidade em g/ml ou medida caseira.
struct MealEditor: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) var dismiss
    @State var meal: Meal
    @State private var query = ""
    @State private var chosen: FoodChoice?
    @State private var manual = false
    @State private var products: [FoodChoice] = []
    @State private var searchingProducts = false
    @State private var productIssue = ""
    @FocusState private var focused: Bool
    @EnvironmentObject var updates: UpdateCenter
    @State private var plate: PlateRequest?
    @State private var camera = false
    @State private var describing = false
    @State private var libraryItem: PhotosPickerItem?
    @State private var aiBusy = false
    @State private var aiIssue = ""
    let groups = ["Café da manhã", "Almoço", "Lanche", "Jantar"]

    var results: [FoodItem] { FoodSearch.search(query, in: FoodDB.all) }
    var history: [FoodItem] { FoodAI.saved(query, in: store.db.customFoods ?? []) }
    var recents: [Meal] {
        var seen = Set<String>()
        return store.db.meals.sorted { $0.date > $1.date }.filter { seen.insert($0.name.lowercased()).inserted }.prefix(8).map { $0 }
    }

    var body: some View {
        if !meal.name.isEmpty {
            // Editar um registro existente: formulário direto.
            NavigationStack { ManualMealForm(meal: meal) { dismiss() }
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } } } }
        } else { search }
    }
    private var search: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) { ForEach(groups, id: \.self) { g in Chip(title: g, selected: meal.group == g) { meal.group = g } } }
                    }
                    aiButtons
                    searchBar
                    if query.trimmingCharacters(in: .whitespaces).isEmpty { suggestions } else { resultList }
                    Button { manual = true } label: {
                        Label("Não achou? Cadastrar manualmente ou por código de barras", systemImage: "square.and.pencil").font(.subheadline)
                    }.padding(.top, 6)
                    Text("Fonte: TACO (NEPA/UNICAMP, 2011) e medidas caseiras do IBGE (POF 2008-2009). Produtos de marca: Open Food Facts.")
                        .font(.caption2).foregroundStyle(muted)
                }.padding(20)
            }
            .background(paper)
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Adicionar alimento").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } } }
            .navigationDestination(item: $chosen) { choice in
                PortionView(choice: choice, group: meal.group, date: meal.date) { dismiss() }
            }
            .navigationDestination(isPresented: $manual) { ManualMealForm(meal: meal) { dismiss() } }
            .navigationDestination(item: $plate) { r in PlateAnalysisView(image: r.image, description: r.text, group: meal.group, date: meal.date) { dismiss() } }
            .fullScreenCover(isPresented: $camera) { CameraPicker { image in camera = false; if let image { plate = PlateRequest(image: image) } }.ignoresSafeArea() }
            .sheet(isPresented: $describing) { DescribeMealSheet { text in plate = PlateRequest(text: text) } }
            .onChange(of: libraryItem) { _, item in
                guard let item else { return }
                Task { if let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) { plate = PlateRequest(image: image) }; libraryItem = nil }
            }
            .onAppear { focused = true }
            .onChange(of: query) { _, _ in products = []; productIssue = "" }
        }
    }

    /// Foto do prato e descrição por texto (IA), bem à vista.
    private var aiButtons: some View {
        HStack(spacing: 10) {
            Button { if UIImagePickerController.isSourceTypeAvailable(.camera) { camera = true } } label: {
                VStack(spacing: 6) {
                    Image(systemName: "camera.fill").font(.title2)
                    Text("Foto do prato").font(.subheadline.weight(.semibold))
                }.frame(maxWidth: .infinity).padding(.vertical, 16).foregroundStyle(.white)
                .background(LinearGradient(colors: [accent, Color(red: 0.2, green: 0.62, blue: 0.5)], startPoint: .topLeading, endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            }.buttonStyle(PressScale())
            .overlay(alignment: .topTrailing) {
                PhotosPicker(selection: $libraryItem, matching: .images) { Image(systemName: "photo.on.rectangle").font(.caption.bold()).foregroundStyle(.white).padding(8) }
                    .accessibilityLabel("Escolher foto da galeria")
            }
            Button { describing = true } label: {
                VStack(spacing: 6) {
                    Image(systemName: "text.bubble.fill").font(.title2)
                    Text("Descrever").font(.subheadline.weight(.semibold))
                }.frame(maxWidth: .infinity).padding(.vertical, 16).foregroundStyle(Tone.lilac.ink)
                .background(lilac, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            }.buttonStyle(PressScale())
        }
    }

    private var searchBar: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").foregroundStyle(muted)
            TextField("Buscar alimento (ex.: arroz, ovo, café com leite)", text: $query)
                .focused($focused).submitLabel(.search).autocorrectionDisabled()
                .onSubmit { Task { await searchProducts() } }
                .accessibilityIdentifier("busca-alimento")
            if !query.isEmpty { Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(muted) }.accessibilityLabel("Limpar") }
        }
        .padding(14).background(.white, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .shadow(color: .black.opacity(0.05), radius: 8, y: 3)
    }

    @ViewBuilder private var suggestions: some View {
        if let saved = store.db.customFoods, !saved.isEmpty {
            Text("Seu histórico").font(.headline).foregroundStyle(ink)
            VStack(spacing: 0) {
                ForEach(saved.prefix(8), id: \.n) { f in
                    historyRow(f)
                    if f.n != saved.prefix(8).last?.n { Divider() }
                }
            }.panel()
        }
        if !recents.isEmpty {
            Text("Recentes").font(.headline).foregroundStyle(ink)
            VStack(spacing: 0) {
                ForEach(recents) { m in
                    row(title: m.name, subtitle: "\(Int(m.kcal * m.grams / 100)) kcal · \(Int(m.grams)) g", symbol: "clock.arrow.circlepath") {
                        chosen = FoodChoice(name: m.name, detail: "Último registro",
                                            per100: FoodItem(id: -1, n: m.name, c: "", k: m.kcal, p: m.protein, cb: m.carbs, f: m.fat, fb: m.fiber, m: []), defaultGrams: m.grams)
                    }
                    if m.id != recents.last?.id { Divider() }
                }
            }.panel()
        }
        if let favorites = store.db.favorites, !favorites.isEmpty {
            Text("Favoritos").font(.headline).foregroundStyle(ink)
            VStack(spacing: 0) {
                ForEach(favorites) { m in
                    row(title: m.name, subtitle: "\(Int(m.kcal)) kcal por 100 g", symbol: "star.fill") {
                        chosen = FoodChoice(name: m.name, detail: "Favorito",
                                            per100: FoodItem(id: -2, n: m.name, c: "", k: m.kcal, p: m.protein, cb: m.carbs, f: m.fat, fb: m.fiber, m: []), defaultGrams: m.grams)
                    }
                }
            }.panel()
        }
        if recents.isEmpty && (store.db.favorites ?? []).isEmpty {
            VStack(spacing: 8) {
                IconBadge(symbol: "fork.knife", tone: .green, size: 48)
                Text("Digite o nome do alimento").font(.headline).foregroundStyle(ink)
                Text("São 598 alimentos brasileiros, com medidas como colher, xícara e unidade.").font(.subheadline).foregroundStyle(muted).multilineTextAlignment(.center)
            }.frame(maxWidth: .infinity).padding(.vertical, 20)
        }
    }

    private func historyRow(_ f: FoodItem) -> some View {
        let portion = f.defaultMeasure
        let n = Nutrients.per100(f).scaled(grams: portion.g)
        return row(title: f.n, subtitle: "\(Int(n.kcal.rounded())) kcal · \(portion.n == "g" ? "100 \(f.liquid ? "ml" : "g")" : "\(portion.n)")", symbol: "sparkles") {
            chosen = FoodChoice(name: f.n, detail: "Do seu histórico", per100: f, defaultGrams: nil)
        }
    }

    /// Monta o alimento com a IA (ex.: "café com leite") e abre a quantidade.
    @MainActor private func buildWithAI() async {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard q.count >= 3, !aiBusy else { return }
        aiBusy = true; aiIssue = ""
        defer { aiBusy = false }
        Gemini.consent = true
        do {
            let r = try await FoodAIService.analyze(image: nil, description: q, model: updates.config.aiModel)
            if r.items.count == 1, let f = r.items.first {
                let item = f.item
                chosen = FoodChoice(name: f.name, detail: "Montado pela IA · fica no seu histórico", per100: item, defaultGrams: f.measures.isEmpty ? f.grams : nil)
            } else if r.items.isEmpty { aiIssue = r.summary.isEmpty ? "A IA não reconheceu. Tente escrever de outro jeito." : r.summary }
            else { plate = PlateRequest(text: q) }
        } catch { aiIssue = error.localizedDescription }
    }

    @ViewBuilder private var resultList: some View {
        let list = results
        let saved = history
        if !saved.isEmpty {
            Text("Seu histórico").font(.headline).foregroundStyle(ink)
            VStack(spacing: 0) {
                ForEach(saved, id: \.n) { f in historyRow(f); if f.n != saved.last?.n { Divider() } }
            }.panel()
        }
        if Gemini.available && !Store.uiTesting {
            Button { Task { await buildWithAI() } } label: {
                HStack(spacing: 12) {
                    if aiBusy { ProgressView() } else { Image(systemName: "sparkles").foregroundStyle(Tone.lilac.ink) }
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Montar “\(query.trimmingCharacters(in: .whitespaces))” com IA").font(.subheadline.weight(.semibold)).foregroundStyle(ink)
                        Text(aiBusy ? "Calculando calorias e macros…" : "Calorias, macros e medidas como copo, xícara ou copo Stanley").font(.caption).foregroundStyle(muted)
                    }
                    Spacer()
                }.padding(14).frame(maxWidth: .infinity, alignment: .leading)
                .background(lilac, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Tone.lilac.ink.opacity(0.35), lineWidth: 1))
            }.buttonStyle(PressScale()).disabled(aiBusy)
            if !aiIssue.isEmpty { Text(aiIssue).font(.caption).foregroundStyle(Tone.rose.ink) }
        }
        if list.isEmpty {
            Text("Nada na tabela TACO com esse nome. Use “Montar com IA” acima ou busque em produtos de marca.").font(.subheadline).foregroundStyle(muted)
        } else {
            VStack(spacing: 0) {
                ForEach(list) { f in
                    let portion = f.defaultMeasure
                    let n = Nutrients.per100(f).scaled(grams: portion.g)
                    row(title: f.n, subtitle: "\(Int(n.kcal.rounded())) kcal · \(portion.n == "g" ? "100 g" : "1 \(portion.n) (\(PortionView.amount(portion.g)) \(f.liquid ? "ml" : "g"))")", symbol: nil) {
                        chosen = FoodChoice(name: f.n, detail: f.c, per100: f, defaultGrams: nil)
                    }
                    if f.id != list.last?.id { Divider() }
                }
            }.panel()
        }
        HStack {
            Text("Produtos de marca").font(.headline).foregroundStyle(ink)
            Spacer()
            if searchingProducts { ProgressView() }
            else if products.isEmpty { Button("Buscar") { Task { await searchProducts() } }.font(.subheadline.weight(.semibold)) }
        }.padding(.top, 6)
        if !productIssue.isEmpty { Text(productIssue).font(.caption).foregroundStyle(muted) }
        if !products.isEmpty {
            VStack(spacing: 0) {
                ForEach(products) { p in
                    row(title: p.name, subtitle: p.detail, symbol: "barcode") { chosen = p }
                    if p.id != products.last?.id { Divider() }
                }
            }.panel()
        }
    }

    private func row(title: String, subtitle: String, symbol: String?, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                if let symbol { Image(systemName: symbol).foregroundStyle(muted).frame(width: 22) }
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(ink).multilineTextAlignment(.leading)
                    Text(subtitle).font(.caption).foregroundStyle(muted)
                }
                Spacer()
                Image(systemName: "plus.circle.fill").font(.title3).foregroundStyle(accent)
            }.padding(.vertical, 10).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }

    /// Produtos de marca no Open Food Facts (consulta online, só quando a pessoa pede).
    @MainActor private func searchProducts() async {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard q.count >= 3, !searchingProducts else { return }
        searchingProducts = true; productIssue = ""
        defer { searchingProducts = false }
        var parts = URLComponents(string: "https://world.openfoodfacts.org/cgi/search.pl")!
        parts.queryItems = [.init(name: "search_terms", value: q), .init(name: "search_simple", value: "1"), .init(name: "json", value: "1"),
                            .init(name: "page_size", value: "20"), .init(name: "fields", value: "code,product_name,brands,nutriments,serving_quantity,serving_size")]
        var request = URLRequest(url: parts.url!, timeoutInterval: 15)
        request.setValue("MDL/1.0 (app pessoal)", forHTTPHeaderField: "User-Agent")
        do {
            let (data, _) = try await URLSession.shared.data(for: request)
            guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any], let list = root["products"] as? [[String: Any]] else { throw URLError(.cannotParseResponse) }
            products = list.compactMap { p in
                guard let name = p["product_name"] as? String, !name.isEmpty, let n = p["nutriments"] as? [String: Any],
                      let kcal = n["energy-kcal_100g"] as? Double,
                      // Sem proteína, carbo e gordura no rótulo: não entra (viraria 0 g sem ninguém perceber).
                      n["proteins_100g"] is Double, n["carbohydrates_100g"] is Double, n["fat_100g"] is Double else { return nil }
                let brand = (p["brands"] as? String)?.split(separator: ",").first.map(String.init) ?? ""
                let serving = (p["serving_quantity"] as? Double) ?? Double(p["serving_quantity"] as? String ?? "")
                let food = FoodItem(id: -3, n: name, c: "Produto", k: kcal, p: n["proteins_100g"] as? Double ?? 0, cb: n["carbohydrates_100g"] as? Double ?? 0,
                                    f: n["fat_100g"] as? Double ?? 0, fb: n["fiber_100g"] as? Double, m: serving.map { [FoodMeasure(n: "porção do rótulo", g: $0)] } ?? [])
                return FoodChoice(name: brand.isEmpty ? name : "\(name) · \(brand)", detail: "\(Int(kcal)) kcal por 100 g", per100: food, defaultGrams: nil)
            }
            if products.isEmpty { productIssue = "Nenhum produto com tabela nutricional encontrado." }
        } catch { productIssue = "Não foi possível buscar produtos agora. Verifique a internet." }
    }
}

/// Quantidade e confirmação: escolhe a medida (g/ml ou caseira) e vê kcal e macros recalculados.
struct PortionView: View {
    @EnvironmentObject var store: Store
    var choice: FoodChoice
    var group: String
    var date: Date
    var done: () -> Void
    @State private var unit: FoodMeasure
    @State private var amount: Double
    @State private var favorite = false

    init(choice: FoodChoice, group: String, date: Date, done: @escaping () -> Void) {
        self.choice = choice; self.group = group; self.date = date; self.done = done
        let base = FoodMeasure(n: choice.per100.liquid ? "ml" : "g", g: 1)
        if let grams = choice.defaultGrams { _unit = State(initialValue: base); _amount = State(initialValue: grams) }
        else if choice.per100.m.isEmpty { _unit = State(initialValue: base); _amount = State(initialValue: 100) }
        else { _unit = State(initialValue: choice.per100.defaultMeasure); _amount = State(initialValue: 1) }
    }
    static func amount(_ v: Double) -> String { v == v.rounded() ? String(Int(v)) : String(format: "%.1f", v).replacingOccurrences(of: ".", with: ",") }
    var units: [FoodMeasure] { [FoodMeasure(n: choice.per100.liquid ? "ml" : "g", g: 1)] + choice.per100.m }
    var grams: Double { amount * unit.g }
    var values: Nutrients { Nutrients.per100(choice.per100).scaled(grams: grams) }
    var isBase: Bool { unit.g == 1 && (unit.n == "g" || unit.n == "ml") }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(choice.name).font(.title3.bold()).foregroundStyle(ink)
                    if !choice.detail.isEmpty { Text(choice.detail).font(.caption).foregroundStyle(muted) }
                }
                VStack(spacing: 6) {
                    Text("\(Int(values.kcal.rounded()))").font(.system(size: 52, weight: .bold, design: .rounded)).foregroundStyle(ink)
                        .contentTransition(.numericText()).animation(.spring(duration: 0.35), value: Int(values.kcal.rounded()))
                    Text("kcal · \(Self.amount(grams)) \(choice.per100.liquid ? "ml" : "g")").font(.subheadline).foregroundStyle(muted)
                    HStack(spacing: 10) {
                        macro("Proteína", values.protein, .green); macro("Carbo", values.carbs, .lilac); macro("Gordura", values.fat, .sand)
                    }.padding(.top, 6)
                }.frame(maxWidth: .infinity).panel()
                VStack(alignment: .leading, spacing: 12) {
                    Text("Medida").font(.headline).foregroundStyle(ink)
                    FlowLayout(spacing: 8) {
                        ForEach(units, id: \.self) { u in
                            Chip(title: u.g == 1 ? u.n : "\(u.n) (\(Self.amount(u.g)) \(choice.per100.liquid ? "ml" : "g"))", selected: unit == u) {
                                let wasBase = isBase
                                unit = u
                                amount = (u.g == 1) ? (wasBase ? amount : (grams.rounded())) : 1
                            }
                        }
                    }
                    HStack {
                        Text("Quantidade").foregroundStyle(ink)
                        Spacer()
                        Button { amount = max(isBase ? 5 : 0.5, amount - (isBase ? 10 : 0.5)) } label: { Image(systemName: "minus").frame(width: 40, height: 40).background(Tone.gray.fill, in: Circle()) }
                            .accessibilityLabel("Diminuir")
                        TextField("", value: $amount, format: .number).keyboardType(.decimalPad).multilineTextAlignment(.center)
                            .font(.title3.weight(.semibold)).frame(width: 80).accessibilityLabel("Quantidade")
                        Button { amount += isBase ? 10 : 0.5 } label: { Image(systemName: "plus").frame(width: 40, height: 40).background(mint, in: Circle()) }
                            .accessibilityLabel("Aumentar")
                    }.foregroundStyle(ink)
                    Text(isBase ? "Em \(unit.n)." : "\(Self.amount(amount)) × \(unit.n) = \(Self.amount(grams)) \(choice.per100.liquid ? "ml" : "g")").font(.caption).foregroundStyle(muted)
                }.panel()
                details
                Toggle("Salvar nos favoritos", isOn: $favorite).tint(accent).panel()
            }.padding(20).padding(.bottom, 80)
        }
        .background(paper)
        .safeAreaInset(edge: .bottom) {
            Button("Adicionar em \(group)") { add() }.buttonStyle(SoftButtonStyle()).disabled(grams <= 0 || grams > 5000).accessibilityIdentifier("adicionar-porcao")
                .padding(.horizontal, 20).padding(.vertical, 10).background(paper.opacity(0.96))
        }
        .navigationTitle("Quantidade").navigationBarTitleDisplayMode(.inline)
        .sensoryFeedback(.selection, trigger: unit)
    }
    /// Demais nutrientes (como no MyFitnessPal), quando conhecidos.
    @ViewBuilder private var details: some View {
        let f = choice.per100, r = grams / 100
        let rows: [(String, String)] = [("Fibras", f.fb.map { "\(Self.amount(($0 * r * 10).rounded() / 10)) g" }), ("Açúcares", f.su.map { "\(Self.amount(($0 * r * 10).rounded() / 10)) g" }),
                                        ("Gordura saturada", f.sf.map { "\(Self.amount(($0 * r * 10).rounded() / 10)) g" }), ("Sódio", f.na.map { "\(Int(($0 * r).rounded())) mg" })]
            .compactMap { name, v in v.map { (name, $0) } }
        if !rows.isEmpty {
            VStack(spacing: 8) {
                ForEach(rows, id: \.0) { row in
                    HStack { Text(row.0).foregroundStyle(muted); Spacer(); Text(row.1).fontWeight(.semibold).foregroundStyle(ink) }.font(.subheadline)
                }
            }.panel()
        }
    }
    private func macro(_ name: String, _ g: Double, _ tone: Tone) -> some View {
        VStack(spacing: 2) {
            Text("\(Self.amount((g * 10).rounded() / 10)) g").font(.headline).foregroundStyle(tone.ink).contentTransition(.numericText())
            Text(name).font(.caption).foregroundStyle(muted)
        }.frame(maxWidth: .infinity).padding(.vertical, 10).background(tone.fill, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
    private func add() {
        let f = choice.per100
        let item = Meal(name: choice.name, group: group, date: date, grams: grams, kcal: f.k ?? 0, protein: f.p ?? 0, carbs: f.cb ?? 0, fat: f.f ?? 0, fiber: f.fb,
                        sugar: f.su, saturated: f.sf, sodium: f.na)
        let fromAI = f.c.contains("IA")
        store.save { db in
            db.meals.append(item)
            if fromAI { db.customFoods = FoodAI.remember(f, in: db.customFoods ?? []) }
            if favorite { var saved = db.favorites ?? []; saved.removeAll { $0.name == item.name }; saved.append(item); db.favorites = saved }
        }
        if store.issue == nil { done() }
    }
}

/// Cadastro manual e por código de barras (rótulo por 100 g).
struct ManualMealForm: View {
    @EnvironmentObject var store: Store
    @State var meal: Meal
    var done: () -> Void
    private var reference: FoodItem? { meal.name.count < 3 ? nil : LabelCheck.reference(for: meal.name, in: FoodDB.all) }
    func field(_ title: String, _ value: Binding<Double>) -> some View {
        LabeledContent(title) { TextField(title, value: value, format: .number).keyboardType(.decimalPad).multilineTextAlignment(.trailing) }
    }
    var body: some View {
        Form {
            Picker("Refeição", selection: $meal.group) { ForEach(["Café da manhã", "Almoço", "Lanche", "Jantar"], id: \.self) { Text($0) } }
            FoodLookup(meal: $meal)
            TextField("Alimento", text: $meal.name)
            if !meal.name.isEmpty { Button("Favoritar alimento") { store.save { db in var saved = db.favorites ?? []; saved.removeAll { $0.name == meal.name }; saved.append(meal); db.favorites = saved } } }
            field("Quantidade (g ou ml)", $meal.grams)
            if let ref = reference, !ref.m.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack {
                        ForEach(ref.m.prefix(5), id: \.self) { m in
                            Button("\(m.n) · \(Int(m.g))") { meal.grams = m.g }.font(.caption.weight(.semibold)).buttonStyle(.bordered)
                        }
                    }
                }
            }
            Section("Rótulo por 100 g") { field("Energia (kcal)", $meal.kcal); field("Proteínas (g)", $meal.protein); field("Carboidratos (g)", $meal.carbs); field("Gorduras (g)", $meal.fat) }
            if meal.kcal > 0, let ref = reference, let warning = LabelCheck.warning(kcal: meal.kcal, carbs: meal.carbs, protein: meal.protein, fat: meal.fat, reference: ref) {
                Section {
                    Label(warning, systemImage: "exclamationmark.triangle.fill").font(.footnote).foregroundStyle(.orange)
                    Button("Usar valores da tabela (\(ref.n))") {
                        meal.kcal = ref.k ?? 0; meal.protein = ref.p ?? 0; meal.carbs = ref.cb ?? 0; meal.fat = ref.f ?? 0; meal.fiber = ref.fb
                    }
                }
            }
            Section {
                LabeledContent("Total desta porção") { Text("\(Int((meal.kcal * meal.grams / 100).rounded())) kcal").bold() }
                if meal.grams > 350 { Text("\(Int(meal.grams)) g/ml é bastante: um copo comum tem ~240 ml e uma fatia de pão ~25 g.").font(.caption).foregroundStyle(.orange) }
            }
            Button("Salvar") { store.save { $0.meals.removeAll { $0.id == meal.id }; $0.meals.append(meal) }; if store.issue == nil { done() } }
                .disabled(meal.name.isEmpty || !(0.01...100000).contains(meal.grams) || ![meal.kcal, meal.protein, meal.carbs, meal.fat].allSatisfy { (0...10000).contains($0) })
        }.softBackground().navigationTitle("Cadastrar manualmente")
    }
}
