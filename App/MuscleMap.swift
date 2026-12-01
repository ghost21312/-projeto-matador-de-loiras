import SwiftUI

/// Silhueta simplificada (frente e costas) com cada região colorida pelo volume de séries.
struct MuscleMap: View {
    var volume: [Muscle: Double]
    @Environment(\.accessibilityReduceMotion) var reduce

    enum Form { case ellipse, capsule, round }
    struct Region { var muscle: Muscle?; var rect: CGRect; var form: Form }
    static func r(_ m: Muscle?, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ f: Form = .capsule) -> Region { Region(muscle: m, rect: CGRect(x: x, y: y, width: w, height: h), form: f) }

    // Coordenadas num quadro de 100 × 200.
    static let silhouette: [Region] = [r(nil, 40, 2, 20, 22, .ellipse), r(nil, 44, 22, 12, 8, .round)]
    static let front: [Region] = silhouette + [
        r(.traps, 38, 26, 24, 6, .round), r(.shoulders, 22, 30, 16, 15, .ellipse), r(.shoulders, 62, 30, 16, 15, .ellipse),
        r(.chest, 33, 32, 17, 16, .round), r(.chest, 50, 32, 17, 16, .round),
        r(.biceps, 18, 45, 11, 21), r(.biceps, 71, 45, 11, 21), r(.forearms, 14, 67, 10, 26), r(.forearms, 76, 67, 10, 26),
        r(.abdominals, 41, 49, 18, 34, .round), r(.abdominals, 34, 52, 6, 26), r(.abdominals, 60, 52, 6, 26),
        r(.abductors, 29, 86, 7, 18), r(.abductors, 64, 86, 7, 18), r(.adductors, 45, 92, 4, 24), r(.adductors, 51, 92, 4, 24),
        r(.quadriceps, 32, 88, 13, 50), r(.quadriceps, 55, 88, 13, 50), r(.calves, 34, 144, 11, 40), r(.calves, 55, 144, 11, 40),
    ]
    static let back: [Region] = silhouette + [
        r(.traps, 37, 26, 26, 18, .round), r(.shoulders, 22, 30, 16, 15, .ellipse), r(.shoulders, 62, 30, 16, 15, .ellipse),
        r(.lats, 31, 40, 14, 30), r(.lats, 55, 40, 14, 30), r(.middleBack, 45, 44, 10, 20, .round), r(.lowerBack, 41, 66, 18, 14, .round),
        r(.triceps, 18, 45, 11, 21), r(.triceps, 71, 45, 11, 21), r(.forearms, 14, 67, 10, 26), r(.forearms, 76, 67, 10, 26),
        r(.glutes, 33, 82, 17, 17, .round), r(.glutes, 50, 82, 17, 17, .round),
        r(.hamstrings, 33, 101, 13, 38), r(.hamstrings, 54, 101, 13, 38), r(.calves, 34, 142, 12, 40), r(.calves, 54, 142, 12, 40),
    ]

    /// Escala de cor: cinza (sem treino) → amarelo → laranja → vermelho → roxo.
    static func color(_ level: Double) -> Color {
        guard level > 0 else { return Color(red: 0.90, green: 0.90, blue: 0.92) }
        let stops: [(Double, Color)] = [(0, Color(red: 0.99, green: 0.88, blue: 0.45)), (0.35, Color(red: 0.98, green: 0.66, blue: 0.30)),
                                        (0.7, Color(red: 0.92, green: 0.33, blue: 0.30)), (1, Color(red: 0.58, green: 0.30, blue: 0.80))]
        let l = min(1, level)
        for i in 1..<stops.count where l <= stops[i].0 {
            let (a, ca) = stops[i - 1], (b, cb) = stops[i]
            let t = (l - a) / (b - a)
            return blend(ca, cb, t)
        }
        return stops.last!.1
    }
    static func blend(_ a: Color, _ b: Color, _ t: Double) -> Color {
        let ua = UIColor(a), ub = UIColor(b)
        var (r1, g1, b1, a1, r2, g2, b2, a2): (CGFloat, CGFloat, CGFloat, CGFloat, CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 0, 0, 0, 0, 0)
        ua.getRed(&r1, green: &g1, blue: &b1, alpha: &a1); ub.getRed(&r2, green: &g2, blue: &b2, alpha: &a2)
        let k = CGFloat(t)
        return Color(red: r1 + (r2 - r1) * k, green: g1 + (g2 - g1) * k, blue: b1 + (b2 - b1) * k)
    }

    var peak: Double { max(1, volume.values.max() ?? 1) }

    var body: some View {
        VStack(spacing: 14) {
            HStack(spacing: 18) {
                figure(Self.front, label: "Frente")
                figure(Self.back, label: "Costas")
            }
            legend
        }
    }

    private func figure(_ regions: [Region], label: String) -> some View {
        VStack(spacing: 6) {
            GeometryReader { geo in
                let k = min(geo.size.width / 100, geo.size.height / 200)
                let ox = (geo.size.width - 100 * k) / 2
                ZStack(alignment: .topLeading) {
                    ForEach(Array(regions.enumerated()), id: \.offset) { item in
                        let region = item.element
                        let fill = region.muscle.map { Self.color((volume[$0] ?? 0) / peak) } ?? Color(red: 0.86, green: 0.86, blue: 0.89)
                        shape(region.form)
                            .fill(fill)
                            .overlay(shape(region.form).stroke(.white.opacity(0.9), lineWidth: 1))
                            .frame(width: region.rect.width * k, height: region.rect.height * k)
                            .position(x: ox + region.rect.midX * k, y: region.rect.midY * k)
                            .animation(reduce ? nil : .easeInOut(duration: 0.6).delay(Double(item.offset) * 0.01), value: fill.description)
                    }
                }
            }
            .aspectRatio(0.5, contentMode: .fit)
            Text(label).font(.caption).foregroundStyle(muted)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Mapa muscular, \(label.lowercased())")
    }

    private func shape(_ form: Form) -> AnyShape {
        switch form {
        case .ellipse: AnyShape(Ellipse())
        case .capsule: AnyShape(Capsule())
        case .round: AnyShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
        }
    }

    private var legend: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Text("Menos").font(.caption2).foregroundStyle(muted)
                LinearGradient(colors: [0.01, 0.35, 0.7, 1].map(Self.color), startPoint: .leading, endPoint: .trailing).frame(height: 8).clipShape(Capsule())
                Text("Mais").font(.caption2).foregroundStyle(muted)
            }
            let top = volume.sorted { $0.value > $1.value }.prefix(6)
            if top.isEmpty { Text("Nenhum treino no período.").font(.caption).foregroundStyle(muted) }
            else {
                FlowLayout(spacing: 6) {
                    ForEach(top.map(\.key), id: \.self) { m in
                        let v = volume[m] ?? 0
                        Text("\(m.name) · \(v, specifier: v == v.rounded() ? "%.0f" : "%.1f") séries").font(.caption.weight(.medium))
                            .padding(.horizontal, 10).padding(.vertical, 6).background(Self.color(v / peak).opacity(0.35), in: Capsule()).foregroundStyle(ink)
                    }
                }
            }
        }
    }
}
