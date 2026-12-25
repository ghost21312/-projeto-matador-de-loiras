import SwiftUI

/// Gasto com exercício (corrida, academia e atividades extras), já LÍQUIDO (sem o repouso que a TMB conta).
/// A meta do dia já soma a média diária de exercício dos últimos 7 dias: não precisa "comer de volta".
struct ExerciseBurn: Identifiable {
    enum Kind { case run, gym, extra }
    var id: String
    var date: Date
    var title: String
    var detail: String
    var kcal: Int
    var kind: Kind
    var symbol: String { switch kind { case .run: "figure.run"; case .gym: "dumbbell.fill"; case .extra: "star.fill" } }
    var tone: Tone { switch kind { case .run: .sand; case .gym: .green; case .extra: .lilac } }
}

enum ExerciseEnergy {
    static func all(_ db: Database) -> [ExerciseBurn] {
        let kg = weight(db)
        // Corrida gravada no app (com GPS): recalcula pelo gasto líquido atual. Importada do Saúde/Strava: usa o valor salvo.
        var runList: [RunRecord] = []
        for r in (db.runs ?? []).sorted(by: { $0.start < $1.start }) {
            // Mesma corrida importada duas vezes (Saúde + print do Strava, que pode vir com horário aproximado):
            // início a menos de 2 h e distância parecida, ou horários sobrepostos. Duas corridas manhã/noite contam as duas.
            let dup = runList.contains { o -> Bool in
                if HealthMerge.overlaps((o.start, o.end), (r.start, r.end)) { return true }
                guard o.distance > 0 else { return false }
                let gap: Double = abs(o.distance - r.distance)
                if abs(o.start.timeIntervalSince(r.start)) < 2 * 3600 && gap <= max(150, o.distance * 0.05) { return true }
                // Print/manual sem rota (horário aproximado) × corrida com rota no mesmo dia e distância quase igual.
                let oneWithoutRoute: Bool = o.points.isEmpty != r.points.isEmpty
                return oneWithoutRoute && Calendar.current.isDate(o.start, inSameDayAs: r.start) && gap <= max(100, o.distance * 0.02)
            }
            if !dup { runList.append(r) }
        }
        let runs: [ExerciseBurn] = runList.map { r -> ExerciseBurn in
            // Importada (Strava costuma dar o gasto bruto): fica com o menor entre o valor salvo e o líquido pela ACSM.
            let climb = r.points.isEmpty ? r.elevationGain : RunMath.elevationGain(r.points)
            let net = RunMath.calories(distance: r.distance, duration: r.duration, elevationGain: climb, weightKg: kg)
            let saved: [Int] = [r.kcal, net].compactMap { $0 }
            let kcal: Int = !r.points.isEmpty ? (net ?? r.kcal ?? 0) : (saved.min() ?? 0)
            return ExerciseBurn(id: "r" + r.id.uuidString, date: r.start, title: "Corrida", detail: String(format: "%.2f km · %@", r.distance / 1000, RunMath.clock(r.duration)).replacingOccurrences(of: ".", with: ","), kcal: kcal, kind: .run)
        }
        let workouts = db.training?.workouts ?? []
        let gym: [ExerciseBurn] = workouts.map { w -> ExerciseBurn in
            // Recalcula pelo gasto líquido (treinos antigos foram salvos com o valor bruto).
            let kcal = TrainingMath.workoutCalories(w, weightKg: kg, end: w.end ?? w.start) ?? w.kcal ?? 0
            return ExerciseBurn(id: "w" + w.id.uuidString, date: w.start, title: w.routine, detail: "\(Int(((w.end ?? w.start).timeIntervalSince(w.start)) / 60)) min · \(w.doneSets) séries" + (w.cardioMinutes > 0 ? " · \(w.cardioMinutes) min de cardio" : ""), kcal: kcal, kind: .gym)
        }
        let extras: [ExerciseBurn] = (db.extras ?? []).map { e -> ExerciseBurn in
            // O Leo estima MET × peso × horas (bruto); tira o repouso (1 MET) que a TMB já conta.
            let hours: Double = Double(max(0, min(e.minutes, 600))) / 60
            let rest = Int((kg ?? 0) * hours)
            return ExerciseBurn(id: "e" + e.id.uuidString, date: e.date, title: (e.emoji.map { $0 + " " } ?? "") + e.title, detail: "\(e.minutes) min" + (e.intensity.map { " · \($0)" } ?? ""), kcal: max(0, (e.kcal ?? 0) - rest), kind: .extra)
        }
        // Treino do relógio que coincide com algo do app (treino, corrida ou atividade) ou com outro do relógio conta uma vez só.
        var taken: [(Date, Date)] = workouts.map { ($0.start, $0.end ?? $0.start.addingTimeInterval(3600)) }
        taken += runList.map { ($0.start, $0.end) }
        // Atividade dita depois ("joguei bola 1 h") pode ter sido salva com a hora do fim: reserva antes e depois.
        for e in db.extras ?? [] {
            let span: TimeInterval = Double(max(1, e.minutes)) * 60
            taken.append((e.date.addingTimeInterval(-span), e.date.addingTimeInterval(span)))
        }
        var watch: [ExerciseBurn] = []
        // Cada treino do app "absorve" no máximo um treino de força do relógio (o mais próximo); se já coincide com um, não absorve outro.
        let strengthKinds = ["Musculação", "Cross training"]
        let allWatch = db.watchWorkouts ?? []
        let freeApp: [Workout] = workouts.filter { a in
            let span: (Date, Date) = (a.start, a.end ?? a.start.addingTimeInterval(3600))
            return a.doneSets > 0 && !allWatch.contains { HealthMerge.overlaps(span, ($0.start, $0.end)) }
        }
        let strengthWatch: [WatchWorkout] = allWatch.filter { w in
            strengthKinds.contains(w.kind) && !taken.contains { HealthMerge.overlaps($0, (w.start, w.end)) }
        }
        // Casamento pelos pares mais próximos primeiro (até 18 h), um para um.
        var pairs: [(gap: TimeInterval, watch: String, app: UUID)] = []
        for w in strengthWatch {
            for a in freeApp {
                let g: TimeInterval = abs(a.start.timeIntervalSince(w.start))
                if g < 18 * 3600 { pairs.append((gap: g, watch: w.id, app: a.id)) }
            }
        }
        var absorbed = Set<String>(), usedApp = Set<UUID>()
        for p in pairs.sorted(by: { $0.gap < $1.gap }) where !absorbed.contains(p.watch) && !usedApp.contains(p.app) {
            absorbed.insert(p.watch); usedApp.insert(p.app)
        }
        for w in (db.watchWorkouts ?? []).sorted(by: { ($0.kcal ?? 0) > ($1.kcal ?? 0) }) {
            guard !taken.contains(where: { HealthMerge.overlaps($0, (w.start, w.end)) }) else { continue }
            // Treino lançado depois no app (até 18 h, ex.: na manhã seguinte) com outro horário: o par mais próximo conta uma vez.
            if absorbed.contains(w.id) { continue }
            taken.append((w.start, w.end))
            var detail: String = "\(w.minutes) min"
            if let hr = w.avgHeartRate { detail += " · \(hr) bpm" }
            if let s = w.source { detail += " · " + s }
            let kind: ExerciseBurn.Kind = w.kind == "Musculação" ? .gym : .extra
            watch.append(ExerciseBurn(id: "h" + w.id, date: w.start, title: "⌚️ " + w.kind, detail: detail, kcal: w.kcal ?? 0, kind: kind))
        }
        var all: [ExerciseBurn] = runs
        all += gym
        all += extras
        all += watch
        return all.sorted { $0.date > $1.date }
    }
    /// Média diária de exercício nos 7 dias antes de `day` (hoje não entra, para a meta não mudar no meio do dia).
    /// Nos primeiros dias de uso divide pelos dias que existem.
    static func dailyAverage(_ db: Database, before day: Date) -> Double {
        let cal = Calendar.current
        let end = cal.startOfDay(for: day), start = end.addingTimeInterval(-7 * 86400)
        // Histórico importado (Saúde puxa 14 dias) conta como dias que existem: começa no gasto mais antigo, se for antes do 1º uso.
        let burns = all(db)
        let oldest = burns.map(\.date).filter { $0 < end }.min()
        let first = [db.first, oldest].compactMap { $0 }.min()
        let since = first.map { cal.startOfDay(for: $0) } ?? start
        // No começo divide por pelo menos 3 dias: um treino no 1º dia não vira +800 kcal na meta.
        let days = max(3, min(7, cal.dateComponents([.day], from: max(start, since), to: end).day ?? 7))
        return Double(burns.filter { $0.date >= start && $0.date < end }.reduce(0) { $0 + $1.kcal }) / Double(days)
    }
    /// Peso para a meta e os macros: o registro mais recente entre o perfil e o histórico corporal; senão o do plano.
    static func weight(_ db: Database) -> Double? {
        let ok: (Double) -> Double? = { (25...350).contains($0) ? $0 : nil }
        let profile = Double(db.profile.weight.replacingOccurrences(of: ",", with: ".")).flatMap(ok)
        // Registro do histórico mais novo que a última vez que o perfil foi mudado não tem como saber; o perfil é atualizado
        // junto com cada registro (check-in, histórico, Leo). Sem perfil, usa o último registro.
        let record = (db.care.bodyRecords ?? []).filter { $0.weight != nil }.max { $0.date < $1.date }?.weight.flatMap(ok)
        return profile ?? record ?? db.nutritionPlan?.weight.flatMap(ok)
    }
    /// Meta do dia: gasto sem exercício + média de exercício da semana + ajuste do objetivo (ou a meta fixa da pessoa).
    static func goal(_ db: Database, on day: Date) -> (kcal: Int, protein: Int, fat: Int, carbs: Int)? {
        let plan = db.nutritionPlan
        let kg = weight(db) ?? plan.map { Double($0.protein) / $0.goal.proteinPerKg }.flatMap { (25...350).contains($0) ? $0 : nil } ?? 70
        if db.kcalManual == true, let k = db.kcalGoal, k > 0 {
            let m = Energy.macros(k, weightKg: kg, goal: plan?.goal ?? .maintain)
            return (Int(k), m.protein, m.fat, m.carbs)
        }
        guard let p = plan else { return db.kcalGoal.map { k in let m = Energy.macros(k, weightKg: kg, goal: .maintain); return (Int(k), m.protein, m.fat, m.carbs) } }
        // Peso mudou: a TMB acompanha (Mifflin: 10 kcal por kg), e o gasto sem exercício também.
        return Energy.dailyGoal(p.updated(weightKg: kg), weightKg: kg, avgExercise: dailyAverage(db, before: day))
    }
    static func total(_ db: Database, from: Date, to: Date) -> Int {
        all(db).filter { $0.date >= from && $0.date < to }.reduce(0) { $0 + $1.kcal }
    }
    static func today(_ db: Database, _ day: Date = .now) -> Int {
        let start = Calendar.current.startOfDay(for: day)
        return total(db, from: start, to: start.addingTimeInterval(86400))
    }
    /// Semana de segunda a domingo que contém a data.
    static func week(_ date: Date) -> (Date, Date) {
        var cal = Calendar.current; cal.firstWeekday = 2
        let start = cal.dateInterval(of: .weekOfYear, for: date)?.start ?? cal.startOfDay(for: date)
        return (start, start.addingTimeInterval(7 * 86400))
    }
}

/// Card "Calorias gastas na semana" (corrida + academia + extras), com toque para o histórico.
struct WeeklyBurnCard: View {
    @EnvironmentObject var store: Store
    var body: some View {
        let (start, end) = ExerciseEnergy.week(.now)
        let items = ExerciseEnergy.all(store.db).filter { $0.date >= start && $0.date < end }
        let total = items.reduce(0) { $0 + $1.kcal }
        let cal = Calendar.current
        let days = (0..<7).map { i in start.addingTimeInterval(Double(i) * 86400) }
        let perDay = days.map { d in items.filter { cal.isDate($0.date, inSameDayAs: d) }.reduce(0) { $0 + $1.kcal } }
        let peak = max(1, perDay.max() ?? 1)
        NavigationLink { BurnHistoryView() } label: {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 12) {
                    IconBadge(symbol: "flame.fill", tone: .rose, size: 42)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Calorias gastas na semana").font(.headline).foregroundStyle(ink)
                        Text("Corrida, academia e extras · a meta já inclui a média").font(.caption).foregroundStyle(muted)
                    }
                    Spacer()
                    Image(systemName: "chevron.right").foregroundStyle(muted)
                }
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("≈ \(total)").font(.system(.largeTitle, design: .rounded).bold()).foregroundStyle(ink).contentTransition(.numericText())
                    Text("kcal").font(.headline).foregroundStyle(muted)
                    Spacer()
                    Text("\(items.filter { $0.kind == .run }.count) corridas · \(items.filter { $0.kind == .gym }.count) treinos").font(.caption).foregroundStyle(muted)
                }
                HStack(alignment: .bottom, spacing: 8) {
                    ForEach(0..<7, id: \.self) { i in
                        VStack(spacing: 4) {
                            RoundedRectangle(cornerRadius: 5, style: .continuous)
                                .fill(cal.isDateInToday(days[i]) ? Tone.rose.ink : Tone.rose.fill)
                                .frame(height: max(4, 54 * Double(perDay[i]) / Double(peak)))
                            Text(days[i].formatted(.dateTime.weekday(.narrow))).font(.caption2).foregroundStyle(muted)
                        }.frame(maxWidth: .infinity)
                    }
                }.frame(height: 72)
            }.panel()
        }.buttonStyle(.plain)
    }
}

/// Histórico de exercícios com as calorias de cada um.
struct BurnHistoryView: View {
    @EnvironmentObject var store: Store
    var body: some View {
        let items = ExerciseEnergy.all(store.db)
        let cal = Calendar.current
        let weeks = Dictionary(grouping: items) { ExerciseEnergy.week($0.date).0 }.sorted { $0.key > $1.key }
        List {
            Section { Text("A meta da dieta já soma a média diária destas calorias nos últimos 7 dias: não coma de volta o exercício. São gasto líquido, sem o repouso que a TMB já conta (ACSM para corrida, METs do Compendium 2024 para academia; relógio quando houver). Treino que aparece no app e no relógio conta uma vez só.").font(.caption).foregroundStyle(muted) }
            ForEach(weeks, id: \.key) { week, list in
                Section {
                    ForEach(list) { b in
                        HStack(spacing: 12) {
                            IconBadge(symbol: b.symbol, tone: b.tone, size: 36)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(b.title).font(.subheadline.weight(.semibold)).foregroundStyle(ink)
                                Text(b.date.formatted(.dateTime.weekday(.abbreviated).day().month().hour().minute()) + " · " + b.detail).font(.caption).foregroundStyle(muted)
                            }
                            Spacer()
                            Text(b.kcal > 0 ? "≈ \(b.kcal) kcal" : "–").font(.subheadline.monospacedDigit().weight(.semibold)).foregroundStyle(ink)
                        }
                    }
                } header: {
                    HStack {
                        Text(cal.isDate(week, equalTo: .now, toGranularity: .weekOfYear) ? "Esta semana" : "Semana de \(week.formatted(.dateTime.day().month()))")
                        Spacer()
                        Text("≈ \(list.reduce(0) { $0 + $1.kcal }) kcal")
                    }
                }
            }
            if items.isEmpty { Text("Nenhuma corrida ou treino ainda.").foregroundStyle(muted) }
        }
        .navigationTitle("Gasto com exercício")
    }
}
