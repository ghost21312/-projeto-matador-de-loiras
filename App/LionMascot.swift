import SwiftUI
import UserNotifications

/// Leãozinho do assistente: flutua, pisca e mexe a juba; pensando, olha para cima e a juba gira devagar.
struct LionMascot: View {
    var size: CGFloat = 92
    var thinking = false
    var listening = false
    /// false = parado (ex.: na barra de abas, para não gastar bateria).
    var animated = true
    @Environment(\.accessibilityReduceMotion) private var reduce

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: reduce || !animated)) { ctx in
            let t = reduce || !animated ? 1 : ctx.date.timeIntervalSinceReferenceDate
            let bob = sin(t * 2.1) * size * 0.035
            let blink = Self.blink(t)
            let spin = thinking ? t * 40 : sin(t * 1.3) * 6
            let pulse = listening ? 1 + 0.06 * sin(t * 8) : 1
            ZStack {
                mane.rotationEffect(.degrees(spin)).scaleEffect(pulse)
                ears
                face(blink: blink, lookUp: thinking)
            }
            .frame(width: size, height: size)
            .offset(y: bob)
            .shadow(color: .orange.opacity(0.35), radius: size * 0.18, y: size * 0.06)
        }
        .frame(width: size, height: size * 1.08)
        .accessibilityLabel("Leão, seu assistente")
    }

    /// Pisca rápido a cada ~3,5 s.
    static func blink(_ t: Double) -> CGFloat {
        let phase = t.truncatingRemainder(dividingBy: 3.5)
        return phase < 0.12 ? max(0.1, abs(phase - 0.06) / 0.06) : 1
    }

    private var mane: some View {
        ZStack {
            ForEach(0..<12, id: \.self) { i in
                Ellipse()
                    .fill(LinearGradient(colors: [Color(red: 1, green: 0.62, blue: 0.2), Color(red: 0.86, green: 0.38, blue: 0.1)], startPoint: .top, endPoint: .bottom))
                    .frame(width: size * 0.34, height: size * 0.46)
                    .offset(y: -size * 0.3)
                    .rotationEffect(.degrees(Double(i) * 30))
            }
            Circle().fill(Color(red: 0.95, green: 0.52, blue: 0.16)).frame(width: size * 0.78)
        }
    }

    private var ears: some View {
        HStack(spacing: size * 0.36) {
            ForEach(0..<2, id: \.self) { _ in
                Circle().fill(Color(red: 1, green: 0.85, blue: 0.55))
                    .overlay(Circle().fill(Color(red: 0.98, green: 0.7, blue: 0.6)).padding(size * 0.035))
                    .frame(width: size * 0.17)
            }
        }.offset(y: -size * 0.24)
    }

    private func face(blink: CGFloat, lookUp: Bool) -> some View {
        ZStack {
            Circle().fill(RadialGradient(colors: [Color(red: 1, green: 0.92, blue: 0.7), Color(red: 1, green: 0.82, blue: 0.5)], center: .init(x: 0.4, y: 0.35), startRadius: 2, endRadius: size * 0.4))
                .frame(width: size * 0.6)
            // Olhos
            HStack(spacing: size * 0.13) {
                ForEach(0..<2, id: \.self) { _ in
                    Capsule().fill(Color(red: 0.16, green: 0.11, blue: 0.08))
                        .frame(width: size * 0.065, height: size * 0.1)
                        .scaleEffect(x: 1, y: blink)
                }
            }.offset(y: lookUp ? -size * 0.07 : -size * 0.03)
            // Bochechas
            HStack(spacing: size * 0.26) {
                ForEach(0..<2, id: \.self) { _ in Circle().fill(Color(red: 1, green: 0.6, blue: 0.55).opacity(0.55)).frame(width: size * 0.08) }
            }.offset(y: size * 0.06)
            // Focinho e boca
            VStack(spacing: size * 0.005) {
                Ellipse().fill(Color(red: 0.45, green: 0.25, blue: 0.15)).frame(width: size * 0.08, height: size * 0.05)
                Image(systemName: "chevron.compact.down").font(.system(size: size * 0.09, weight: .semibold))
                    .foregroundStyle(Color(red: 0.45, green: 0.25, blue: 0.15))
            }.offset(y: size * 0.08)
        }
    }
}

/// Nome do leão (a pessoa pode trocar tocando no nome).
enum LionName {
    static let key = "mdl.assistantName"
    static var current: String { UserDefaults.standard.string(forKey: key).flatMap { $0.isEmpty ? nil : $0 } ?? "Leo" }
}

/// Pílula com o nome embaixo do leão.
struct LionHeader: View {
    var thinking: Bool
    var listening: Bool
    @AppStorage(LionName.key) private var name = "Leo"
    @State private var renaming = false
    @State private var draft = ""
    var body: some View {
        VStack(spacing: -6) {
            LionMascot(size: 74, thinking: thinking, listening: listening)
            Button { draft = name; renaming = true } label: {
                Text(name.isEmpty ? "Leo" : name).font(.headline).foregroundStyle(.white)
                    .padding(.horizontal, 16).padding(.vertical, 7)
                    .background(.ultraThinMaterial, in: Capsule())
                    .overlay(Capsule().strokeBorder(.white.opacity(0.12)))
            }.buttonStyle(.plain)
        }
        .alert("Nome do seu assistente", isPresented: $renaming) {
            TextField("Leo", text: $draft)
            Button("Salvar") { name = String(draft.trimmingCharacters(in: .whitespaces).prefix(20)) }
            Button("Cancelar", role: .cancel) {}
        }
    }
}

/// Bolinha "digitando" do leão.
struct TypingDots: View {
    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 20)) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate
            HStack(spacing: 6) {
                LionMascot(size: 28, animated: false)
                ForEach(0..<3, id: \.self) { i in
                    Circle().fill(.white.opacity(0.35 + 0.45 * max(0, sin(t * 6 - Double(i) * 0.8)))).frame(width: 9, height: 9)
                }
            }
            .padding(.horizontal, 16).padding(.vertical, 12)
            .background(Color(white: 0.14), in: Capsule())
        }
    }
}

/// Desenho do Leo em PNG para as notificações ("O Leo está te chamando").
enum LionArt {
    static var file: URL { FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appending(path: "leo-v1.png") }
    /// Gera o PNG uma vez (chamar com o app aberto).
    @MainActor static func prepare() {
        guard !FileManager.default.fileExists(atPath: file.path) else { return }
        let view = ZStack {
            Circle().fill(LinearGradient(colors: [Color(red: 1, green: 0.8, blue: 0.45), Color(red: 0.98, green: 0.55, blue: 0.2)], startPoint: .top, endPoint: .bottom))
            LionMascot(size: 150, animated: false)
        }.frame(width: 200, height: 200)
        let r = ImageRenderer(content: view); r.scale = 2
        if let data = r.uiImage?.pngData() { try? data.write(to: file) }
    }
    /// O iOS move o arquivo do anexo: manda uma cópia nova a cada notificação.
    static func attachment() -> UNNotificationAttachment? {
        guard FileManager.default.fileExists(atPath: file.path) else { return nil }
        let copy = FileManager.default.temporaryDirectory.appending(path: "leo-\(UUID().uuidString).png")
        guard (try? FileManager.default.copyItem(at: file, to: copy)) != nil else { return nil }
        return try? UNNotificationAttachment(identifier: "leo", url: copy)
    }
}


/// Só para as capturas automáticas: o Leo grande e sozinho (fundo do app ou fundo magenta para recorte).
struct MascotPoster: View {
    static var mode: Bool? {
        let a = ProcessInfo.processInfo.arguments
        return a.contains("-mdl-mascot-key") ? true : a.contains("-mdl-mascot") ? false : nil
    }
    var key: Bool
    var body: some View {
        ZStack {
            (key ? Color(red: 1, green: 0, blue: 1) : paper).ignoresSafeArea()
            LionMascot(size: 330, animated: false)
        }.statusBarHidden()
    }
}
