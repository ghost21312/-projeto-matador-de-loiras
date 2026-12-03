import SwiftUI
import CoreLocation

/// Clima e mar agora, perto da pessoa (Open-Meteo: previsão e marine, gratuitos e sem chave).
enum OutdoorConditions {
    private static var cache: (date: Date, text: String)?

    static func current() async -> String? {
        if let cache, Date.now.timeIntervalSince(cache.date) < 20 * 60 { return cache.text }
        guard let loc = CLLocationManager().location?.coordinate else { return nil }
        let lat = String(format: "%.3f", loc.latitude), lon = String(format: "%.3f", loc.longitude)
        async let w = json("https://api.open-meteo.com/v1/forecast?latitude=\(lat)&longitude=\(lon)&current=temperature_2m,apparent_temperature,precipitation,weather_code,wind_speed_10m,wind_direction_10m,wind_gusts_10m,uv_index,is_day&hourly=precipitation_probability&forecast_hours=3&timezone=auto")
        async let m = json("https://marine-api.open-meteo.com/v1/marine?latitude=\(lat)&longitude=\(lon)&current=wave_height,wave_direction,wave_period,swell_wave_height,swell_wave_period,swell_wave_direction,sea_surface_temperature&timezone=auto")
        let (weather, marine) = await (w, m)
        var parts: [String] = []
        if let c = weather?["current"] as? [String: Any] {
            let rain = ((weather?["hourly"] as? [String: Any])?["precipitation_probability"] as? [Any])?.compactMap { $0 as? Double }.max()
            parts.append("Clima: \(num(c["temperature_2m"]))°C (sensação \(num(c["apparent_temperature"]))°C), \(sky(c["weather_code"] as? Int ?? -1)), vento \(num(c["wind_speed_10m"])) km/h de \(dir(c["wind_direction_10m"])) (rajadas \(num(c["wind_gusts_10m"])) km/h), UV \(num(c["uv_index"]))" + (rain.map { ", chance de chuva nas próximas 3 h: \(Int($0))%" } ?? ""))
        }
        if let c = marine?["current"] as? [String: Any], let h = c["wave_height"] as? Double {
            var sea = "Mar: ondas \(String(format: "%.1f", h)) m de \(dir(c["wave_direction"])), período \(num(c["wave_period"])) s"
            if let s = c["swell_wave_height"] as? Double { sea += "; swell \(String(format: "%.1f", s)) m / \(num(c["swell_wave_period"])) s de \(dir(c["swell_wave_direction"]))" }
            if c["sea_surface_temperature"] is Double { sea += "; água \(num(c["sea_surface_temperature"]))°C" }
            sea += " → " + (h < 0.3 ? "flat" : h < 0.7 ? "marola" : h < 1.5 ? "dá onda" : "mar grande")
            parts.append(sea)
        }
        guard !parts.isEmpty else { return nil }
        let text = parts.joined(separator: "\n")
        cache = (.now, text)
        return text
    }
    private static func json(_ url: String) async -> [String: Any]? {
        guard let u = URL(string: url), let res = try? await URLSession.shared.data(from: u), (res.1 as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return try? JSONSerialization.jsonObject(with: res.0) as? [String: Any]
    }
    private static func num(_ v: Any?) -> String { (v as? Double).map { String(format: "%.0f", $0) } ?? "?" }
    private static func dir(_ v: Any?) -> String {
        guard let d = v as? Double else { return "?" }
        return ["N", "NE", "L", "SE", "S", "SO", "O", "NO"][Int((d + 22.5) / 45) % 8]
    }
    /// Códigos WMO resumidos.
    private static func sky(_ code: Int) -> String {
        switch code {
        case 0: "céu limpo"; case 1, 2: "poucas nuvens"; case 3: "nublado"; case 45, 48: "neblina"
        case 51...57: "garoa"; case 61...67, 80...82: "chuva"; case 95...99: "tempestade"; default: "tempo variável"
        }
    }
    /// A mensagem fala de atividade ao ar livre ou de clima/mar?
    static func relevant(_ text: String) -> Bool {
        let t = FoodSearch.normalize(text)
        return ["surf", "onda", "mar ", "praia", "pedal", "bike", "trilha", "corr", "caminh", "clima", "tempo", "chuv", "vento", "sol", "frio", "calor", "kite", "remo", "sup ", "nadar", "natacao", "skate", "futebol", "bola", "volei", "ar livre", "agora vou", "vou "].contains { t.contains($0) }
    }
}

/// Atividade livre em andamento (surf, bike, futebol…): começa pelo assistente, conta o tempo e guarda as condições.
struct FreeActivity: Codable, Equatable {
    var title: String
    var emoji: String
    var start: Date
    var conditions: String?
}

@MainActor final class FreeActivityCenter: ObservableObject {
    static let shared = FreeActivityCenter()
    private static let key = "mdl.freeActivity"
    @Published private(set) var current: FreeActivity? = UserDefaults.standard.data(forKey: FreeActivityCenter.key).flatMap { try? JSONDecoder().decode(FreeActivity.self, from: $0) }

    func start(title: String, emoji: String?) async {
        var a = FreeActivity(title: title, emoji: emoji ?? "⭐️", start: .now)
        save(a)
        a.conditions = await OutdoorConditions.current()
        if current?.start == a.start { save(a) }
    }
    /// Encerra e devolve a mensagem para o assistente registrar como extra.
    func finish() -> String? {
        guard let a = current else { return nil }
        save(nil)
        let minutes = max(1, Int(Date.now.timeIntervalSince(a.start) / 60))
        let start = a.start.formatted(date: .omitted, time: .shortened)
        return "Terminei agora: \(a.title), \(minutes) min (comecei às \(start))." + (a.conditions.map { " Condições no início:\n\($0)" } ?? "") + "\nRegistra como atividade extra."
    }
    func discard() { save(nil) }
    private func save(_ a: FreeActivity?) {
        current = a
        if let a, let data = try? JSONEncoder().encode(a) { UserDefaults.standard.set(data, forKey: Self.key) } else { UserDefaults.standard.removeObject(forKey: Self.key) }
    }
}

/// Card no topo do Hoje enquanto a atividade livre acontece.
struct FreeActivityCard: View {
    @ObservedObject var center = FreeActivityCenter.shared
    @State private var finishing: String?
    @State private var confirmDiscard = false
    var body: some View {
        if let a = center.current {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 12) {
                    Text(a.emoji).font(.system(size: 34)).frame(width: 48, height: 48).background(Tone.blue.fill, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(a.title) em andamento").font(.headline).foregroundStyle(ink)
                        TimelineView(.periodic(from: .now, by: 1)) { ctx in
                            Text(RunMath.clock(ctx.date.timeIntervalSince(a.start))).font(.title2.monospacedDigit().bold()).foregroundStyle(ink)
                        }
                    }
                    Spacer()
                }
                if let c = a.conditions { Text(c).font(.caption).foregroundStyle(muted) }
                HStack(spacing: 10) {
                    Button { finishing = center.finish() } label: { Label("Encerrar", systemImage: "flag.checkered") }.buttonStyle(SoftButtonStyle())
                    Button("Descartar", role: .destructive) { confirmDiscard = true }.font(.subheadline)
                }
            }.panel(Tone.blue.fill.opacity(0.45))
            .confirmationDialog("Descartar \(a.title)?", isPresented: $confirmDiscard, titleVisibility: .visible) { Button("Descartar", role: .destructive) { center.discard() } }
        }
        Color.clear.frame(height: 0)
            .fullScreenCover(item: Binding(get: { finishing.map { InviteID(id: $0) } }, set: { if $0 == nil { finishing = nil } })) { AssistantView(start: $0.id, autoSend: true) }
    }
}
