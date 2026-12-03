import SwiftUI

/// Gasto com exercício (corrida, academia e atividades extras). Fica FORA da meta da dieta: é gasto extra.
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
        let runs = (db.runs ?? []).map { r in
            ExerciseBurn(id: "r" + r.id.uuidString, date: r.start, title: "Corrida", detail: String(format: "%.2f km · %@", r.distance / 1000, RunMath.clock(r.duration)).replacingOccurrences(of: ".", with: ","), kcal: r.kcal ?? 0, kind: .run)
        }
        let gym = (db.training?.workouts ?? []).map { w in
            ExerciseBurn(id: "w" + w.id.uuidString, date: w.start, title: w.routine, detail: "\(Int(((w.end ?? w.start).timeIntervalSince(w.start)) / 60)) min · \(w.doneSets) séries" + (w.cardioMinutes > 0 ? " · \(w.cardioMinutes) min de cardio" : ""), kcal: w.kcal ?? 0, kind: .gym)
        }
        let extras = (db.extras ?? []).map { e in
            ExerciseBurn(id: "e" + e.id.uuidString, date: e.date, title: (e.emoji.map { $0 + " " } ?? "") + e.title, detail: "\(e.minutes) min" + (e.intensity.map { " · \($0)" } ?? ""), kcal: e.kcal ?? 0, kind: .extra)
        }
        let watch: [ExerciseBurn] = (db.watchWorkouts ?? []).map { (w: WatchWorkout) -> ExerciseBurn in
            var detail: String = "\(w.minutes) min"
            if let hr = w.avgHeartRate { detail += " · \(hr) bpm" }
            if let s = w.source { detail += " · " + s }
            let kind: ExerciseBurn.Kind = w.kind == "Musculação" ? .gym : .extra
            return ExerciseBurn(id: "h" + w.id, date: w.start, title: "⌚️ " + w.kind, detail: detail, kcal: w.kcal ?? 0, kind: kind)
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
        let since = db.first.map { cal.startOfDay(for: $0) } ?? start
        let days = max(1, min(7, cal.dateComponents([.day], from: max(start, since), to: end).day ?? 7))
        return Double(total(db, from: start, to: end)) / Double(days)
    }
    /// Peso para os macros: o do perfil; senão o do plano.
    static func weight(_ db: Database) -> Double? {
        Double(db.profile.weight.replacingOccurrences(of: ",", with: ".")).flatMap { (25...350).contains($0) ? $0 : nil } ?? db.nutritionPlan?.weight
    }
    /// Meta do dia: gasto sem exercício + média de exercício da semana + ajuste do objetivo (ou a meta fixa da pessoa).
    static func goal(_ db: Database, on day: Date) -> (kcal: Int, protein: Int, fat: Int, carbs: Int)? {
        let plan = db.nutritionPlan
        let kg = weight(db) ?? plan.map { Double($0.protein) / 2.0 } ?? 70
        if db.kcalManual == true, let k = db.kcalGoal, k > 0 {
            let m = Energy.macros(k, weightKg: kg, goal: plan?.goal ?? .maintain)
            return (Int(k), m.protein, m.fat, m.carbs)
        }
        guard let p = plan else { return db.kcalGoal.map { k in let m = Energy.macros(k, weightKg: kg, goal: .maintain); return (Int(k), m.protein, m.fat, m.carbs) } }
        return Energy.dailyGoal(p, weightKg: kg, avgExercise: dailyAverage(db, before: day))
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
                        Text("Corrida, academia e extras · fora da meta da dieta").font(.caption).foregroundStyle(muted)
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
            Section { Text("Essas calorias não entram na meta da dieta: a meta é o seu gasto sem exercício menos o déficit. O exercício é gasto extra (estimativas: ACSM para corrida, METs do Compendium 2024 para academia e extras).").font(.caption).foregroundStyle(muted) }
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
