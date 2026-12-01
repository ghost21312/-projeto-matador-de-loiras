import SwiftUI

/// Mapa muscular anatômico (frente e costas) colorido pelo volume de séries.
/// Desenhos: react-native-body-highlighter (MIT, © 2022 ELABBASSI Hicham), convertidos para App/BodyMap.json.
struct MuscleMap: View {
    var volume: [Muscle: Double]
    @Environment(\.accessibilityReduceMotion) var reduce

    struct Region { var slug: String; var path: Path }
    struct View2D { var regions: [Region]; var bounds: CGRect }

    /// Músculos de cada região do desenho.
    static let muscles: [String: [Muscle]] = [
        "chest": [.chest], "abs": [.abdominals], "obliques": [.abdominals], "biceps": [.biceps], "triceps": [.triceps],
        "forearm": [.forearms], "deltoids": [.shoulders], "trapezius": [.traps], "upper-back": [.lats, .middleBack],
        "lower-back": [.lowerBack], "gluteal": [.glutes], "hamstring": [.hamstrings], "quadriceps": [.quadriceps],
        "calves": [.calves], "tibialis": [.calves], "adductors": [.adductors, .abductors], "neck": [.neck]]

    static let views: (front: View2D, back: View2D) = {
        struct Item: Decodable { var slug: String; var paths: [String] }
        struct File: Decodable { var front: [Item]; var back: [Item] }
        guard let url = Bundle.main.url(forResource: "BodyMap", withExtension: "json"),
              let data = try? Data(contentsOf: url), let file = try? JSONDecoder().decode(File.self, from: data) else {
            return (View2D(regions: [], bounds: .zero), View2D(regions: [], bounds: .zero))
        }
        func build(_ items: [Item]) -> View2D {
            var regions: [Region] = []
            var bounds = CGRect.null
            for item in items { for d in item.paths { let p = parse(d); regions.append(Region(slug: item.slug, path: p)); bounds = bounds.union(p.boundingRect) } }
            return View2D(regions: regions, bounds: bounds)
        }
        return (build(file.front), build(file.back))
    }()

    /// Lê caminhos com comandos absolutos M, L, C, Q e Z (formato gerado pelo conversor).
    static func parse(_ d: String) -> Path {
        var path = Path()
        var numbers: [CGFloat] = []
        var command: Character = "M"
        func flush() {
            switch command {
            case "M": if numbers.count >= 2 { path.move(to: CGPoint(x: numbers[0], y: numbers[1])) }
            case "L": if numbers.count >= 2 { path.addLine(to: CGPoint(x: numbers[0], y: numbers[1])) }
            case "C": if numbers.count >= 6 { path.addCurve(to: CGPoint(x: numbers[4], y: numbers[5]), control1: CGPoint(x: numbers[0], y: numbers[1]), control2: CGPoint(x: numbers[2], y: numbers[3])) }
            case "Q": if numbers.count >= 4 { path.addQuadCurve(to: CGPoint(x: numbers[2], y: numbers[3]), control: CGPoint(x: numbers[0], y: numbers[1])) }
            case "Z": path.closeSubpath()
            default: break
            }
            numbers = []
        }
        var token = ""
        for ch in d {
            if "MLCQZ".contains(ch) {
                if !token.isEmpty, let v = Double(token) { numbers.append(CGFloat(v)) }; token = ""
                flush(); command = ch
                if ch == "Z" { flush() }
            } else if ch == " " {
                if !token.isEmpty, let v = Double(token) { numbers.append(CGFloat(v)) }; token = ""
            } else { token.append(ch) }
        }
        if !token.isEmpty, let v = Double(token) { numbers.append(CGFloat(v)) }
        flush()
        return path
    }

    /// Escala de cor: cinza (sem treino) → amarelo → laranja → vermelho → roxo.
    static func color(_ level: Double) -> Color {
        guard level > 0 else { return Color(red: 0.86, green: 0.86, blue: 0.89) }
        let stops: [(Double, (Double, Double, Double))] = [(0, (0.99, 0.86, 0.40)), (0.35, (0.98, 0.62, 0.27)), (0.7, (0.91, 0.30, 0.28)), (1, (0.56, 0.29, 0.80))]
        let l = min(1, level)
        for i in 1..<stops.count where l <= stops[i].0 {
            let (a, ca) = stops[i - 1], (b, cb) = stops[i]
            let t = (l - a) / (b - a)
            return Color(red: ca.0 + (cb.0 - ca.0) * t, green: ca.1 + (cb.1 - ca.1) * t, blue: ca.2 + (cb.2 - ca.2) * t)
        }
        return Color(red: 0.56, green: 0.29, blue: 0.80)
    }

    var peak: Double { max(1, volume.values.max() ?? 1) }
    func level(_ slug: String) -> Double { (Self.muscles[slug] ?? []).map { volume[$0] ?? 0 }.max().map { $0 / peak } ?? -1 }

    var body: some View {
        VStack(spacing: 14) {
            HStack(spacing: 12) {
                figure(Self.views.front, label: "Frente")
                figure(Self.views.back, label: "Costas")
            }
            legend
        }
        .animation(reduce ? nil : .easeInOut(duration: 0.5), value: volume)
    }

    private func figure(_ view: View2D, label: String) -> some View {
        VStack(spacing: 6) {
            Canvas { ctx, size in
                guard !view.bounds.isNull, view.bounds.width > 0 else { return }
                let k = min(size.width / view.bounds.width, size.height / view.bounds.height)
                let dx = (size.width - view.bounds.width * k) / 2 - view.bounds.minX * k
                let dy = (size.height - view.bounds.height * k) / 2 - view.bounds.minY * k
                let transform = CGAffineTransform(a: k, b: 0, c: 0, d: k, tx: dx, ty: dy)
                for region in view.regions {
                    let lvl = level(region.slug)
                    let fill = lvl < 0 ? Color(red: 0.90, green: 0.90, blue: 0.92) : Self.color(lvl)
                    let p = region.path.applying(transform)
                    ctx.fill(p, with: .color(fill))
                    ctx.stroke(p, with: .color(.white.opacity(0.85)), lineWidth: 0.6)
                }
            }
            .aspectRatio(view.bounds.isNull || view.bounds.height == 0 ? 0.5 : view.bounds.width / view.bounds.height, contentMode: .fit)
            Text(label).font(.caption).foregroundStyle(muted)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Mapa muscular, \(label.lowercased())")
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
