import SwiftUI

extension RunSegment.Kind {
    var label: String { switch self { case .run: "Correndo"; case .walk: "Caminhando"; case .stop: "Parado" } }
    var symbol: String { switch self { case .run: "figure.run"; case .walk: "figure.walk"; case .stop: "pause.fill" } }
    var color: Color {
        switch self {
        case .run: Color(red: 0.98, green: 0.42, blue: 0.13)
        case .walk: Color(red: 0.35, green: 0.62, blue: 0.95)
        case .stop: Color.gray
        }
    }
}

/// Resumo: quanto foi corrida de verdade, quanto foi caminhada e quantas vezes parou.
struct RunBreakdownPanel: View {
    var run: RunRecord
    var body: some View {
        let b = RunMath.breakdown(run.points)
        if b.segments.count > 0 {
            let r = b.total(.run), w = b.total(.walk), st = b.total(.stop)
            let all = max(1, b.segments.reduce(0) { $0 + $1.duration })
            VStack(alignment: .leading, spacing: 12) {
                Text("Corrida × caminhada").font(.headline).foregroundStyle(ink)
                // Linha do tempo colorida.
                GeometryReader { g in
                    HStack(spacing: 1.5) {
                        ForEach(Array(b.segments.enumerated()), id: \.offset) { _, s in
                            Rectangle().fill(s.kind.color).frame(width: max(2, g.size.width * s.duration / all - 1.5))
                        }
                    }
                }
                .frame(height: 14).clipShape(Capsule())
                HStack(spacing: 10) {
                    block(.run, distance: r.distance, duration: r.duration, pace: b.runPace)
                    block(.walk, distance: w.distance, duration: w.duration, pace: w.distance >= 50 ? w.duration / (w.distance / 1000) : nil)
                }
                HStack {
                    Label("\(b.breaks) \(b.breaks == 1 ? "pausa" : "pausas") na corrida", systemImage: "arrow.triangle.branch").font(.subheadline.weight(.medium))
                    Spacer()
                    Text("\(Int((b.runShare * 100).rounded()))% correndo").font(.subheadline.weight(.semibold)).foregroundStyle(RunSegment.Kind.run.color)
                }.foregroundStyle(ink)
                if st.duration >= 20 { Text("Parado: \(RunMath.clock(st.duration))").font(.caption).foregroundStyle(muted) }
                Text("Ritmo de corrida efetivo = só os trechos correndo (acima de ~8:00/km). Trechos de menos de 20 s contam junto com o vizinho.")
                    .font(.caption2).foregroundStyle(muted)
            }.panel()
        }
    }
    private func block(_ k: RunSegment.Kind, distance: Double, duration: Double, pace: Double?) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(k.label, systemImage: k.symbol).font(.caption.weight(.semibold)).foregroundStyle(k.color)
            Text(String(format: "%.2f km", distance / 1000).replacingOccurrences(of: ".", with: ",")).font(.system(.title3, design: .rounded).bold()).foregroundStyle(ink)
            Text(RunMath.clock(duration) + " · " + RunMath.pace(pace) + "/km").font(.caption.monospacedDigit()).foregroundStyle(muted)
        }.frame(maxWidth: .infinity, alignment: .leading).padding(12)
        .background(k.color.opacity(0.1), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

/// Na corrida ao vivo: o que você está fazendo agora e quantas pausas para caminhar.
struct LiveRunMode: View {
    var points: [RunPoint]
    var body: some View {
        let b = RunMath.breakdown(points)
        if let now = b.segments.last {
            HStack(spacing: 10) {
                Label(now.kind.label, systemImage: now.kind.symbol).font(.subheadline.weight(.bold)).foregroundStyle(.white)
                    .padding(.horizontal, 12).padding(.vertical, 7).background(now.kind.color, in: Capsule())
                    .contentTransition(.symbolEffect(.replace)).animation(.spring, value: now.kind)
                Text("\(b.breaks) \(b.breaks == 1 ? "pausa" : "pausas") · \(Int((b.runShare * 100).rounded()))% correndo")
                    .font(.caption.weight(.medium)).foregroundStyle(muted)
                if let p = b.runPace { Text("corrida \(RunMath.pace(p))/km").font(.caption.monospacedDigit()).foregroundStyle(muted) }
            }
        }
    }
}
