import SwiftUI

/// Cardio dentro do treino: tipo, minutos, velocidade e inclinação (esteira).
struct CardioSheet: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    var onAdd: (CardioBlock) -> Void
    @State private var block = CardioBlock()
    @State private var speedText = ""
    @State private var inclineText = ""

    private func number(_ t: String) -> Double? { Double(t.replacingOccurrences(of: ",", with: ".")) }
    private var filled: CardioBlock {
        var b = block
        b.speed = b.kind == .esteira ? number(speedText).flatMap { (0.5...30).contains($0) ? $0 : nil } : nil
        b.incline = b.kind == .esteira ? number(inclineText).flatMap { (0...30).contains($0) ? $0 : nil } : nil
        b.kcal = TrainingMath.cardioCalories(b, weightKg: Double(store.db.profile.weight.replacingOccurrences(of: ",", with: ".")))
        return b
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Aparelho", selection: $block.kind) {
                        ForEach(CardioBlock.Kind.allCases, id: \.self) { Label($0.title, systemImage: $0.symbol).tag($0) }
                    }
                    Stepper(value: $block.minutes, in: 1...180, step: 1) {
                        LabeledContent("Tempo", value: "\(block.minutes) min")
                    }
                    HStack { ForEach([10, 15, 20, 30, 45], id: \.self) { m in
                        Button("\(m)") { block.minutes = m }.buttonStyle(.bordered).tint(block.minutes == m ? .green : .gray)
                    } }
                }
                if block.kind == .esteira {
                    Section {
                        LabeledContent("Velocidade (km/h)") { TextField("6,1", text: $speedText).keyboardType(.decimalPad).multilineTextAlignment(.trailing) }
                        LabeledContent("Inclinação (%)") { TextField("0", text: $inclineText).keyboardType(.decimalPad).multilineTextAlignment(.trailing) }
                    } footer: { Text("Até 8 km/h conta como caminhada, acima disso como corrida.") }
                }
                Section {
                    LabeledContent("Gasto estimado", value: filled.kcal.map { "≈ \($0) kcal" } ?? "Informe seu peso no perfil")
                }
            }
            .navigationTitle("Adicionar cardio").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Adicionar") { onAdd(filled); dismiss() }.fontWeight(.semibold) }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

/// Blocos de cardio do treino em andamento (segure para tirar).
struct CardioList: View {
    var workout: Workout
    var onRemove: (UUID) -> Void
    var body: some View {
        if let list = workout.cardio, !list.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text("Cardio").font(.title3.bold()).foregroundStyle(ink)
                ForEach(list) { c in
                    HStack(spacing: 12) {
                        Image(systemName: c.kind.symbol).font(.title3).foregroundStyle(Tone.blue.ink).frame(width: 40, height: 40).background(Tone.blue.fill, in: Circle())
                        VStack(alignment: .leading, spacing: 2) {
                            Text(c.summary).font(.subheadline.weight(.semibold)).foregroundStyle(ink)
                            if let k = c.kcal { Text("≈ \(k) kcal").font(.caption).foregroundStyle(muted) }
                        }
                        Spacer()
                        Button(role: .destructive) { onRemove(c.id) } label: { Image(systemName: "trash") }.buttonStyle(.borderless).accessibilityLabel("Tirar cardio")
                    }.panel()
                }
            }
        }
    }
}
