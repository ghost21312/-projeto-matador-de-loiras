import SwiftUI
import PhotosUI

/// Lançar uma corrida a partir do print do Strava (ou de outro app/relógio): a IA lê distância, tempo, data e
/// subida; a pessoa confere e salva. Fica no histórico e conta para o plano e o ranking como qualquer corrida.
struct StravaImportView: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var item: PhotosPickerItem?
    @State private var image: UIImage?
    @State private var reading = false
    @State private var issue: String?
    @State private var read = false
    @State private var start = Date.now
    @State private var km = ""
    @State private var hours = 0
    @State private var minutes = 30
    @State private var seconds = 0
    @State private var climb = ""
    @State private var kcal = ""

    private struct Reading: Decodable {
        var distance_km: Double?
        var moving_time_s: Double?
        var date: String?
        var start: String?
        var elevation_m: Double?
        var calories: Double?
    }
    static let system = """
    Você lê prints de apps de corrida (Strava, Nike Run Club, Garmin, Apple Fitness, Adidas Running e outros).
    Responda só com JSON: {"distance_km": número, "moving_time_s": número (tempo em movimento em segundos; se só houver tempo total, use ele), "date": "AAAA-MM-DD" ou null, "start": "HH:MM" ou null, "elevation_m": número ou null, "calories": número ou null}.
    Use ponto como separador decimal. Datas como "Hoje" ou "Ontem" viram a data certa a partir de hoje. Se não for um print de atividade, devolva distance_km null.
    """

    var duration: Double { Double(hours * 3600 + minutes * 60 + seconds) }
    var distance: Double { (Double(km.replacingOccurrences(of: ",", with: ".")) ?? 0) * 1000 }
    var pace: String { RunMath.pace(distance >= 50 ? duration / (distance / 1000) : nil) }

    var body: some View {
        Form {
            Section {
                PhotosPicker(selection: $item, matching: .images) {
                    Label(image == nil ? "Escolher o print da corrida" : "Trocar o print", systemImage: "photo.badge.plus")
                }
                if let image {
                    Image(uiImage: image).resizable().scaledToFit().frame(maxHeight: 260).clipShape(RoundedRectangle(cornerRadius: 14)).frame(maxWidth: .infinity)
                }
                if reading { HStack(spacing: 10) { ProgressView(); Text("Lendo o print…") } }
                if let issue { Text(issue).font(.footnote).foregroundStyle(Tone.rose.ink) }
            } footer: {
                Text("Funciona com o resumo da atividade do Strava, Nike Run Club, Garmin, Apple Fitness e outros. Você confere tudo antes de salvar.")
            }
            Section(read ? "Confira os dados" : "Dados da corrida") {
                DatePicker("Início", selection: $start, in: ...Date.now)
                LabeledContent("Distância") {
                    HStack(spacing: 4) { TextField("0,00", text: $km).keyboardType(.decimalPad).multilineTextAlignment(.trailing); Text("km").foregroundStyle(.secondary) }
                }
                LabeledContent("Tempo") {
                    HStack(spacing: 2) {
                        Picker("h", selection: $hours) { ForEach(0..<10, id: \.self) { Text("\($0) h").tag($0) } }.labelsHidden()
                        Picker("min", selection: $minutes) { ForEach(0..<60, id: \.self) { Text("\($0) min").tag($0) } }.labelsHidden()
                        Picker("s", selection: $seconds) { ForEach(0..<60, id: \.self) { Text("\($0) s").tag($0) } }.labelsHidden()
                    }
                }
                LabeledContent("Ritmo", value: pace + "/km")
                LabeledContent("Subida (opcional)") {
                    HStack(spacing: 4) { TextField("0", text: $climb).keyboardType(.numberPad).multilineTextAlignment(.trailing); Text("m").foregroundStyle(.secondary) }
                }
                LabeledContent("Calorias (opcional)") {
                    HStack(spacing: 4) { TextField("auto", text: $kcal).keyboardType(.numberPad).multilineTextAlignment(.trailing); Text("kcal").foregroundStyle(.secondary) }
                }
            }
            Section {
                Button { save() } label: { Label("Salvar corrida", systemImage: "checkmark.circle.fill").frame(maxWidth: .infinity) }
                    .disabled(distance < 100 || duration < 60 || reading)
            } footer: {
                if duplicate { Text("Já existe uma corrida começando nesse horário. Salvar vai trocar a antiga por esta.") }
            }
        }
        .navigationTitle("Corrida do Strava")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: item) { _, new in
            guard let new else { return }
            Task { await load(new) }
        }
    }

    private var duplicate: Bool { (store.db.runs ?? []).contains { abs($0.start.timeIntervalSince(start)) < 600 } }

    private func load(_ item: PhotosPickerItem) async {
        issue = nil
        guard let data = try? await item.loadTransferable(type: Data.self), let picked = UIImage(data: data) else { issue = "Não consegui abrir essa imagem."; return }
        image = picked
        reading = true
        defer { reading = false }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd"
        let today = f.string(from: .now)
        do {
            let raw = try await Gemini.generate(model: FoodAIService.visionModel, system: Self.system,
                                                turns: [.init(role: "user", text: "Hoje é \(today). Leia a corrida deste print.")],
                                                images: [FoodAIService.resized(picked)])
            let r = try JSONDecoder().decode(Reading.self, from: Gemini.cleanJSON(raw))
            guard let d = r.distance_km, d > 0 else { issue = "Não achei uma corrida nesse print. Preencha os dados abaixo."; return }
            km = String(format: "%.2f", d).replacingOccurrences(of: ".", with: ",")
            if let t = r.moving_time_s, t > 0 { let v = Int(t.rounded()); hours = min(9, v / 3600); minutes = v % 3600 / 60; seconds = v % 60 }
            if let e = r.elevation_m, e > 0 { climb = String(Int(e.rounded())) }
            if let c = r.calories, c > 0 { kcal = String(Int(c.rounded())) }
            if let when = Self.date(r.date, r.start) { start = min(when, .now) }
            read = true
        } catch {
            issue = "A IA não conseguiu ler agora. Preencha os dados abaixo ou tente de novo."
        }
    }

    static func date(_ day: String?, _ time: String?) -> Date? {
        guard day != nil || time != nil else { return nil }
        let cal = Calendar.current
        var base = cal.startOfDay(for: .now)
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd"
        if let day, let d = f.date(from: day) { base = cal.startOfDay(for: d) }
        let hm = (time ?? "").split(separator: ":").compactMap { Int($0) }
        if hm.count == 2 { return cal.date(bySettingHour: hm[0], minute: hm[1], second: 0, of: base) }
        return cal.date(bySettingHour: 7, minute: 0, second: 0, of: base)
    }

    private func save() {
        let weight = ExerciseEnergy.weight(store.db)
        let gain = Double(climb) ?? 0
        let given = Int(kcal)
        let run = RunRecord(start: start, end: start.addingTimeInterval(duration), duration: duration, distance: distance, points: [], splits: [],
                            elevationGain: gain, kcal: given ?? RunMath.calories(distance: distance, duration: duration, elevationGain: gain, weightKg: weight))
        let old = Set((store.db.runs ?? []).filter { abs($0.start.timeIntervalSince(start)) < 600 }.map(\.id))
        if !old.isEmpty { store.save { $0.runs?.removeAll { old.contains($0.id) } } }
        store.saveRun(run)
        GroupService.shared.scheduleSync(store.db)
        dismiss()
    }
}
