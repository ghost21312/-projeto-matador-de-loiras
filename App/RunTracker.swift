import SwiftUI
import CoreLocation
import MapKit

/// Grava a corrida pelo GPS, inclusive com a tela bloqueada (modo de localização em segundo plano:
/// o iPhone mostra a barrinha azul de localização enquanto grava).
@MainActor final class RunTracker: NSObject, ObservableObject, CLLocationManagerDelegate {
    static let shared = RunTracker()
    enum State: Equatable { case idle, running, paused }
    @Published private(set) var state: State = .idle
    @Published private(set) var points: [RunPoint] = []
    @Published private(set) var distance = 0.0
    @Published private(set) var start: Date?
    @Published var problem: String?
    private var pausedTotal = 0.0
    private var pausedAt: Date?
    private var lastSaved = Date.distantPast
    private let manager = CLLocationManager()
    static let draftURL = URL.applicationSupportDirectory.appending(path: "corrida-em-andamento.json")

    override init() {
        super.init()
        manager.delegate = self
        manager.activityType = .fitness
        manager.desiredAccuracy = kCLLocationAccuracyBest
        manager.distanceFilter = 5
        manager.pausesLocationUpdatesAutomatically = false
        restoreDraft()
    }

    /// Segundos em movimento (sem pausas).
    func elapsed(at now: Date = .now) -> Double {
        guard let start else { return 0 }
        let paused = pausedTotal + (pausedAt.map { now.timeIntervalSince($0) } ?? 0)
        return max(0, now.timeIntervalSince(start) - paused)
    }
    /// Ritmo do último ~0,5 km (s/km).
    var currentPace: Double? {
        guard let last = points.last else { return nil }
        var d = 0.0
        var i = points.count - 1
        while i > 0 && d < 500 { d += RunMath.meters(points[i - 1], points[i]); i -= 1 }
        let t = last.t - points[i].t
        return d > 100 ? t / (d / 1000) : nil
    }

    func begin() {
        problem = nil
        switch manager.authorizationStatus {
        case .notDetermined: manager.requestWhenInUseAuthorization()
        case .denied, .restricted: problem = "Permita a localização para o MDL nos Ajustes (Privacidade → Serviços de Localização)."; return
        default: break
        }
        points = []; distance = 0; pausedTotal = 0; pausedAt = nil
        start = .now
        state = .running
        manager.allowsBackgroundLocationUpdates = true
        manager.showsBackgroundLocationIndicator = true
        manager.startUpdatingLocation()
        saveDraft()
    }
    func pause() {
        guard state == .running else { return }
        pausedAt = .now; state = .paused
        saveDraft()
    }
    func resume() {
        guard state == .paused, let p = pausedAt else { return }
        pausedTotal += Date.now.timeIntervalSince(p); pausedAt = nil; state = .running
        manager.allowsBackgroundLocationUpdates = true
        manager.showsBackgroundLocationIndicator = true
        manager.startUpdatingLocation()
        saveDraft()
    }
    /// Encerra e devolve o registro (nil se for curto demais).
    func finish(weightKg: Double?) -> RunRecord? {
        if state == .paused { resume() }
        manager.stopUpdatingLocation()
        manager.allowsBackgroundLocationUpdates = false
        defer { reset() }
        guard let start, distance >= 50 || elapsed() >= 60 else { return nil }
        return RunMath.build(start: start, end: .now, duration: elapsed(), points: points, weightKg: weightKg)
    }
    func discard() { manager.stopUpdatingLocation(); manager.allowsBackgroundLocationUpdates = false; reset() }
    private func reset() {
        state = .idle; start = nil; points = []; distance = 0; pausedTotal = 0; pausedAt = nil
        try? FileManager.default.removeItem(at: Self.draftURL)
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        let fresh = locations.filter { $0.horizontalAccuracy > 0 && $0.horizontalAccuracy <= 30 && abs($0.timestamp.timeIntervalSinceNow) < 10 }
        guard !fresh.isEmpty else { return }
        Task { @MainActor in
            guard self.state == .running else { return }
            for l in fresh {
                let p = RunPoint(lat: l.coordinate.latitude, lon: l.coordinate.longitude, alt: l.altitude, t: self.elapsed(at: l.timestamp))
                if let last = self.points.last {
                    let d = RunMath.meters(last, p)
                    // Ignora saltos impossíveis (> 12 m/s) causados por erro do GPS.
                    if p.t > last.t, d / (p.t - last.t) > 12 { continue }
                    self.distance += d
                }
                self.points.append(p)
            }
            if Date.now.timeIntervalSince(self.lastSaved) > 15 { self.saveDraft() }
        }
    }
    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor in
            if self.state == .running, [.authorizedWhenInUse, .authorizedAlways].contains(manager.authorizationStatus) { manager.startUpdatingLocation() }
            if [.denied, .restricted].contains(manager.authorizationStatus), self.state != .idle {
                self.problem = "Sem permissão de localização a corrida não é registrada. Ative nos Ajustes."
            }
        }
    }

    // Rascunho em disco: se o app for fechado no meio da corrida, ela continua de onde parou.
    private struct Draft: Codable { var start: Date; var points: [RunPoint]; var distance: Double; var pausedTotal: Double; var pausedAt: Date? }
    private func saveDraft() {
        guard let start else { return }
        lastSaved = .now
        let d = Draft(start: start, points: points, distance: distance, pausedTotal: pausedTotal, pausedAt: pausedAt)
        try? JSONEncoder().encode(d).write(to: Self.draftURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
    private func restoreDraft() {
        guard let data = try? Data(contentsOf: Self.draftURL), let d = try? JSONDecoder().decode(Draft.self, from: data),
              Date.now.timeIntervalSince(d.start) < 6 * 3600 else { return }
        start = d.start; points = d.points; distance = d.distance; pausedTotal = d.pausedTotal
        pausedAt = d.pausedAt ?? .now   // volta pausada; a pessoa toca em Continuar
        state = .paused
    }
}

/// Tela da corrida em andamento (estilo Strava): tempo, distância, ritmo e mapa.
struct RunView: View {
    @EnvironmentObject var store: Store
    @ObservedObject var tracker = RunTracker.shared
    var onClose: (RunRecord?) -> Void
    @State private var camera: MapCameraPosition = .userLocation(followsHeading: false, fallback: .automatic)
    @State private var confirmEnd = false
    var body: some View {
        VStack(spacing: 0) {
            Map(position: $camera) {
                UserAnnotation()
                if tracker.points.count > 1 {
                    MapPolyline(coordinates: tracker.points.map { CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lon) }).stroke(Color(red: 0.98, green: 0.42, blue: 0.13), lineWidth: 5)
                }
            }
            .mapControls { MapUserLocationButton() }
            .frame(maxHeight: .infinity)
            VStack(spacing: 16) {
                TimelineView(.periodic(from: .now, by: 1)) { ctx in
                    VStack(spacing: 14) {
                        Text(RunMath.clock(tracker.elapsed(at: ctx.date))).font(.system(size: 56, weight: .bold, design: .rounded).monospacedDigit()).foregroundStyle(ink)
                        HStack(spacing: 0) {
                            metric(String(format: "%.2f", tracker.distance / 1000).replacingOccurrences(of: ".", with: ","), "km")
                            metric(RunMath.pace(tracker.currentPace), "ritmo /km")
                            metric(RunMath.pace(tracker.distance > 50 ? tracker.elapsed(at: ctx.date) / (tracker.distance / 1000) : nil), "média /km")
                        }
                    }
                }
                if let problem = tracker.problem { Text(problem).font(.caption).foregroundStyle(Tone.rose.ink).multilineTextAlignment(.center) }
                HStack(spacing: 12) {
                    switch tracker.state {
                    case .idle:
                        Button("Começar corrida") { tracker.begin() }.buttonStyle(SoftButtonStyle())
                    case .running:
                        Button("Pausar") { tracker.pause() }.buttonStyle(SoftButtonStyle(prominent: false))
                        Button("Encerrar") { confirmEnd = true }.buttonStyle(SoftButtonStyle())
                    case .paused:
                        Button("Continuar") { tracker.resume() }.buttonStyle(SoftButtonStyle())
                        Button("Encerrar") { confirmEnd = true }.buttonStyle(SoftButtonStyle(prominent: false))
                    }
                }
                if tracker.state == .idle { Button("Fechar") { onClose(nil) }.font(.subheadline).foregroundStyle(muted) }
                else { Text("Pode bloquear a tela: a corrida continua gravando (barrinha azul no topo).").font(.caption).foregroundStyle(muted).multilineTextAlignment(.center) }
            }
            .padding(20).padding(.bottom, 10)
            .background(.white, in: UnevenRoundedRectangle(topLeadingRadius: 30, topTrailingRadius: 30, style: .continuous))
            .shadow(color: .black.opacity(0.08), radius: 20, y: -4)
        }
        .ignoresSafeArea(edges: .top)
        .animation(.spring(duration: 0.3), value: tracker.state)
        .sensoryFeedback(.impact(weight: .medium), trigger: tracker.state)
        .confirmationDialog("Encerrar a corrida?", isPresented: $confirmEnd, titleVisibility: .visible) {
            Button("Salvar corrida") { onClose(tracker.finish(weightKg: Double(store.db.profile.weight.replacingOccurrences(of: ",", with: ".")))) }
            Button("Descartar", role: .destructive) { tracker.discard(); onClose(nil) }
        }
    }
    private func metric(_ value: String, _ title: String) -> some View {
        VStack(spacing: 2) {
            Text(value).font(.system(.title2, design: .rounded).weight(.bold).monospacedDigit()).foregroundStyle(ink).contentTransition(.numericText())
            Text(title).font(.caption).foregroundStyle(muted)
        }.frame(maxWidth: .infinity)
    }
}

/// Resumo da corrida: mapa do percurso, métricas e parciais por km.
struct RunSummary: View {
    @Environment(\.dismiss) var dismiss
    var run: RunRecord
    var coordinates: [CLLocationCoordinate2D] { run.points.map { CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lon) } }
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Map(initialPosition: .automatic, interactionModes: [.zoom, .pan]) {
                        if coordinates.count > 1 { MapPolyline(coordinates: coordinates).stroke(Color(red: 0.98, green: 0.42, blue: 0.13), lineWidth: 5) }
                        if let first = coordinates.first { Annotation("Início", coordinate: first) { Circle().fill(accent).frame(width: 12, height: 12).overlay(Circle().stroke(.white, lineWidth: 2)) } }
                        if let last = coordinates.last { Annotation("Fim", coordinate: last) { Circle().fill(Color.red).frame(width: 12, height: 12).overlay(Circle().stroke(.white, lineWidth: 2)) } }
                    }
                    .frame(height: 260).clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                        tile(String(format: "%.2f km", run.distance / 1000).replacingOccurrences(of: ".", with: ","), "Distância")
                        tile(RunMath.clock(run.duration), "Tempo em movimento")
                        tile(RunMath.pace(run.paceSecondsPerKm) + " /km", "Ritmo médio")
                        tile(run.kcal.map { "≈ \($0) kcal" } ?? "–", "Calorias")
                        tile("\(Int(run.elevationGain)) m", "Subida acumulada")
                        tile(run.start.formatted(date: .omitted, time: .shortened), "Início")
                    }
                    if !run.splits.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Parciais").font(.headline).foregroundStyle(ink)
                            let best = run.splits.min() ?? 0
                            ForEach(Array(run.splits.enumerated()), id: \.offset) { i, s in
                                HStack {
                                    Text("km \(i + 1)").font(.subheadline).foregroundStyle(muted).frame(width: 50, alignment: .leading)
                                    GeometryReader { g in Capsule().fill(s == best ? accent : Color(red: 0.98, green: 0.42, blue: 0.13).opacity(0.7)).frame(width: g.size.width * min(1, best / max(s, 1))) }.frame(height: 10)
                                    Text(RunMath.pace(s)).font(.subheadline.monospacedDigit().weight(.semibold)).foregroundStyle(ink).frame(width: 52, alignment: .trailing)
                                }
                            }
                        }.panel()
                    }
                    Text("Calorias pela equação de corrida do ACSM (estimativa). Distância e ritmo pelo GPS do iPhone.").font(.caption2).foregroundStyle(muted)
                }.padding(20)
            }
            .background(paper).navigationTitle("Corrida").navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Fechar") { dismiss() } }
        }
    }
    private func tile(_ value: String, _ title: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(value).font(.system(.title3, design: .rounded).bold()).foregroundStyle(ink)
            Text(title).font(.caption).foregroundStyle(muted)
        }.frame(maxWidth: .infinity, alignment: .leading).panel()
    }
}

extension Store {
    /// Salva a corrida e marca o hábito de corrida do dia (se houver).
    func saveRun(_ run: RunRecord) {
        save { db in
            db.runs = (db.runs ?? []) + [run]
            if let habit = db.habits.first(where: { $0.enabled && FoodSearch.normalize($0.role).contains("corr") }) {
                let key = Database.key(run.start, .current)
                var day = db.day(run.start)
                if day.plan.contains(where: { $0.id == habit.id }) && day.count(habit) < day.target(habit) {
                    day.entries.append(Entry(habit: habit.id, time: run.start, loggedAt: .now))
                    db.days[key] = day
                }
            }
        }
    }
}

/// Abre a corrida em tela cheia e mostra o resumo ao salvar.
struct RunLauncher: ViewModifier {
    @EnvironmentObject var store: Store
    @Binding var isPresented: Bool
    @State private var summary: RunRecord?
    func body(content: Content) -> some View {
        content
            .fullScreenCover(isPresented: $isPresented) {
                RunView { record in
                    isPresented = false
                    if let record { store.saveRun(record); DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { summary = record } }
                }.environmentObject(store)
            }
            .sheet(item: $summary) { RunSummary(run: $0) }
    }
}
extension View { func runLauncher(_ isPresented: Binding<Bool>) -> some View { modifier(RunLauncher(isPresented: isPresented)) } }
