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
    /// Última posição (também antes de começar, para o mapa já mostrar onde você está).
    @Published private(set) var fix: CLLocation?
    private var previewing = false
    private var lastLive = Date.distantPast
    private var announcedKm = 0
    /// Treino do plano escolhido para a próxima corrida (o botão de começar vira "treino guiado").
    @Published var planned: RunCoach.Session?
    /// Treino guiado em andamento: etapa atual e onde ela começou.
    struct Guide: Equatable { var session: RunCoach.Session; var index = 0; var startDistance = 0.0; var startTime = 0.0; var finished = false }
    @Published private(set) var guide: Guide?
    /// Dia do plano concluído pela última corrida guiada (marcado ao salvar).
    var completedPlanKey: String?
    private var lastPaceCue = Date.distantPast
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

    /// Liga o GPS só para mostrar a posição no mapa antes de começar (sem gravar).
    func prepare() {
        guard state == .idle else { return }
        if manager.authorizationStatus == .notDetermined { manager.requestWhenInUseAuthorization() }
        previewing = true
        manager.startUpdatingLocation()
    }
    func stopPreview() {
        guard state == .idle else { return }
        previewing = false
        manager.stopUpdatingLocation()
    }
    /// Qualidade do sinal antes de começar.
    var signal: String {
        guard let fix, abs(fix.timestamp.timeIntervalSinceNow) < 20 else { return "Procurando GPS…" }
        return fix.horizontalAccuracy <= 12 ? "GPS pronto" : (fix.horizontalAccuracy <= 30 ? "GPS ok" : "GPS fraco")
    }

    /// Último resumo salvo pela tela de bloqueio (o app mostra ao abrir).
    static var lastFinished: RunRecord?
    private var mapFile: String?
    private var mapThumbnail: Data?
    private var snapshotPending = false
    private var lastFriends = Date.distantPast
    private var lastMap = Date.distantPast
    private var lastMapDistance = 0.0
    private func liveState(_ now: Date = .now) -> RunActivityAttributes.ContentState {
        let elapsed = self.elapsed(at: now)
        let avg = distance > 50 ? elapsed / (distance / 1000) : nil
        let kg = Double(Store.shared.db.profile.weight.replacingOccurrences(of: ",", with: "."))
        let kcal = RunMath.calories(distance: distance, duration: elapsed, elevationGain: RunMath.elevationGain(points), weightKg: kg)
        let r = LiveImages.reducedRoute(points)
        return .init(clockStart: now.addingTimeInterval(-elapsed), pausedElapsed: state == .paused ? elapsed : nil, distance: distance, pace: avg,
                     kcal: kcal, route: r.route, routeAspect: r.aspect, mapFile: mapFile, mapThumbnail: mapThumbnail, showRoute: LivePrefs.route, showKcal: LivePrefs.kcal)
    }
    private func pushLive(alert: String? = nil) {
        lastLive = .now
        if LiveSession.runActivity == nil, state != .idle, let start { LiveSession.startRun(liveState(), startedAt: start) }
        else { LiveSession.updateRun(liveState(), alert: alert) }
        // Mapa de verdade (com App Group): no máximo a cada 60 s ou 150 m.
        if LivePrefs.route, !snapshotPending, !points.isEmpty, let session = start, Date.now.timeIntervalSince(lastMap) > 15 || distance - lastMapDistance > 40 {
            snapshotPending = true
            lastMap = .now; lastMapDistance = distance
            let pts = points
            Task {
                defer { snapshotPending = false }
                // Amigos correndo agora a menos de 500 m de você entram no mapa.
                let me = pts.last.map { CLLocation(latitude: $0.lat, longitude: $0.lon) }
                let companions: [LiveImages.Companion] = SocialStore.shared.live.compactMap { f in
                    let coords = f.points.filter { $0.count == 2 }.map { CLLocationCoordinate2D(latitude: $0[0], longitude: $0[1]) }
                    guard let last = coords.last, let me, CLLocation(latitude: last.latitude, longitude: last.longitude).distance(from: me) < 500 else { return nil }
                    let p = SocialStore.shared.profile(f.user_id)
                    return LiveImages.Companion(coords: coords, color: UIColor(Color(hex: p?.color ?? "#3B82F6")), initial: String((p?.name ?? "?").prefix(1)).uppercased())
                }
                guard let map = await LiveImages.routeSnapshot(pts, companions: companions), start == session else { return }
                mapFile = map.file
                mapThumbnail = map.thumbnail
                LiveSession.updateRun(liveState())
            }
        }
        // Busca amigos correndo (também com a tela bloqueada) a cada 20 s.
        if Date.now.timeIntervalSince(lastFriends) > 20 { lastFriends = .now; Task { await SocialStore.shared.loadLive() } }
        // Amigos veem sua posição e rastro em tempo real.
        if let start { let d = distance, e = elapsed(), p = state == .paused, pts = points
            Task { await SocialStore.shared.upload(start: start, distance: d, elapsed: e, paused: p, points: pts) } }
    }
    /// A cada km: atualiza o card ao vivo com alerta, ou manda uma notificação se não houver card.
    private func announceKm() {
        let km = Int(distance / 1000)
        guard km > announcedKm else { return }
        announcedKm = km
        let split = RunMath.splits(points).last.map { RunMath.pace($0) } ?? "–:––"
        let text = "\(km) km · \(RunMath.clock(elapsed())) · último km em \(split)"
        if LiveSession.runActivity != nil { pushLive(alert: text) } else { LiveSession.notify("mdl.run.km", title: "Corrida", body: text, sound: true) }
    }

    func begin() {
        problem = nil
        previewing = false
        announcedKm = 0
        switch manager.authorizationStatus {
        case .notDetermined: manager.requestWhenInUseAuthorization()
        case .denied, .restricted: problem = "Permita a localização para o Medellin nos Ajustes (Privacidade → Serviços de Localização)."; return
        default: break
        }
        points = []; distance = 0; pausedTotal = 0; pausedAt = nil
        start = .now
        state = .running
        manager.allowsBackgroundLocationUpdates = true
        manager.showsBackgroundLocationIndicator = true
        manager.startUpdatingLocation()
        saveDraft()
        mapFile = nil; mapThumbnail = nil; lastMap = .distantPast; lastMapDistance = 0
        if let start { LiveSession.startRun(liveState(), startedAt: start) }
        if let session = planned, !session.segments.isEmpty {
            guide = Guide(session: session)
            completedPlanKey = nil
            lastPaceCue = .now
            CoachVoice.shared.say("Treino de hoje: \(session.title). " + Self.cue(session.segments[0]))
        }
        planned = nil
    }
    /// Frase falada no começo de cada etapa.
    static func cue(_ s: RunCoach.Segment) -> String {
        var amount = ""
        if let m = s.meters {
            if m < 1000 { amount = "\(Int(m)) metros" }
            else if m.truncatingRemainder(dividingBy: 1000) == 0 { let k = Int(m / 1000); amount = k == 1 ? "1 quilômetro" : "\(k) quilômetros" }
            else { amount = String(format: "%.1f", m / 1000).replacingOccurrences(of: ".", with: ",") + " quilômetros" }
        } else if let t = s.seconds {
            let total = Int(t), mins = total / 60, secs = total % 60
            if mins == 0 { amount = "\(secs) segundos" }
            else {
                amount = mins == 1 ? "1 minuto" : "\(mins) minutos"
                if secs > 0 { amount += " e \(secs) segundos" }
            }
        }
        var pace = ""
        if let p = s.pace { let v = Int(p.rounded()); pace = ", ritmo \(v / 60) e " + String(format: "%02d", v % 60) + " por quilômetro" }
        switch s.part {
        case .walk: return "Caminhada: \(amount)."
        case .recover: return "Recupera: \(amount) andando ou trotando."
        case .work: return "Agora forte: \(amount)\(pace)."
        case .warmup: return "Aquecimento: \(amount) leve\(pace)."
        case .cooldown: return "Desaquecimento: \(amount) bem leve."
        case .steady: return "Corrida: \(amount)\(pace)."
        }
    }
    /// Quanto falta na etapa atual (texto curto para a tela).
    func guideRemaining(at now: Date = .now) -> String? {
        guard let g = guide, !g.finished, g.index < g.session.segments.count else { return nil }
        let seg = g.session.segments[g.index]
        if let m = seg.meters {
            let done: Double = distance - g.startDistance
            let left: Double = max(0, m - done)
            if left < 1000 { return "\(Int(left)) m" }
            return String(format: "%.2f km", left / 1000).replacingOccurrences(of: ".", with: ",")
        }
        if let t = seg.seconds {
            let spent: Double = elapsed(at: now) - g.startTime
            return RunMath.clock(max(0, t - spent))
        }
        return nil
    }
    /// Avança as etapas do treino guiado (chamado a cada posição do GPS e a cada segundo na tela).
    func tickGuide(now: Date = .now) {
        guard state == .running, var g = guide, !g.finished, g.index < g.session.segments.count else { return }
        let seg = g.session.segments[g.index]
        let doneSeg: Bool = {
            if let m = seg.meters { return distance - g.startDistance >= m }
            if let t = seg.seconds { return elapsed(at: now) - g.startTime >= t }
            return true
        }()
        if doneSeg {
            g.index += 1; g.startDistance = distance; g.startTime = elapsed(at: now)
            if g.index >= g.session.segments.count {
                g.finished = true
                completedPlanKey = g.session.key
                CoachVoice.shared.say("Treino concluído! Mandou bem. Pode encerrar quando quiser.")
                if LiveSession.runActivity != nil { pushLive(alert: "Treino concluído 🎉") }
            } else {
                let next = g.session.segments[g.index]
                CoachVoice.shared.say(Self.cue(next))
                if LiveSession.runActivity != nil { pushLive(alert: next.label + (next.pace.map { " · " + RunCoach.clock($0) + "/km" } ?? "")) }
            }
            lastPaceCue = .now
            guide = g
            return
        }
        // Dica de ritmo a cada ~75 s nas etapas com alvo (fora do aquecimento).
        if let target = seg.pace, seg.part != .warmup, now.timeIntervalSince(lastPaceCue) > 75, let pace = currentPace {
            lastPaceCue = now
            if pace > target * 1.08 { CoachVoice.shared.say("Acelera um pouco. Alvo \(RunCoach.clock(target)) por quilômetro.") }
            else if pace < target * 0.92 { CoachVoice.shared.say("Segura, tá rápido demais. Alvo \(RunCoach.clock(target)).") }
        }
    }
    func pause() {
        guard state == .running else { return }
        pausedAt = .now; state = .paused
        saveDraft()
        pushLive()
    }
    func resume() {
        guard state == .paused, let p = pausedAt else { return }
        pausedTotal += Date.now.timeIntervalSince(p); pausedAt = nil; state = .running
        manager.allowsBackgroundLocationUpdates = true
        manager.showsBackgroundLocationIndicator = true
        manager.startUpdatingLocation()
        saveDraft()
        pushLive()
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
        LiveSession.endRun()
        Task { await SocialStore.shared.endLive() }
        previewing = false
        state = .idle; start = nil; points = []; distance = 0; pausedTotal = 0; pausedAt = nil
        guide = nil
        try? FileManager.default.removeItem(at: Self.draftURL)
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        let fresh = locations.filter { $0.horizontalAccuracy > 0 && $0.horizontalAccuracy <= 30 && abs($0.timestamp.timeIntervalSinceNow) < 10 }
        guard !fresh.isEmpty else { return }
        Task { @MainActor in
            self.fix = fresh.last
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
            self.announceKm()
            self.tickGuide()
            if Date.now.timeIntervalSince(self.lastLive) > 10 { self.pushLive() }
        }
    }
    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor in
            if self.state == .running || self.previewing, [.authorizedWhenInUse, .authorizedAlways].contains(manager.authorizationStatus) { manager.startUpdatingLocation() }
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
        announcedKm = Int(d.distance / 1000)
    }
}

/// Tela da corrida em andamento (estilo Strava): tempo, distância, ritmo e mapa.
struct RunView: View {
    @EnvironmentObject var store: Store
    @ObservedObject var tracker = RunTracker.shared
    @ObservedObject var social = SocialStore.shared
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
                if let first = tracker.points.first {
                    Annotation("Início", coordinate: CLLocationCoordinate2D(latitude: first.lat, longitude: first.lon)) {
                        Circle().fill(accent).frame(width: 14, height: 14).overlay(Circle().stroke(.white, lineWidth: 3))
                    }
                }
                // Amigos correndo agora: rastro e bolinha na cor de cada um.
                ForEach(social.live) { f in
                    let coords = f.points.filter { $0.count == 2 }.map { CLLocationCoordinate2D(latitude: $0[0], longitude: $0[1]) }
                    if coords.count > 1 { MapPolyline(coordinates: coords).stroke(FriendsRunLayer.color(f.user_id), lineWidth: 4) }
                    if let last = coords.last {
                        Annotation(social.profile(f.user_id)?.name ?? "", coordinate: last) {
                            Avatar(member: social.profile(f.user_id), size: 30).overlay(Circle().stroke(FriendsRunLayer.color(f.user_id), lineWidth: 3))
                        }
                    }
                }
            }
            .mapStyle(.standard(pointsOfInterest: .excludingAll))
            .mapControls { MapUserLocationButton(); MapCompass() }
            .overlay(alignment: .top) {
                if tracker.state == .idle {
                    Label(tracker.signal, systemImage: tracker.fix == nil ? "location.slash" : "location.fill")
                        .font(.subheadline.weight(.semibold)).foregroundStyle(tracker.fix == nil ? muted : accentInk)
                        .padding(.horizontal, 14).padding(.vertical, 8).background(.regularMaterial, in: Capsule()).padding(.top, 60)
                }
            }
            .onAppear { tracker.prepare() }
            .task {
                // Busca amigos correndo a cada 10 s enquanto a tela está aberta.
                while !Task.isCancelled { await social.loadLive(); try? await Task.sleep(for: .seconds(10)) }
            }
            .onDisappear { tracker.stopPreview() }
            // Primeira posição: centraliza o mapa em você (antes não havia permissão/posição).
            .onChange(of: tracker.fix == nil) { _, missing in
                if !missing { withAnimation { camera = .userLocation(followsHeading: false, fallback: .automatic) } }
            }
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
                        LiveRunMode(points: tracker.points)
                        if tracker.guide != nil { guideBanner(ctx.date) }
                    }
                    .onChange(of: Int(ctx.date.timeIntervalSince1970)) { _, _ in tracker.tickGuide(now: ctx.date) }
                }
                if !social.live.isEmpty { groupPanel }
                if tracker.state != .idle, LiveSession.runActivity == nil, LivePrefs.run, let why = LiveSession.blocker { LiveBlockerNote(text: why) }
                SpotifyMiniPlayer()
                if let problem = tracker.problem { Text(problem).font(.caption).foregroundStyle(Tone.rose.ink).multilineTextAlignment(.center) }
                HStack(spacing: 12) {
                    switch tracker.state {
                    case .idle:
                        if let p = tracker.planned {
                            VStack(spacing: 8) {
                                Button { tracker.begin() } label: { Label("Começar: \(p.title)", systemImage: p.kind.symbol) }.buttonStyle(SoftButtonStyle())
                                Button("Correr livre (sem o treino)") { tracker.planned = nil }.font(.footnote).foregroundStyle(muted)
                            }
                        } else {
                            Button("Começar corrida") { tracker.begin() }.buttonStyle(SoftButtonStyle())
                        }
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
    /// Etapa atual do treino guiado: o que fazer, ritmo alvo e quanto falta.
    @ViewBuilder private func guideBanner(_ now: Date) -> some View {
        if let g = tracker.guide {
            let segs = g.session.segments
            HStack(spacing: 12) {
                if g.finished {
                    Image(systemName: "checkmark.seal.fill").font(.title2).foregroundStyle(accentInk)
                    Text("Treino concluído! Encerre quando quiser.").font(.subheadline.weight(.semibold)).foregroundStyle(ink)
                } else if g.index < segs.count {
                    let seg = segs[g.index]
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Etapa \(g.index + 1) de \(segs.count)").font(.caption2.weight(.semibold)).foregroundStyle(muted)
                        Text(seg.label).font(.headline).foregroundStyle(seg.part == .work ? Color(red: 0.93, green: 0.35, blue: 0.12) : ink)
                        if let p = seg.pace { Text("alvo \(RunCoach.clock(p))/km").font(.caption.monospacedDigit()).foregroundStyle(muted) }
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(tracker.guideRemaining(at: now) ?? "").font(.title3.weight(.bold).monospacedDigit()).foregroundStyle(ink).contentTransition(.numericText())
                        Text("faltam").font(.caption2).foregroundStyle(muted)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(12).background(paper, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
    }
    /// Métricas do grupo: cada pessoa e o ritmo médio do grupo.
    private var groupPanel: some View {
        let mine = (name: "Você", d: tracker.distance, t: tracker.elapsed(), color: accent)
        let others = social.live.map { (name: social.profile($0.user_id)?.name.split(separator: " ").first.map(String.init) ?? "Amigo", d: $0.distance, t: $0.elapsed, color: FriendsRunLayer.color($0.user_id)) }
        let all = [mine] + others
        let totalD = all.reduce(0) { $0 + $1.d }, totalT = all.reduce(0) { $0 + $1.t }
        return VStack(alignment: .leading, spacing: 6) {
            HStack { Text("Grupo").font(.caption.weight(.bold)).foregroundStyle(muted); Spacer()
                Text("ritmo médio \(RunMath.pace(totalD > 50 ? totalT / (totalD / 1000) : nil)) /km").font(.caption.weight(.semibold)).foregroundStyle(ink) }
            ForEach(Array(all.enumerated()), id: \.offset) { _, p in
                HStack {
                    Circle().fill(p.color).frame(width: 10, height: 10)
                    Text(p.name).font(.caption).foregroundStyle(ink)
                    Spacer()
                    Text(String(format: "%.2f km", p.d / 1000).replacingOccurrences(of: ".", with: ",") + " · " + RunMath.pace(p.d > 50 ? p.t / (p.d / 1000) : nil) + " /km")
                        .font(.caption.monospacedDigit()).foregroundStyle(muted)
                }
            }
        }.padding(12).background(paper, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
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
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) var dismiss
    var run: RunRecord
    @State private var shareImage: SharedImage?
    @State private var sticker: SharedImage?
    var coordinates: [CLLocationCoordinate2D] { run.points.map { CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lon) } }
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if coordinates.isEmpty {
                        Label("Corrida lançada sem GPS (print ou manual)", systemImage: "photo.badge.checkmark").font(.subheadline).foregroundStyle(muted).frame(maxWidth: .infinity, alignment: .leading).panel()
                    } else {
                    Map(initialPosition: .automatic, interactionModes: [.zoom, .pan]) {
                        if coordinates.count > 1 { MapPolyline(coordinates: coordinates).stroke(Color(red: 0.98, green: 0.42, blue: 0.13), lineWidth: 5) }
                        if let first = coordinates.first { Annotation("Início", coordinate: first) { Circle().fill(accent).frame(width: 12, height: 12).overlay(Circle().stroke(.white, lineWidth: 2)) } }
                        if let last = coordinates.last { Annotation("Fim", coordinate: last) { Circle().fill(Color.red).frame(width: 12, height: 12).overlay(Circle().stroke(.white, lineWidth: 2)) } }
                    }
                    .frame(height: 260).clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                    }
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                        tile(String(format: "%.2f km", run.distance / 1000).replacingOccurrences(of: ".", with: ","), "Distância")
                        tile(RunMath.clock(run.duration), "Tempo em movimento")
                        tile(RunMath.pace(run.paceSecondsPerKm) + " /km", "Ritmo médio")
                        tile(run.kcal.map { "≈ \($0) kcal" } ?? "–", "Calorias")
                        tile("\(Int(run.elevationGain)) m", "Subida acumulada")
                        tile(run.start.formatted(date: .omitted, time: .shortened), "Início")
                    }
                    RunBreakdownPanel(run: run)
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
                    SoundtrackSection(start: run.start, end: run.end, saved: store.db.runs?.first { $0.id == run.id }?.tracks ?? run.tracks) { list in
                        store.save { db in if let i = db.runs?.firstIndex(where: { $0.id == run.id }) { db.runs?[i].tracks = list } }
                    }
                    SendRunToFriend(run: run)
                    Button { sticker = Sticker.run(run).map { SharedImage(image: $0) } } label: {
                        Label("Adesivo sem fundo para o Story", systemImage: "sparkles.rectangle.stack")
                    }.buttonStyle(SoftButtonStyle())
                    Button { Task { shareImage = await RunShareImage.make(run) } } label: {
                        Label("Compartilhar imagem do percurso", systemImage: "square.and.arrow.up")
                    }.buttonStyle(SoftButtonStyle())
                    Text("Calorias pela equação de corrida do ACSM (estimativa). Distância e ritmo pelo GPS do iPhone.").font(.caption2).foregroundStyle(muted)
                }.padding(20)
            }
            .background(paper).navigationTitle("Corrida").navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Fechar") { dismiss() } }
            .sheet(item: $shareImage) { ShareSheet(items: [$0.image]) }
            .sheet(item: $sticker) { StickerSheet(image: $0.image, name: "corrida-medellin") }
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
            // Treino guiado do plano concluído: marca o dia.
            if let key = RunTracker.shared.completedPlanKey, db.runCoach != nil {
                var done = db.runCoach?.done ?? [:]; done[key] = run.id; db.runCoach?.done = done
                RunTracker.shared.completedPlanKey = nil
            }
            // Corrida mais rápida que o 5 km salvo: atualiza os ritmos do plano.
            if let plan = db.runCoach, let best = RunCoach.estimate5K([run]), best < plan.fiveK { db.runCoach?.fiveK = best }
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

struct SharedImage: Identifiable { let id = UUID(); var image: UIImage }

/// Imagem do percurso para Stories (1080 × 1920), estilo Strava: mapa com a rota e os números.
enum RunShareImage {
    static let orange = UIColor(red: 0.98, green: 0.42, blue: 0.13, alpha: 1)
    @MainActor static func make(_ run: RunRecord) async -> SharedImage? {
        let coords = run.points.map { CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lon) }
        let mapSize = CGSize(width: 1080, height: 1300)
        var routeImage: UIImage?
        if coords.count > 1 {
            let lats = coords.map(\.latitude), lons = coords.map(\.longitude)
            let center = CLLocationCoordinate2D(latitude: (lats.min()! + lats.max()!) / 2, longitude: (lons.min()! + lons.max()!) / 2)
            let span = MKCoordinateSpan(latitudeDelta: max(0.004, (lats.max()! - lats.min()!) * 1.5), longitudeDelta: max(0.004, (lons.max()! - lons.min()!) * 1.5))
            let options = MKMapSnapshotter.Options()
            options.region = MKCoordinateRegion(center: center, span: span)
            options.size = mapSize
            options.scale = 1
            options.pointOfInterestFilter = .excludingAll
            options.traitCollection = UITraitCollection(userInterfaceStyle: .light)
            if let snap = try? await MKMapSnapshotter(options: options).start() {
                routeImage = UIGraphicsImageRenderer(size: mapSize, format: { let f = UIGraphicsImageRendererFormat(); f.scale = 1; return f }()).image { ctx in
                    snap.image.draw(at: .zero)
                    let path = UIBezierPath()
                    for (i, c) in coords.enumerated() { let p = snap.point(for: c); i == 0 ? path.move(to: p) : path.addLine(to: p) }
                    path.lineWidth = 12; path.lineCapStyle = .round; path.lineJoinStyle = .round
                    UIColor.white.withAlphaComponent(0.9).setStroke(); let halo = path.copy() as! UIBezierPath; halo.lineWidth = 20; halo.stroke()
                    orange.setStroke(); path.stroke()
                    for (c, color) in [(coords.first!, UIColor(red: 0.29, green: 0.75, blue: 0.42, alpha: 1)), (coords.last!, UIColor.red)] {
                        let p = snap.point(for: c)
                        let dot = UIBezierPath(ovalIn: CGRect(x: p.x - 16, y: p.y - 16, width: 32, height: 32))
                        UIColor.white.setFill(); dot.fill()
                        color.setFill(); UIBezierPath(ovalIn: CGRect(x: p.x - 10, y: p.y - 10, width: 20, height: 20)).fill()
                    }
                }
            }
        }
        let card = RunShareCard(run: run, map: routeImage).frame(width: 1080, height: 1920)
        let renderer = ImageRenderer(content: card)
        renderer.scale = 1
        return renderer.uiImage.map { SharedImage(image: $0) }
    }
}

struct RunShareCard: View {
    var run: RunRecord
    var map: UIImage?
    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                if let map { Image(uiImage: map).resizable().scaledToFill() } else { Color(white: 0.92) }
                LinearGradient(colors: [.clear, .white], startPoint: .center, endPoint: .bottom)
            }.frame(width: 1080, height: 1300).clipped()
            VStack(alignment: .leading, spacing: 40) {
                Text(run.start.formatted(.dateTime.weekday(.wide).day().month(.wide).hour().minute()).capitalized)
                    .font(.system(size: 38, weight: .semibold)).foregroundStyle(.black.opacity(0.5))
                HStack(alignment: .firstTextBaseline, spacing: 60) {
                    big(String(format: "%.2f", run.distance / 1000).replacingOccurrences(of: ".", with: ","), "km")
                    big(RunMath.pace(run.paceSecondsPerKm), "/km")
                    big(RunMath.clock(run.duration), "tempo")
                }
                HStack {
                    Text("Medellin").font(.system(size: 44, weight: .black, design: .rounded)).foregroundStyle(Color(red: 0.98, green: 0.42, blue: 0.13))
                    Spacer()
                    if let kcal = run.kcal { Text("≈ \(kcal) kcal · \(Int(run.elevationGain)) m de subida").font(.system(size: 32, weight: .medium)).foregroundStyle(.black.opacity(0.5)) }
                }
            }.padding(.horizontal, 70).frame(maxHeight: .infinity, alignment: .top).padding(.top, 10)
        }.background(Color.white)
    }
    private func big(_ v: String, _ unit: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(v).font(.system(size: 92, weight: .heavy, design: .rounded)).foregroundStyle(.black).minimumScaleFactor(0.5).lineLimit(1)
            Text(unit).font(.system(size: 32, weight: .semibold)).foregroundStyle(.black.opacity(0.45))
        }
    }
}
