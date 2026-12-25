import SwiftUI
import HealthKit
import CoreLocation

/// Apple Saúde: lê sono, passos, calorias, batimentos e treinos do relógio (Amazfit pelo Zepp, Apple Watch, Garmin…).
/// Corridas do relógio viram corridas do app (com mapa); outros treinos entram no gasto do dia; sono vai para Hoje e o assistente.
@MainActor final class HealthSync: ObservableObject {
    static let shared = HealthSync()
    static let enabledKey = "mdl.health.enabled"
    private let store = HKHealthStore()

    struct Today: Equatable { var steps = 0; var activeKcal = 0; var restingHR: Int?; var hrv: Int? }
    @Published var today = Today()
    @Published var lastSync: Date?
    @Published var problem: String?
    @Published var busy = false

    static var available: Bool { HKHealthStore.isHealthDataAvailable() }
    static var enabled: Bool { UserDefaults.standard.bool(forKey: enabledKey) }

    private var readTypes: Set<HKObjectType> {
        var t: Set<HKObjectType> = [HKObjectType.workoutType(), HKSeriesType.workoutRoute(), HKCategoryType(.sleepAnalysis)]
        for q: HKQuantityTypeIdentifier in [.bodyMass, .stepCount, .activeEnergyBurned, .basalEnergyBurned, .heartRate, .restingHeartRate,
                                            .heartRateVariabilitySDNN, .distanceWalkingRunning, .vo2Max] {
            t.insert(HKQuantityType(q))
        }
        return t
    }

    func connect(into app: Store) async {
        guard Self.available else { problem = "Apple Saúde não está disponível neste aparelho."; return }
        do {
            try await store.requestAuthorization(toShare: [], read: readTypes)
            UserDefaults.standard.set(true, forKey: Self.enabledKey)
            await sync(into: app)
        } catch { problem = "Não deu para pedir acesso ao Apple Saúde: \(error.localizedDescription)" }
    }

    func disconnect() { UserDefaults.standard.set(false, forKey: Self.enabledKey); today = Today() }

    /// Busca tudo dos últimos dias. Barato: pode rodar sempre que o app abre.
    func sync(into app: Store, days: Int = 14) async {
        guard Self.enabled, Self.available, !busy else { return }
        busy = true; defer { busy = false }
        problem = nil
        let since = Calendar.current.date(byAdding: .day, value: -days, to: .now) ?? .now
        today = await todaySummary()
        let nights = await sleepNights(since: since)
        let (runs, others) = await workouts(since: since)
        var newRuns: [RunRecord] = []
        for (w, kcal) in runs {
            let existing = (app.db.runs ?? []) + newRuns
            guard !existing.contains(where: { HealthMerge.overlaps(($0.start, $0.end), (w.startDate, w.endDate)) }) else { continue }
            newRuns.append(await runRecord(w, kcal: kcal))
        }
        app.save { db in
            if !nights.isEmpty { db.sleepNights = HealthMerge.merge(db.sleepNights ?? [], nights) }
            var list = db.watchWorkouts ?? []
            for w in others where !list.contains(where: { $0.id == w.id }) {
                // Treino que o app já registrou (academia ao vivo) não conta duas vezes.
                let inApp = (db.training?.workouts ?? []).contains { HealthMerge.overlaps(($0.start, $0.end ?? $0.start.addingTimeInterval(3600)), (w.start, w.end)) }
                if !inApp { list.append(w) }
            }
            db.watchWorkouts = Array(list.sorted { $0.start < $1.start }.suffix(200))
        }
        for r in newRuns {
            app.saveRun(r)
            Inbox.shared.add(id: "health.run." + r.start.timeIntervalSince1970.description, date: r.end, title: "Corrida do relógio importada",
                             body: String(format: "%.2f km em %@", r.distance / 1000, RunMath.clock(r.duration)).replacingOccurrences(of: ".", with: ","), route: "run")
        }
        lastSync = .now
    }

    // MARK: Hoje

    private func sum(_ id: HKQuantityTypeIdentifier, unit: HKUnit, from: Date, to: Date) async -> Double {
        let type = HKQuantityType(id)
        let q = HKStatisticsQueryDescriptor(predicate: .quantitySample(type: type, predicate: HKQuery.predicateForSamples(withStart: from, end: to)), options: .cumulativeSum)
        return (try? await q.result(for: store))?.sumQuantity()?.doubleValue(for: unit) ?? 0
    }
    private func latest(_ id: HKQuantityTypeIdentifier, unit: HKUnit, since: Date) async -> Double? {
        let q = HKSampleQueryDescriptor(predicates: [.quantitySample(type: HKQuantityType(id), predicate: HKQuery.predicateForSamples(withStart: since, end: nil))],
                                        sortDescriptors: [SortDescriptor(\.endDate, order: .reverse)], limit: 1)
        return (try? await q.result(for: store))?.first?.quantity.doubleValue(for: unit)
    }
    private func todaySummary() async -> Today {
        let start = Calendar.current.startOfDay(for: .now)
        let steps = await sum(.stepCount, unit: .count(), from: start, to: .now)
        let kcal = await sum(.activeEnergyBurned, unit: .kilocalorie(), from: start, to: .now)
        let week = start.addingTimeInterval(-7 * 86400)
        let rhr = await latest(.restingHeartRate, unit: HKUnit.count().unitDivided(by: .minute()), since: week)
        let hrv = await latest(.heartRateVariabilitySDNN, unit: .secondUnit(with: .milli), since: week)
        return Today(steps: Int(steps), activeKcal: Int(kcal), restingHR: rhr.map { Int($0.rounded()) }, hrv: hrv.map { Int($0.rounded()) })
    }

    // MARK: Sono

    private func sleepNights(since: Date) async -> [SleepNight] {
        let q = HKSampleQueryDescriptor(predicates: [.categorySample(type: HKCategoryType(.sleepAnalysis), predicate: HKQuery.predicateForSamples(withStart: since, end: nil))],
                                        sortDescriptors: [SortDescriptor(\.startDate)])
        guard let samples = try? await q.result(for: store) else { return [] }
        func stage(_ v: Int) -> String {
            switch HKCategoryValueSleepAnalysis(rawValue: v) {
            case .asleepDeep: "deep"
            case .asleepREM: "rem"
            case .asleepCore: "core"
            case .awake: "awake"
            case .inBed: "inBed"
            default: "asleep"
            }
        }
        // A noite pertence ao dia em que a pessoa acordou.
        let cal = Calendar.current
        let f = DateFormatter(); f.calendar = cal; f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd"
        var groups: [String: [(Date, Date, String)]] = [:]
        var sources: [String: String] = [:]
        for s in samples {
            // Pedaço que termina até 18h conta para aquele dia; depois das 18h, para a noite seguinte.
            let key = f.string(from: s.endDate.addingTimeInterval(6 * 3600))
            groups[key, default: []].append((s.startDate, s.endDate, stage(s.value)))
            sources[key] = s.sourceRevision.source.name
        }
        return groups.compactMap { HealthMerge.night(day: $0.key, parts: $0.value, source: sources[$0.key]) }
    }

    // MARK: Treinos

    private func workouts(since: Date) async -> ([(HKWorkout, Int?)], [WatchWorkout]) {
        let q = HKSampleQueryDescriptor(predicates: [.workout(HKQuery.predicateForSamples(withStart: since, end: nil))], sortDescriptors: [SortDescriptor(\.startDate)])
        guard let list = try? await q.result(for: store) else { return ([], []) }
        let mine = Bundle.main.bundleIdentifier ?? ""
        var runs: [(HKWorkout, Int?)] = [], others: [WatchWorkout] = []
        for w in list where w.sourceRevision.source.bundleIdentifier != mine && w.duration >= 300 {
            let kcal = w.statistics(for: HKQuantityType(.activeEnergyBurned))?.sumQuantity().map { Int($0.doubleValue(for: .kilocalorie())) }
            let dist = w.statistics(for: HKQuantityType(.distanceWalkingRunning))?.sumQuantity()?.doubleValue(for: .meter())
            let hr = w.statistics(for: HKQuantityType(.heartRate))?.averageQuantity().map { Int($0.doubleValue(for: HKUnit.count().unitDivided(by: .minute()))) }
            if w.workoutActivityType == .running, (dist ?? 0) >= 300 { runs.append((w, kcal)); continue }
            others.append(WatchWorkout(id: w.uuid.uuidString, kind: Self.name(w.workoutActivityType), start: w.startDate, end: w.endDate,
                                       kcal: kcal, distance: dist, avgHeartRate: hr, source: w.sourceRevision.source.name))
        }
        return (runs, others)
    }

    private func runRecord(_ w: HKWorkout, kcal: Int?) async -> RunRecord {
        let dist = w.statistics(for: HKQuantityType(.distanceWalkingRunning))?.sumQuantity()?.doubleValue(for: .meter()) ?? 0
        let locations = await route(of: w)
        let points = locations.map { RunPoint(lat: $0.coordinate.latitude, lon: $0.coordinate.longitude, alt: $0.altitude, t: $0.timestamp.timeIntervalSince(w.startDate)) }
        // Mesma subida filtrada da corrida gravada no app (ruído do GPS não vira morro).
        let gain = RunMath.elevationGain(points)
        // Parciais por km a partir da rota (sem rota, ficam vazias).
        var splits: [Double] = [], acc = 0.0, last = 0.0
        for (a, b) in zip(points, points.dropFirst()) {
            acc += RunMath.meters(a, b)
            if acc >= Double(splits.count + 1) * 1000 { splits.append(b.t - last); last = b.t }
        }
        return RunRecord(start: w.startDate, end: w.endDate, duration: w.duration, distance: dist, points: points, splits: splits,
                         elevationGain: points.isEmpty ? 0 : gain, kcal: kcal)
    }

    private func route(of w: HKWorkout) async -> [CLLocation] {
        let rq = HKSampleQueryDescriptor(predicates: [.sample(type: HKSeriesType.workoutRoute(), predicate: HKQuery.predicateForObjects(from: w))], sortDescriptors: [])
        guard let route = (try? await rq.result(for: store))?.first as? HKWorkoutRoute else { return [] }
        return await withCheckedContinuation { cont in
            var all: [CLLocation] = []
            var resumed = false
            let q = HKWorkoutRouteQuery(route: route) { _, locations, done, error in
                if let locations { all.append(contentsOf: locations) }
                if (done || error != nil) && !resumed { resumed = true; cont.resume(returning: all) }
            }
            store.execute(q)
        }
    }

    static func name(_ t: HKWorkoutActivityType) -> String {
        switch t {
        case .traditionalStrengthTraining, .functionalStrengthTraining: "Musculação"
        case .cycling: "Bike"
        case .walking: "Caminhada"
        case .swimming: "Natação"
        case .highIntensityIntervalTraining: "HIIT"
        case .soccer: "Futebol"
        case .surfingSports: "Surf"
        case .yoga: "Yoga"
        case .elliptical: "Elíptico"
        case .rowing: "Remo"
        case .hiking: "Trilha"
        case .crossTraining: "Cross training"
        case .running: "Corrida"
        default: "Treino"
        }
    }
}

/// Card do Apple Saúde (Integrações e Hoje).
struct HealthCard: View {
    @EnvironmentObject var store: Store
    @ObservedObject var health = HealthSync.shared
    @AppStorage(HealthSync.enabledKey) private var enabled = false
    var compact = false
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                IconBadge(symbol: "heart.fill", tone: .rose, size: 38)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Apple Saúde").font(.headline).foregroundStyle(ink)
                    Text(statusText).font(.caption).foregroundStyle(muted)
                }
                Spacer()
                if health.busy { ProgressView() }
            }
            if enabled {
                let t = health.today
                HStack(spacing: 8) {
                    stat("figure.walk", t.steps.formatted(), "passos")
                    stat("flame.fill", "\(t.activeKcal)", "kcal ativas")
                    if let n = lastNight { stat("bed.double.fill", Self.hours(n.asleep), "de sono") }
                    if let hr = t.restingHR { stat("heart.fill", "\(hr)", "bpm repouso") }
                }
                if !compact, let n = lastNight {
                    Text(Self.nightText(n)).font(.caption).foregroundStyle(muted)
                }
                if !compact {
                    HStack {
                        Button("Atualizar agora") { Task { await health.sync(into: store) } }.font(.subheadline.weight(.semibold))
                        Spacer()
                        Button("Desligar", role: .destructive) { health.disconnect() }.font(.subheadline)
                    }
                }
            } else {
                Button { Task { await health.connect(into: store) } } label: { Label("Conectar Apple Saúde", systemImage: "link").frame(maxWidth: .infinity) }.buttonStyle(SoftButtonStyle())
                if !compact {
                    Text("Amazfit (Bip 6 e outros): no app Zepp, vá em Perfil → Adicionar contas → Apple Saúde e ative tudo. O Zepp manda sono, passos, batimentos e treinos para o Saúde, e o Medellin lê de lá.")
                        .font(.caption).foregroundStyle(muted)
                }
            }
            if let p = health.problem { Text(p).font(.caption).foregroundStyle(Tone.rose.ink) }
        }
    }
    private var lastNight: SleepNight? { store.db.sleepNights?.last }
    private var statusText: String {
        guard enabled else { return "Sono, passos, calorias, batimentos e treinos do relógio" }
        guard let d = health.lastSync else { return "Conectado" }
        return "Atualizado " + d.formatted(.relative(presentation: .named))
    }
    static func nightText(_ n: SleepNight) -> String {
        var t: String = "Última noite: " + n.bed.formatted(date: .omitted, time: .shortened)
        t += " → " + n.wake.formatted(date: .omitted, time: .shortened)
        if let d = n.deep { t += " · profundo " + hours(d) }
        if let r = n.rem { t += " · REM " + hours(r) }
        if let s = n.source { t += " · " + s }
        return t
    }
    static func hours(_ m: Int) -> String { "\(m / 60)h" + (m % 60 > 0 ? String(format: "%02d", m % 60) : "") }
    private func stat(_ symbol: String, _ value: String, _ label: String) -> some View {
        VStack(spacing: 2) {
            Image(systemName: symbol).font(.caption).foregroundStyle(Tone.rose.ink)
            Text(value).font(.subheadline.weight(.bold)).foregroundStyle(ink).monospacedDigit()
            Text(label).font(.caption2).foregroundStyle(muted)
        }.frame(maxWidth: .infinity).padding(.vertical, 6).background(Tone.rose.fill.opacity(0.5), in: RoundedRectangle(cornerRadius: 12))
    }
}
