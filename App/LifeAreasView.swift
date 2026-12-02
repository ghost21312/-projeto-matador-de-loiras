import SwiftUI

/// Efeito de uma atividade nas áreas (+0,5 Felicidade, −0,3 Saúde…).
struct EffectChips: View {
    var effects: [Double]
    static let short = ["Felicidade", "Saúde", "Propósito", "Disciplina", "Relações", "Finanças"]
    var body: some View {
        FlowLayout(spacing: 6) {
            ForEach(Array(effects.enumerated()).filter { abs($0.element) >= 0.05 }, id: \.offset) { i, v in
                Text("\(v > 0 ? "+" : "−")\(String(format: "%.1f", abs(v * LifeAreas.extraWeight)).replacingOccurrences(of: ".", with: ",")) \(Self.short[i])")
                    .font(.caption.weight(.semibold)).padding(.horizontal, 9).padding(.vertical, 5)
                    .background(v > 0 ? mint : rose, in: Capsule()).foregroundStyle(v > 0 ? accentInk : Tone.rose.ink)
            }
        }
    }
}

/// As 6 áreas da vida: o que você sente × o que o app mede pelo que você faz.
struct LifeAreasView: View {
    @EnvironmentObject var store: Store
    @State private var checking = false
    var body: some View {
        let measured = LifeAreas.measured(store.db)
        let felt = LifeAreas.felt(store.db)
        let last = store.db.reviews.map(\.date).max()
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("A nota do app sobe devagar quando você cumpre as metas de cada área e cai quando deixa de cumprir. Atividades extras somam ou tiram, e sua autoavaliação puxa a nota para o que você sente.")
                    .font(.subheadline).foregroundStyle(muted)
                ForEach(0..<6, id: \.self) { a in
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text(Database.areas[a]).font(.headline).foregroundStyle(ink)
                            Spacer()
                            Text(String(format: "%.1f", measured[a]).replacingOccurrences(of: ".", with: ",")).font(.system(.title2, design: .rounded).bold()).foregroundStyle(ink)
                        }
                        bar("App mede", measured[a], accent)
                        bar("Você sente", felt[a], Tone.lilac.ink.opacity(0.7))
                        let gap = measured[a] - felt[a]
                        if abs(gap) >= 1.5 {
                            Text(gap > 0 ? "Seus hábitos estão melhores do que você sente. Vale reavaliar." : "Você se sente melhor do que os hábitos mostram. Que tal colocar metas nessa área?")
                                .font(.caption).foregroundStyle(muted)
                        }
                    }.panel()
                }
                DisclosureGroup("De onde vêm esses números") {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Os efeitos de cada atividade seguem estas referências. Vários são estudos observacionais: mostram associação, não garantia.").font(.caption).foregroundStyle(muted)
                        ForEach(Evidence.sources.sorted { $0.key < $1.key }, id: \.key) { item in
                            Text("• " + item.value).font(.caption).foregroundStyle(ink)
                        }
                    }.padding(.top, 6)
                }.font(.subheadline.weight(.semibold)).tint(accentInk).panel()
                Button(last.map { "Atualizar como me sinto (última: \($0.formatted(.relative(presentation: .named))))" } ?? "Avaliar como me sinto hoje") { checking = true }
                    .buttonStyle(SoftButtonStyle())
                let extras = (store.db.extras ?? []).sorted { $0.date > $1.date }
                if !extras.isEmpty {
                    Text("Atividades extras").font(.title3.bold()).foregroundStyle(ink).padding(.top, 6)
                    ForEach(extras.prefix(30)) { e in
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text(e.emoji ?? "⭐️").font(.title2)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(e.title).font(.subheadline.weight(.semibold)).foregroundStyle(ink)
                                    Text(e.date.formatted(.dateTime.day().month(.abbreviated).hour().minute()) + " · \(e.minutes) min" + (e.kcal.map { " · ≈ \($0) kcal" } ?? "")).font(.caption).foregroundStyle(muted)
                                }
                                Spacer()
                                if e.points > 0 { Text("+\(e.points) pts").font(.caption.weight(.bold)).foregroundStyle(accentInk) }
                            }
                            EffectChips(effects: e.effects)
                            if let why = e.why { Text(why).font(.caption).foregroundStyle(muted) }
                            SourcesLine(keys: e.sources ?? [])
                        }.panel()
                        .contextMenu { Button("Excluir", systemImage: "trash", role: .destructive) { store.save { $0.extras?.removeAll { $0.id == e.id } } } }
                    }
                }
            }.padding()
        }
        .background(paper).navigationTitle("Áreas da vida")
        .sheet(isPresented: $checking) { FeelingCheck(start: felt) }
    }
    private func bar(_ title: String, _ v: Double, _ color: Color) -> some View {
        HStack(spacing: 8) {
            Text(title).font(.caption).foregroundStyle(muted).frame(width: 74, alignment: .leading)
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(Tone.gray.fill)
                    Capsule().fill(color).frame(width: g.size.width * v / 10)
                }
            }.frame(height: 10)
            Text(String(format: "%.1f", v).replacingOccurrences(of: ".", with: ",")).font(.caption.monospacedDigit()).foregroundStyle(muted).frame(width: 30)
        }
    }
}

/// Autoavaliação rápida (0 a 10 em cada área).
struct FeelingCheck: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) var dismiss
    @State var start: [Double]
    @State private var note = ""
    var body: some View {
        NavigationStack {
            Form {
                ForEach(0..<6, id: \.self) { a in
                    VStack(alignment: .leading) {
                        HStack { Text(Database.areas[a]); Spacer(); Text("\(Int(start[a].rounded()))").bold() }
                        Slider(value: $start[a], in: 0...10, step: 1).tint(accent)
                    }
                }
                TextField("O que mudou? (opcional)", text: $note, axis: .vertical)
            }
            .softBackground().navigationTitle("Como você está?").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Salvar") { let a = start, n = note; store.save { $0.reviews.append(Review(date: .now, answers: a, evidence: n)) }; dismiss() }
                }
            }
        }
    }
}

/// Resumo no Hoje: extras de hoje e atalho para as áreas.
struct LifeAreasCard: View {
    @EnvironmentObject var store: Store
    var body: some View {
        let measured = LifeAreas.measured(store.db)
        let today = (store.db.extras ?? []).filter { Calendar.current.isDateInToday($0.date) }
        NavigationLink(destination: LifeAreasView()) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Áreas da vida").font(.headline).foregroundStyle(ink)
                    Spacer()
                    Image(systemName: "chevron.right").foregroundStyle(muted)
                }
                HStack(spacing: 6) {
                    ForEach(0..<6, id: \.self) { a in
                        VStack(spacing: 3) {
                            Text(String(format: "%.1f", measured[a]).replacingOccurrences(of: ".", with: ",")).font(.system(.subheadline, design: .rounded).bold()).foregroundStyle(ink)
                            Text(EffectChips.short[a]).font(.system(size: 9)).foregroundStyle(muted).lineLimit(1).minimumScaleFactor(0.7)
                        }.frame(maxWidth: .infinity)
                    }
                }
                ForEach(today) { e in
                    HStack { Text(e.emoji ?? "⭐️"); Text(e.title).font(.subheadline).foregroundStyle(ink); Spacer(); if e.points > 0 { Text("+\(e.points) pts extras").font(.caption.weight(.bold)).foregroundStyle(accentInk) } }
                }
            }.panel()
        }.buttonStyle(PressScale())
    }
}

/// "Base: OMS 2020 · Holt-Lunstad 2010" (toque para ver a referência completa).
struct SourcesLine: View {
    var keys: [String]
    @State private var open = false
    var body: some View {
        let known = keys.compactMap { k in Evidence.sources[k].map { (k, $0) } }
        if !known.isEmpty {
            Button { withAnimation { open.toggle() } } label: {
                VStack(alignment: .leading, spacing: 4) {
                    Label("Base: " + known.map { $0.1.components(separatedBy: " – ").first ?? $0.0 }.joined(separator: " · "), systemImage: "books.vertical")
                        .font(.caption2.weight(.semibold)).foregroundStyle(accentInk).multilineTextAlignment(.leading)
                    if open { ForEach(known, id: \.0) { Text("• " + $0.1).font(.caption2).foregroundStyle(muted).multilineTextAlignment(.leading) } }
                }
            }.buttonStyle(.plain)
        }
    }
}
