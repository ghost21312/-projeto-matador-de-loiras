import SwiftUI
import UniformTypeIdentifiers

/// Adesivo sem fundo (PNG transparente) para colar em cima de uma foto no Story, como o do Strava.
enum Sticker {
    static let orange = Color(red: 0.98, green: 0.42, blue: 0.13)

    @MainActor static func render<V: View>(_ view: V, width: CGFloat = 1080) -> UIImage? {
        let r = ImageRenderer(content: view.frame(width: width))
        r.isOpaque = false
        r.scale = 1
        return r.uiImage
    }
    @MainActor static func run(_ run: RunRecord) -> UIImage? { render(RunStickerView(run: run)) }
    @MainActor static func workout(_ w: Workout) -> UIImage? { render(WorkoutStickerView(workout: w)) }

    /// Salva o PNG num arquivo (mantém a transparência ao compartilhar).
    static func file(_ image: UIImage, name: String) -> URL? {
        guard let data = image.pngData() else { return nil }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(name + ".png")
        try? data.write(to: url)
        return url
    }
}

/// Rota desenhada só com a linha (sem mapa), proporcional à latitude.
struct RouteShape: Shape {
    var points: [RunPoint]
    func path(in rect: CGRect) -> Path {
        guard points.count > 1 else { return Path() }
        let lat0 = points.map(\.lat).reduce(0, +) / Double(points.count)
        let k = cos(lat0 * .pi / 180)
        let xs = points.map { $0.lon * k }, ys = points.map { -$0.lat }
        guard let minX = xs.min(), let maxX = xs.max(), let minY = ys.min(), let maxY = ys.max() else { return Path() }
        let w = max(maxX - minX, 1e-9), h = max(maxY - minY, 1e-9)
        let scale = min(rect.width / w, rect.height / h)
        let ox = rect.minX + (rect.width - w * scale) / 2, oy = rect.minY + (rect.height - h * scale) / 2
        var p = Path()
        for i in points.indices {
            let pt = CGPoint(x: ox + (xs[i] - minX) * scale, y: oy + (ys[i] - minY) * scale)
            i == 0 ? p.move(to: pt) : p.addLine(to: pt)
        }
        return p
    }
}

struct RunStickerView: View {
    var run: RunRecord
    var body: some View {
        VStack(spacing: 44) {
            if run.points.count > 1 {
                RouteShape(points: run.points)
                    .stroke(Sticker.orange, style: StrokeStyle(lineWidth: 16, lineCap: .round, lineJoin: .round))
                    .frame(width: 860, height: 560)
                    .shadow(color: .black.opacity(0.25), radius: 6)
            }
            Text("MEDELLIN").font(.system(size: 74, weight: .black, design: .rounded)).tracking(4)
            HStack(alignment: .top, spacing: 70) {
                stat("Distância", String(format: "%.2f km", run.distance / 1000).replacingOccurrences(of: ".", with: ","))
                stat("Ritmo", RunMath.pace(run.paceSecondsPerKm) + " /km")
                stat("Tempo", Self.long(run.duration))
            }
        }
        .foregroundStyle(.white)
        .shadow(color: .black.opacity(0.35), radius: 8, y: 2)
        .padding(.vertical, 60)
    }
    static func long(_ s: Double) -> String {
        let t = Int(s.rounded()), h = t / 3600, m = (t % 3600) / 60, sec = t % 60
        return h > 0 ? "\(h)h \(m)min" : "\(m)min \(sec)s"
    }
    private func stat(_ title: String, _ value: String) -> some View {
        VStack(spacing: 6) {
            Text(title).font(.system(size: 34, weight: .semibold, design: .rounded)).opacity(0.9)
            Text(value).font(.system(size: 58, weight: .bold, design: .rounded))
        }
    }
}

struct WorkoutStickerView: View {
    var workout: Workout
    var body: some View {
        let minutes = Int((workout.end ?? .now).timeIntervalSince(workout.start) / 60)
        let top = workout.exercises.filter { $0.sets.contains(where: \.done) }.prefix(5)
        VStack(spacing: 36) {
            Image(systemName: "dumbbell.fill").font(.system(size: 120, weight: .bold)).foregroundStyle(Sticker.orange)
            Text(workout.routine.uppercased()).font(.system(size: 66, weight: .black, design: .rounded)).multilineTextAlignment(.center)
            HStack(alignment: .top, spacing: 70) {
                stat("Tempo", "\(minutes) min")
                stat("Séries", "\(workout.doneSets)")
                stat("Volume", "\(Int(workout.volume).formatted(.number.locale(Locale(identifier: "pt_BR")))) kg")
            }
            VStack(spacing: 10) {
                ForEach(Array(top), id: \.id) { e in
                    let best = e.sets.filter(\.done).max { ($0.weight ?? 0) < ($1.weight ?? 0) }
                    Text("\(e.sets.filter(\.done).count)× \(e.name)" + (best?.weight.map { " · \(String(format: "%g", $0)) kg" } ?? ""))
                        .font(.system(size: 36, weight: .semibold, design: .rounded))
                }
            }
            Text("MEDELLIN").font(.system(size: 50, weight: .black, design: .rounded)).tracking(4).opacity(0.9)
        }
        .foregroundStyle(.white)
        .shadow(color: .black.opacity(0.35), radius: 8, y: 2)
        .padding(.vertical, 60)
    }
    private func stat(_ title: String, _ value: String) -> some View {
        VStack(spacing: 6) {
            Text(title).font(.system(size: 34, weight: .semibold, design: .rounded)).opacity(0.9)
            Text(value).font(.system(size: 58, weight: .bold, design: .rounded))
        }
    }
}

/// Prévia do adesivo sobre fundo escuro/xadrez + copiar e compartilhar.
struct StickerSheet: View {
    var image: UIImage
    var name: String
    @Environment(\.dismiss) private var dismiss
    @State private var copied = false
    @State private var sharing = false
    @State private var darkPreview = true
    var body: some View {
        NavigationStack {
            VStack(spacing: 18) {
                Image(uiImage: image).resizable().scaledToFit().padding(20)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(darkPreview ? AnyShapeStyle(LinearGradient(colors: [Color(red: 0.25, green: 0.3, blue: 0.4), Color(red: 0.55, green: 0.6, blue: 0.68)], startPoint: .top, endPoint: .bottom)) : AnyShapeStyle(Color(white: 0.92)),
                                in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                Picker("Prévia", selection: $darkPreview) { Text("Sobre foto").tag(true); Text("Claro").tag(false) }.pickerStyle(.segmented)
                Button {
                    if let data = image.pngData() { UIPasteboard.general.setData(data, forPasteboardType: UTType.png.identifier) }
                    copied = true
                } label: { Label(copied ? "Copiado! Cole no Story" : "Copiar adesivo", systemImage: copied ? "checkmark" : "doc.on.doc").frame(maxWidth: .infinity) }
                    .buttonStyle(SoftButtonStyle())
                Button { sharing = true } label: { Label("Salvar ou compartilhar PNG", systemImage: "square.and.arrow.up").frame(maxWidth: .infinity) }
                    .buttonStyle(SoftButtonStyle(prominent: false))
                Text("No Instagram: abra o Story com sua foto, toque no campo de texto e cole — o adesivo entra sem fundo, dá para mover e aumentar.")
                    .font(.caption).foregroundStyle(muted).multilineTextAlignment(.center)
            }
            .padding(20).background(paper)
            .navigationTitle("Adesivo sem fundo").navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Fechar") { dismiss() } }
            .sheet(isPresented: $sharing) { ShareSheet(items: [Sticker.file(image, name: name) ?? image]) }
        }
    }
}
