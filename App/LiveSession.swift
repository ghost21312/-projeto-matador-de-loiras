import SwiftUI
import ActivityKit
import UserNotifications
import CoreLocation
import MapKit

/// Preferências de "Atividades ao vivo" (as do app; a permissão do iOS é à parte).
enum LivePrefs {
    static var d: UserDefaults { .standard }
    static func bool(_ k: String, _ def: Bool = true) -> Bool { d.object(forKey: k) == nil ? def : d.bool(forKey: k) }
    static var enabled: Bool { bool("live.enabled") }
    static var run: Bool { bool("live.run") }
    static var workout: Bool { bool("live.workout") }
    static var route: Bool { bool("live.route") }
    static var kcal: Bool { bool("live.kcal") }
    static var restAlert: Bool { bool("live.restAlert") }
    static var defaultRest: Int { d.object(forKey: "live.defaultRest") == nil ? 90 : d.integer(forKey: "live.defaultRest") }
}

/// Atividades ao vivo (ActivityKit). Precisa da extensão de widgets no app instalado.
@MainActor enum LiveSession {
    /// A extensão de widgets está no app instalado (IPA com tela de bloqueio ao vivo)?
    static var extensionInstalled: Bool { extensionInstalledAnywhere }
    nonisolated static var extensionInstalledAnywhere: Bool {
        FileManager.default.fileExists(atPath: Bundle.main.bundleURL.appending(path: "PlugIns/Widgets.appex").path)
    }
    static var systemAllows: Bool { ActivityAuthorizationInfo().areActivitiesEnabled }
    static var available: Bool { extensionInstalled && systemAllows && LivePrefs.enabled }
    /// Último erro do iOS ao pedir o card ao vivo (antes era engolido em silêncio).
    static var lastError: String?
    /// Por que o card ao vivo não aparece (nil = deveria aparecer).
    static var blocker: String? {
        if !extensionInstalled { return "Esta instalação é o pacote básico, sem a tela de bloqueio ao vivo. Atualize pelo SideInstaller (pacote completo)." }
        if !systemAllows { return "As Atividades ao Vivo do Medellin estão desligadas nos Ajustes do iPhone." }
        if !LivePrefs.enabled { return "Atividades ao vivo desligadas em Configurações → Atividades ao vivo." }
        return lastError.map { "O iOS recusou o card ao vivo: \($0)" }
    }
    private static func request<A: ActivityAttributes>(_ attributes: A, _ state: A.ContentState) {
        do { _ = try Activity<A>.request(attributes: attributes, content: ActivityContent(state: state, staleDate: nil), pushType: nil); lastError = nil }
        catch { lastError = error.localizedDescription }
    }
    static var running: Bool { !Activity<RunActivityAttributes>.activities.isEmpty || !Activity<WorkoutActivityAttributes>.activities.isEmpty }

    // MARK: Corrida
    static var runActivity: Activity<RunActivityAttributes>? { Activity<RunActivityAttributes>.activities.first }
    static func startRun(_ state: RunActivityAttributes.ContentState, startedAt: Date) {
        guard available, LivePrefs.run else { return }
        if runActivity != nil { updateRun(state); return }
        request(RunActivityAttributes(startedAt: startedAt), state)
    }
    static func updateRun(_ state: RunActivityAttributes.ContentState, alert: String? = nil) {
        guard let a = runActivity else { return }
        Task { await a.update(ActivityContent(state: state, staleDate: nil), alertConfiguration: alert.map { AlertConfiguration(title: "Corrida", body: LocalizedStringResource(stringLiteral: $0), sound: .default) }) }
    }
    static func endRun() {
        Task { for a in Activity<RunActivityAttributes>.activities { await a.end(nil, dismissalPolicy: .immediate) } }
    }

    // MARK: Academia
    static var workoutActivity: Activity<WorkoutActivityAttributes>? { Activity<WorkoutActivityAttributes>.activities.first }
    static func startWorkout(_ routine: String, _ state: WorkoutActivityAttributes.ContentState) {
        guard available, LivePrefs.workout else { return }
        if workoutActivity != nil { updateWorkout(state); return }
        request(WorkoutActivityAttributes(routine: routine), state)
    }
    static func updateWorkout(_ state: WorkoutActivityAttributes.ContentState, alert: String? = nil) {
        guard let a = workoutActivity else { return }
        Task { await a.update(ActivityContent(state: state, staleDate: nil), alertConfiguration: alert.map { AlertConfiguration(title: "Treino", body: LocalizedStringResource(stringLiteral: $0), sound: .default) }) }
    }
    static func endWorkout() {
        Task { for a in Activity<WorkoutActivityAttributes>.activities { await a.end(nil, dismissalPolicy: .immediate) } }
    }
    static func end() { endRun(); endWorkout() }

    /// Aviso por notificação (sem som por padrão) quando não há card ao vivo.
    static func notify(_ id: String, title: String, body: String, sound: Bool = false, route: String? = nil) {
        let content = UNMutableNotificationContent()
        content.title = title; content.body = body
        if let route { content.userInfo = ["route": route] }
        if sound { content.sound = .default }
        content.interruptionLevel = sound ? .timeSensitive : .passive
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: id, content: content, trigger: nil))
    }

    /// Recebe os toques nos botões da Live Activity (rodam aqui, no processo do app).
    static func installHandler() {
        LiveBridge.handler = { action in
            await MainActor.run { handle(action) }
        }
    }
    static func handle(_ action: String) {
        let tracker = RunTracker.shared
        switch action {
        case "run.pause": tracker.pause()
        case "run.resume": tracker.resume()
        case "run.finish":
            let kg = Double(Store.shared.db.profile.weight.replacingOccurrences(of: ",", with: "."))
            if let record = tracker.finish(weightKg: kg) { Store.shared.saveRun(record); RunTracker.lastFinished = record }
        case "set.done": WorkoutLive.shared.completeSet()
        case "rest.skip": WorkoutLive.shared.skipRest()
        case "rest.pause": WorkoutLive.shared.pauseRest()
        case "rest.resume": WorkoutLive.shared.resumeRest()
        case "exercise.next": WorkoutLive.shared.nextExercise()
        case "workout.finish": _ = WorkoutLive.shared.finish()
        default: break
        }
    }
}

// MARK: - Treino ao vivo: séries, descanso e próximo exercício (fonte única: Store + este objeto)
@MainActor final class WorkoutLive: NSObject, ObservableObject, CLLocationManagerDelegate {
    static let shared = WorkoutLive()
    /// Descanso: fim, total e (se pausado) quanto falta.
    @Published private(set) var restEnd: Date?
    @Published private(set) var restTotal: Double = 90
    @Published private(set) var restPaused: Double?
    @Published var finishedSets = 0
    private var restTask: Task<Void, Never>?
    private let keepAlive = CLLocationManager()
    private var lastTap = Date.distantPast
    var store: Store { .shared }
    var workout: Workout? { store.db.training?.active }

    override init() { super.init(); keepAlive.delegate = self }

    /// Exercício atual = o primeiro com série pendente.
    var current: (index: Int, set: Int)? {
        guard let w = workout else { return nil }
        for (i, ex) in w.exercises.enumerated() { if let k = ex.sets.firstIndex(where: { !$0.done }) { return (i, k) } }
        return nil
    }

    func state() -> WorkoutActivityAttributes.ContentState? {
        guard let w = workout else { return nil }
        let cur = current
        let ex = cur.map { w.exercises[$0.index] } ?? w.exercises.last
        let info = ex.flatMap { ExerciseDB.info($0.exercise) }
        let setCount: Int = ex?.sets.count ?? 0
        let name: String = ex?.name ?? w.routine
        let fallbackMuscle: String = info?.primary.first?.name ?? ""
        let muscle: String = ex?.group ?? fallbackMuscle
        let exerciseID: String = ex?.exercise ?? ""
        let image: String? = exerciseID.isEmpty ? nil : LiveImages.exerciseFile(exerciseID)
        let setIndex: Int = cur?.set ?? setCount
        let lastIndex: Int = max(0, w.exercises.count - 1)
        let number: Int = (cur?.index ?? lastIndex) + 1
        let end: Date? = restPaused == nil ? restEnd : nil
        let finished: Bool = cur == nil && !w.exercises.isEmpty
        return WorkoutActivityAttributes.ContentState(clockStart: w.start, exercise: name, muscle: muscle, exerciseID: exerciseID, imageFile: image,
                     setIndex: setIndex, setCount: setCount, exerciseNumber: number, exerciseCount: w.exercises.count,
                     restEnd: end, restTotal: restTotal, restPaused: restPaused, finished: finished, doneSets: w.doneSets)
    }
    func push(alert: String? = nil) {
        guard let s = state() else { return }
        if LiveSession.workoutActivity == nil { LiveSession.startWorkout(workout?.routine ?? "Treino", s) } else { LiveSession.updateWorkout(s, alert: alert) }
        if let id = workout.flatMap({ w in current.map { w.exercises[$0.index].exercise } }) { LiveImages.prepareExercise(id) { self.push() } }
    }

    /// Começa (ou retoma) o card ao vivo e mantém o app ativo em segundo plano durante o treino.
    func begin() {
        push()
        if LiveSession.available, [.authorizedAlways, .authorizedWhenInUse].contains(keepAlive.authorizationStatus) {
            // Localização de baixa precisão só para o iOS não suspender o app no descanso (os botões e o fim do descanso funcionam com a tela bloqueada).
            keepAlive.desiredAccuracy = kCLLocationAccuracyThreeKilometers
            keepAlive.distanceFilter = 3000
            keepAlive.pausesLocationUpdatesAutomatically = false
            keepAlive.allowsBackgroundLocationUpdates = true
            keepAlive.showsBackgroundLocationIndicator = false
            keepAlive.startUpdatingLocation()
        }
    }
    func stop() {
        keepAlive.stopUpdatingLocation(); keepAlive.allowsBackgroundLocationUpdates = false
        restTask?.cancel(); restEnd = nil; restPaused = nil
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ["mdl.rest"])
        LiveSession.endWorkout()
    }
    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {}

    private func debounce() -> Bool {
        guard Date.now.timeIntervalSince(lastTap) > 0.6 else { return false }
        lastTap = .now; return true
    }

    /// Marca a próxima série pendente (carga: digitada, senão a da série anterior/última vez) e inicia o descanso.
    func completeSet() {
        guard debounce(), restEnd == nil || restPaused != nil || (restEnd ?? .now) <= .now, let cur = current, var w = workout else { return }
        let history = store.db.training?.workouts ?? []
        let ex = w.exercises[cur.index]
        if w.exercises[cur.index].sets[cur.set].weight == nil {
            let previous = TrainingMath.previous(ex.exercise, in: history, before: w.start)
            w.exercises[cur.index].sets[cur.set].weight = TrainingMath.ghostWeight(sets: ex.sets, index: cur.set, previous: previous,
                                                                                   best: TrainingMath.bestWeight(ex.exercise, in: history, before: w.start))
        }
        w.exercises[cur.index].sets[cur.set].done = true
        w.exercises[cur.index].sets[cur.set].doneAt = .now
        let finished = w
        store.save { $0.training?.active = finished }
        finishedSets += 1
        if current == nil { setRest(nil); push(alert: "Treino completo! Abra o app para salvar."); return }
        setRest(Date.now.addingTimeInterval(Double(ex.rest > 0 ? ex.rest : LivePrefs.defaultRest)), total: Double(ex.rest > 0 ? ex.rest : LivePrefs.defaultRest))
    }
    /// Desfazer/alternar pela tela do app.
    func toggle(_ i: Int, _ j: Int, ghost: Double?) {
        guard var w = workout, w.exercises.indices.contains(i), w.exercises[i].sets.indices.contains(j) else { return }
        w.exercises[i].sets[j].done.toggle()
        let done = w.exercises[i].sets[j].done
        w.exercises[i].sets[j].doneAt = done ? .now : nil
        if done && w.exercises[i].sets[j].weight == nil { w.exercises[i].sets[j].weight = ghost }
        let rest = w.exercises[i].rest
        let next = w
        store.save { $0.training?.active = next }
        if done { finishedSets += 1; setRest(Date.now.addingTimeInterval(Double(rest)), total: Double(rest)) } else { push() }
    }
    func setRest(_ end: Date?, total: Double? = nil) {
        restTask?.cancel()
        restPaused = nil
        restEnd = end
        if let total { restTotal = max(1, total) }
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: ["mdl.rest"])
        push()
        guard let end, end > .now else { return }
        if LivePrefs.restAlert {
            let content = UNMutableNotificationContent()
            content.title = "Descanso terminou"; content.body = current.flatMap { c in workout.map { "\($0.exercises[c.index].name) · série \(c.set + 1)" } } ?? "Próxima série."
            content.sound = .default; content.interruptionLevel = .timeSensitive; content.userInfo = ["route": "treino"]
            center.add(UNNotificationRequest(identifier: "mdl.rest", content: content, trigger: UNTimeIntervalNotificationTrigger(timeInterval: end.timeIntervalSinceNow, repeats: false)))
        }
        restTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(max(0, end.timeIntervalSinceNow)))
            guard !Task.isCancelled, let self else { return }
            self.restEnd = nil
            self.push()
        }
    }
    func adjustRest(_ seconds: Double) {
        if let p = restPaused { restPaused = max(0, p + seconds); push(); return }
        guard let end = restEnd else { return }
        setRest(end.addingTimeInterval(seconds))
    }
    func skipRest() { guard debounce() else { return }; setRest(nil) }
    func pauseRest() {
        guard let end = restEnd, restPaused == nil else { return }
        restTask?.cancel()
        restPaused = max(0, end.timeIntervalSinceNow)
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ["mdl.rest"])
        push()
    }
    func resumeRest() {
        guard let left = restPaused else { return }
        restPaused = nil
        setRest(Date.now.addingTimeInterval(left))
    }
    /// Pula as séries restantes do exercício atual (não conta como feitas).
    func nextExercise() {
        guard debounce(), let cur = current, var w = workout else { return }
        w.exercises[cur.index].sets = w.exercises[cur.index].sets.filter(\.done)
        if w.exercises[cur.index].sets.isEmpty { w.exercises.remove(at: cur.index) }
        let next = w
        store.save { $0.training?.active = next }
        setRest(nil)
    }
    /// Finaliza e salva (mesma regra da tela do app: só séries feitas, marca o hábito uma vez).
    func finish() -> Workout? {
        stop()
        return store.finishActiveWorkout()
    }
}

extension Store {
    static let shared = Store()
    /// Salva o treino em andamento no histórico (sem duplicar o hábito do dia).
    func finishActiveWorkout() -> Workout? {
        guard var w = db.training?.active else { return nil }
        w.end = .now
        w.exercises = w.exercises.map { var e = $0; e.sets = e.sets.filter(\.done); return e }.filter { !$0.sets.isEmpty }
        let kg = Double(db.profile.weight.replacingOccurrences(of: ",", with: "."))
        w.kcal = TrainingMath.workoutCalories(w, weightKg: kg, end: w.end ?? .now)
        let finished = w
        save { db in
            db.training?.active = nil
            guard !finished.exercises.isEmpty || finished.cardioMinutes > 0 else { return }
            db.training?.workouts.append(finished)
            if let habit = db.habits.first(where: { $0.enabled && ["academia", "treino", "musculação"].contains($0.role.lowercased()) }) {
                let key = Database.key(.now, .current)
                var day = db.day(.now)
                if day.plan.contains(where: { $0.id == habit.id }) && day.count(habit) < day.target(habit) {
                    day.entries.append(Entry(habit: habit.id, time: .now, loggedAt: .now))
                    db.days[key] = day
                }
            }
        }
        return finished.exercises.isEmpty ? nil : finished
    }
}

// MARK: - Imagens para a extensão (só com App Group; sem ele, a extensão desenha o percurso e um ícone)
@MainActor enum LiveImages {
    private static var loading: Set<String> = []
    static func exerciseFile(_ id: String) -> String? {
        guard let dir = LiveFiles.folder else { return nil }
        let name = "ex-\(id).jpg"
        return FileManager.default.fileExists(atPath: dir.appending(path: name).path) ? name : nil
    }
    static func prepareExercise(_ id: String, done: @escaping () -> Void) {
        guard let dir = LiveFiles.folder, exerciseFile(id) == nil, !loading.contains(id), let url = ExerciseDB.info(id)?.imageURL() else { return }
        loading.insert(id)
        Task {
            defer { loading.remove(id) }
            guard let (data, _) = try? await URLSession.shared.data(from: url), let image = UIImage(data: data) else { return }
            let size = CGSize(width: 240, height: 240)
            let format = UIGraphicsImageRendererFormat(); format.scale = 1
            let jpg = UIGraphicsImageRenderer(size: size, format: format).jpegData(withCompressionQuality: 0.75) { _ in
                let s = max(size.width / image.size.width, size.height / image.size.height)
                let w = image.size.width * s, h = image.size.height * s
                image.draw(in: CGRect(x: (size.width - w) / 2, y: (size.height - h) / 2, width: w, height: h))
            }
            try? jpg.write(to: dir.appending(path: "ex-\(id).jpg"), options: .atomic)
            done()
        }
    }
    /// Mapa do percurso para o card (a cada ~60 s ou 150 m).
    /// Amigo correndo junto: rastro, cor e inicial.
    struct Companion { var coords: [CLLocationCoordinate2D]; var color: UIColor; var initial: String }
    static func routeSnapshot(_ points: [RunPoint], companions: [Companion] = []) async -> (file: String?, thumbnail: Data?)? {
        guard !points.isEmpty else { return nil }
        let coords = points.map { CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lon) }
        let all = coords + companions.flatMap(\.coords)
        let lats = all.map(\.latitude), lons = all.map(\.longitude)
        let center = CLLocationCoordinate2D(latitude: (lats.min()! + lats.max()!) / 2, longitude: (lons.min()! + lons.max()!) / 2)
        let options = MKMapSnapshotter.Options()
        options.region = MKCoordinateRegion(center: center, span: MKCoordinateSpan(latitudeDelta: max(0.003, (lats.max()! - lats.min()!) * 1.6), longitudeDelta: max(0.003, (lons.max()! - lons.min()!) * 1.6)))
        options.size = CGSize(width: 420, height: 320); options.scale = LiveFiles.folder != nil ? 2 : 1
        options.pointOfInterestFilter = .excludingAll
        options.traitCollection = UITraitCollection(userInterfaceStyle: .light)
        guard let snap = try? await MKMapSnapshotter(options: options).start() else { return nil }
        let purple = UIColor(red: 0.545, green: 0.361, blue: 0.965, alpha: 1)
        let image = UIGraphicsImageRenderer(size: options.size, format: { let f = UIGraphicsImageRendererFormat(); f.scale = options.scale; return f }()).image { _ in
            snap.image.draw(at: .zero)
            // Amigos por perto: rastro fino na cor deles e bolinha com a inicial.
            for c in companions where c.coords.count > 0 {
                let path = UIBezierPath()
                for (i, p) in c.coords.enumerated() { let q = snap.point(for: p); i == 0 ? path.move(to: q) : path.addLine(to: q) }
                path.lineWidth = 4; path.lineCapStyle = .round; path.lineJoinStyle = .round
                c.color.withAlphaComponent(0.85).setStroke(); path.stroke()
                let q = snap.point(for: c.coords.last!)
                UIColor.white.setFill(); UIBezierPath(ovalIn: CGRect(x: q.x - 13, y: q.y - 13, width: 26, height: 26)).fill()
                c.color.setFill(); UIBezierPath(ovalIn: CGRect(x: q.x - 10, y: q.y - 10, width: 20, height: 20)).fill()
                let text = NSAttributedString(string: c.initial, attributes: [.font: UIFont.systemFont(ofSize: 11, weight: .heavy), .foregroundColor: UIColor.white])
                let size = text.size(); text.draw(at: CGPoint(x: q.x - size.width / 2, y: q.y - size.height / 2))
            }
            let path = UIBezierPath()
            for (i, c) in coords.enumerated() { let p = snap.point(for: c); i == 0 ? path.move(to: p) : path.addLine(to: p) }
            path.lineWidth = 7; path.lineCapStyle = .round; path.lineJoinStyle = .round
            purple.setStroke(); path.stroke()
            for (c, color) in [(coords.first!, UIColor(red: 0.32, green: 0.78, blue: 0.36, alpha: 1)), (coords.last!, purple)] {
                let p = snap.point(for: c)
                UIColor.white.setFill(); UIBezierPath(ovalIn: CGRect(x: p.x - 11, y: p.y - 11, width: 22, height: 22)).fill()
                color.setFill(); UIBezierPath(ovalIn: CGRect(x: p.x - 7, y: p.y - 7, width: 14, height: 14)).fill()
            }
        }
        // Miniatura leve sempre vai junto: com o app reassinado (SideInstaller/Scarlet) o widget
        // pode não enxergar a pasta compartilhada, e aí só sobrava o traço no fundo branco.
        var tiny: Data?
        // Reserve space for metrics and up to 48 GPS points in the 4 KB ActivityKit payload.
        for width in [150, 120, 96, 72] where tiny == nil {
            let size = CGSize(width: CGFloat(width), height: CGFloat(width) * 0.76)
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            let data = UIGraphicsImageRenderer(size: size, format: format).jpegData(withCompressionQuality: 0.45) { _ in
                image.draw(in: CGRect(origin: .zero, size: size))
            }
            if data.count <= 1900 { tiny = data }
        }
        guard let dir = LiveFiles.folder else { return tiny.map { (nil, $0) } }
        let name = "map-\(Int(Date.now.timeIntervalSince1970)).jpg"
        guard let data = image.jpegData(compressionQuality: 0.7) else { return (nil, tiny) }
        // Apaga os mapas anteriores.
        for old in (try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? [] where old.hasPrefix("map-") { try? FileManager.default.removeItem(at: dir.appending(path: old)) }
        guard (try? data.write(to: dir.appending(path: name), options: .atomic)) != nil else { return (nil, tiny) }
        return (name, tiny)
    }
    /// Percurso reduzido (até 48 pontos) em coordenadas 0…1000 para desenhar na extensão.
    static func reducedRoute(_ points: [RunPoint]) -> (route: [Int], aspect: Double) {
        guard points.count > 1 else { return ([], 1) }
        let step = max(1, (points.count + 46) / 47)
        var picked = stride(from: 0, to: points.count, by: step).map { points[$0] }
        if let last = points.last, picked.last != last { picked.append(last) }
        let latMid = (points.map(\.lat).min()! + points.map(\.lat).max()!) / 2
        let k = cos(latMid * .pi / 180)
        let xs = picked.map { $0.lon * k }, ys = picked.map(\.lat)
        let minX = xs.min()!, maxX = xs.max()!, minY = ys.min()!, maxY = ys.max()!
        let w = max(maxX - minX, 1e-6), h = max(maxY - minY, 1e-6), side = max(w, h)
        var route: [Int] = []
        for i in xs.indices {
            let x: Double = (xs[i] - minX) / side * 1000
            let y: Double = (maxY - ys[i]) / side * 1000
            route.append(Int(x)); route.append(Int(y))
        }
        return (route, w / h)
    }
}

/// Configurações → Atividades ao vivo.
struct LiveActivitySettings: View {
    @AppStorage("live.enabled") private var enabled = true
    @AppStorage("live.run") private var run = true
    @AppStorage("live.workout") private var workout = true
    @AppStorage("live.route") private var route = true
    @AppStorage("live.kcal") private var kcal = true
    @AppStorage("live.restAlert") private var restAlert = true
    @AppStorage("live.defaultRest") private var defaultRest = 90
    var body: some View {
        Form {
            Section {
                LabeledContent("Extensão no app") { Text(LiveSession.extensionInstalled ? "Instalada" : "Não instalada").foregroundStyle(LiveSession.extensionInstalled ? accentInk : Tone.rose.ink) }
                LabeledContent("Permitido pelo iPhone") { Text(LiveSession.systemAllows ? "Sim" : "Não").foregroundStyle(LiveSession.systemAllows ? accentInk : Tone.rose.ink) }
                if !LiveSession.extensionInstalled {
                    Text("Esta instalação não tem a tela de bloqueio ao vivo. Na próxima atualização, use “Atualizar com SideInstaller” para instalar a versão completa.").font(.caption).foregroundStyle(muted)
                } else if !LiveSession.systemAllows {
                    Text("Ative em Ajustes → Medellin → Atividades ao Vivo.").font(.caption).foregroundStyle(muted)
                    Button("Abrir Ajustes") { if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) } }
                }
            } header: { Text("Status") }
            Section("No Medellin") {
                Toggle("Ativar atividades ao vivo", isOn: $enabled)
                Toggle("Corrida na tela de bloqueio", isOn: $run).disabled(!enabled)
                Toggle("Academia na tela de bloqueio", isOn: $workout).disabled(!enabled)
                Toggle("Mostrar percurso", isOn: $route).disabled(!enabled)
                Toggle("Mostrar calorias", isOn: $kcal).disabled(!enabled)
            }
            Section("Descanso") {
                Stepper("Descanso padrão: \(defaultRest) s", value: $defaultRest, in: 15...300, step: 15)
                Toggle("Avisar quando o descanso acabar", isOn: $restAlert)
                Text("Cada exercício pode ter o próprio descanso na rotina; o padrão vale quando ele não tem.").font(.caption).foregroundStyle(muted)
            }
            Section {
                Text("A Dynamic Island mostra a mesma atividade da tela de bloqueio; o iPhone decide quando exibi-la. Durante o treino, o MDL usa localização de baixa precisão para continuar ativo com a tela bloqueada (sem a barrinha azul).")
                    .font(.caption).foregroundStyle(muted)
            }
        }.softBackground().tint(accent).navigationTitle("Atividades ao vivo")
    }
}

/// Aviso curto quando o card da tela de bloqueio / Dynamic Island não pode aparecer.
struct LiveBlockerNote: View {
    var text: String
    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "lock.iphone").foregroundStyle(.orange)
            VStack(alignment: .leading, spacing: 6) {
                Text("Sem card na tela de bloqueio").font(.subheadline.bold())
                Text(text).font(.caption).foregroundStyle(.secondary)
                if !LiveSession.systemAllows {
                    Button("Abrir Ajustes") { if let u = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(u) } }.font(.caption.bold())
                }
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}
