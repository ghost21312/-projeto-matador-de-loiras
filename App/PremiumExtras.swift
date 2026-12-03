import SwiftUI
import UserNotifications

// MARK: - Estatísticas de corrida (estilo Strava)

struct RunStatsCard: View {
    @EnvironmentObject var store: Store
    var body: some View {
        let runs = store.db.runs ?? []
        let cal = Calendar.current
        let week = cal.dateInterval(of: .weekOfYear, for: .now)
        let t = week.map { RunStats.totals(runs, from: $0.start, to: $0.end) } ?? .init()
        let goal = store.db.weeklyRunKm ?? 15
        NavigationLink { RunStatsView() } label: {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Label("Suas corridas", systemImage: "chart.bar.xaxis").font(.headline).foregroundStyle(ink)
                    Spacer()
                    let streak = RunStats.weekStreak(runs.map(\.start), now: .now)
                    if streak > 0 { Label("\(streak) sem.", systemImage: "flame.fill").font(.caption.weight(.bold)).foregroundStyle(Sticker.orange).labelStyle(.titleAndIcon) }
                    Image(systemName: "chevron.right").foregroundStyle(muted)
                }
                HStack(alignment: .firstTextBaseline) {
                    Text(String(format: "%.1f", t.distance / 1000).replacingOccurrences(of: ".", with: ",")).font(.system(.title, design: .rounded).bold()).foregroundStyle(ink)
                    Text("de \(Int(goal)) km nesta semana").font(.subheadline).foregroundStyle(muted)
                }
                ProgressView(value: min(1, t.distance / 1000 / max(goal, 1))).tint(Sticker.orange)
            }.panel()
        }.buttonStyle(PressScale())
    }
}

struct RunStatsView: View {
    @EnvironmentObject var store: Store
    @State private var period = "Mês"
    @State private var goal = 15.0
    var runs: [RunRecord] { store.db.runs ?? [] }
    var body: some View {
        let cal = Calendar.current
        let start: Date = {
            switch period {
            case "Semana": return cal.dateInterval(of: .weekOfYear, for: .now)?.start ?? .now
            case "Mês": return cal.dateInterval(of: .month, for: .now)?.start ?? .now
            case "Ano": return cal.dateInterval(of: .year, for: .now)?.start ?? .now
            default: return .distantPast
            }
        }()
        let t = RunStats.totals(runs, from: start, to: .distantFuture)
        let efforts = RunStats.bestEfforts(runs)
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Picker("Período", selection: $period) { ForEach(["Semana", "Mês", "Ano", "Tudo"], id: \.self) { Text($0) } }.pickerStyle(.segmented)
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                    tile(String(format: "%.1f km", t.distance / 1000).replacingOccurrences(of: ".", with: ","), "Distância")
                    tile("\(t.count)", t.count == 1 ? "Corrida" : "Corridas")
                    tile(RunMath.clock(t.duration), "Tempo")
                    tile(RunMath.pace(t.distance > 50 ? t.duration / (t.distance / 1000) : nil) + " /km", "Ritmo médio")
                    tile("\(Int(t.elevation)) m", "Subida")
                    tile("🔥 \(RunStats.weekStreak(runs.map(\.start), now: .now))", "Semanas seguidas")
                }
                VStack(alignment: .leading, spacing: 10) {
                    Text("Meta semanal").font(.headline).foregroundStyle(ink)
                    Stepper("\(Int(goal)) km por semana", value: $goal, in: 2...150, step: 1)
                        .onChange(of: goal) { _, v in store.save { $0.weeklyRunKm = v } }
                }.panel()
                VStack(alignment: .leading, spacing: 10) {
                    Text("Melhores marcas").font(.headline).foregroundStyle(ink)
                    if efforts.isEmpty { Text("Corra pelo menos 400 m gravando pelo app para aparecer aqui.").font(.subheadline).foregroundStyle(muted) }
                    ForEach(efforts, id: \.label) { e in
                        HStack {
                            Label(e.label, systemImage: "medal.fill").foregroundStyle(ink)
                            Spacer()
                            VStack(alignment: .trailing, spacing: 2) {
                                Text(RunMath.clock(e.seconds)).font(.headline.monospacedDigit()).foregroundStyle(ink)
                                Text(RunMath.pace(e.seconds / (e.meters / 1000)) + "/km · " + e.date.formatted(.dateTime.day().month(.abbreviated))).font(.caption).foregroundStyle(muted)
                            }
                        }
                    }
                }.panel()
                TrainingLogCalendar(runs: runs, workouts: store.db.training?.workouts ?? [])
                WeeklyBars(runs: runs)
            }.padding()
        }
        .background(paper).navigationTitle("Estatísticas")
        .onAppear { goal = store.db.weeklyRunKm ?? 15 }
    }
    private func tile(_ v: String, _ t: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(v).font(.system(.title3, design: .rounded).bold()).foregroundStyle(ink)
            Text(t).font(.caption).foregroundStyle(muted)
        }.frame(maxWidth: .infinity, alignment: .leading).panel()
    }
}

/// Calendário do mês: bolinha laranja = corrida (tamanho pela distância), verde = academia.
struct TrainingLogCalendar: View {
    var runs: [RunRecord]
    var workouts: [Workout]
    @State private var month = Date()
    var body: some View {
        let cal = Calendar.current
        let interval = cal.dateInterval(of: .month, for: month)!
        let firstWeekday = cal.component(.weekday, from: interval.start)
        let days = cal.range(of: .day, in: .month, for: month)?.count ?? 30
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Button { month = cal.date(byAdding: .month, value: -1, to: month) ?? month } label: { Image(systemName: "chevron.left") }
                Spacer()
                Text(month.formatted(.dateTime.month(.wide).year())).font(.headline).foregroundStyle(ink)
                Spacer()
                Button { month = cal.date(byAdding: .month, value: 1, to: month) ?? month } label: { Image(systemName: "chevron.right") }
            }.foregroundStyle(accentInk)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 7), spacing: 6) {
                ForEach(["D", "S", "T", "Q", "Q", "S", "S"].indices, id: \.self) { i in Text(["D", "S", "T", "Q", "Q", "S", "S"][i]).font(.caption2.weight(.semibold)).foregroundStyle(muted) }
                ForEach(0..<(firstWeekday - 1), id: \.self) { _ in Color.clear.frame(height: 34) }
                ForEach(1...days, id: \.self) { d in
                    let date = cal.date(byAdding: .day, value: d - 1, to: interval.start)!
                    let km = runs.filter { cal.isDate($0.start, inSameDayAs: date) }.reduce(0) { $0 + $1.distance } / 1000
                    let gym = workouts.contains { cal.isDate($0.start, inSameDayAs: date) }
                    ZStack {
                        if km > 0 { Circle().fill(Sticker.orange.opacity(0.85)).frame(width: min(34, 14 + km * 3)) }
                        else if gym { Circle().fill(accent.opacity(0.7)).frame(width: 18) }
                        Text("\(d)").font(.caption2.weight(km > 0 || gym ? .bold : .regular)).foregroundStyle(km > 0 || gym ? .white : muted)
                        if km > 0 && gym { Circle().fill(accent).frame(width: 7).offset(x: 12, y: -12) }
                    }.frame(height: 34)
                }
            }
            HStack(spacing: 14) {
                Label("Corrida", systemImage: "circle.fill").foregroundStyle(Sticker.orange)
                Label("Academia", systemImage: "circle.fill").foregroundStyle(accent)
            }.font(.caption)
        }.panel()
    }
}

/// Km por semana nas últimas 8 semanas.
struct WeeklyBars: View {
    var runs: [RunRecord]
    var body: some View {
        let cal = Calendar.current
        let weeks: [(Date, Double)] = (0..<8).reversed().compactMap { back in
            guard let ref = cal.date(byAdding: .weekOfYear, value: -back, to: .now), let w = cal.dateInterval(of: .weekOfYear, for: ref) else { return nil }
            return (w.start, RunStats.totals(runs, from: w.start, to: w.end).distance / 1000)
        }
        let top = max(1, weeks.map { $0.1 }.max() ?? 1)
        VStack(alignment: .leading, spacing: 10) {
            Text("Km por semana").font(.headline).foregroundStyle(ink)
            HStack(alignment: .bottom, spacing: 8) {
                ForEach(weeks.indices, id: \.self) { i in
                    let w = weeks[i]
                    VStack(spacing: 4) {
                        Text(w.1 >= 0.1 ? String(format: "%.0f", w.1) : "").font(.caption2).foregroundStyle(muted)
                        RoundedRectangle(cornerRadius: 5).fill(Sticker.orange.opacity(i == weeks.count - 1 ? 1 : 0.55)).frame(height: max(4, 110 * w.1 / top))
                        Text(w.0.formatted(.dateTime.day().month(.defaultDigits))).font(.system(size: 9)).foregroundStyle(muted)
                    }.frame(maxWidth: .infinity)
                }
            }.frame(height: 150, alignment: .bottom)
        }.panel()
    }
}

// MARK: - Calculadoras da academia (estilo Hevy)

struct GymToolsCard: View {
    @State private var open = false
    var body: some View {
        Button { open = true } label: {
            HStack(spacing: 12) {
                IconBadge(symbol: "scalemass.fill", tone: .sand, size: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Aquecimento e anilhas").font(.headline).foregroundStyle(ink)
                    Text("Séries de aquecimento e quantas anilhas pôr em cada lado").font(.caption).foregroundStyle(muted)
                }
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(muted)
            }.panel()
        }.buttonStyle(PressScale())
        .sheet(isPresented: $open) { GymToolsSheet() }
    }
}

struct GymToolsSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var work = 60.0
    @State private var bar = 20.0
    var body: some View {
        NavigationStack {
            Form {
                Section("Carga de trabalho") {
                    Stepper("\(String(format: "%g", work)) kg", value: $work, in: 0...400, step: 2.5)
                    Picker("Barra", selection: $bar) { Text("20 kg (olímpica)").tag(20.0); Text("15 kg").tag(15.0); Text("10 kg (W/reta curta)").tag(10.0); Text("Sem barra").tag(0.0) }
                }
                Section("Aquecimento") {
                    let w = GymCalc.warmup(work: work, bar: max(bar, 1))
                    if w.isEmpty { Text("Carga leve: pode ir direto.").foregroundStyle(muted) }
                    ForEach(w.indices, id: \.self) { i in
                        HStack { Text("Série \(i + 1)"); Spacer(); Text("\(String(format: "%g", w[i].weight)) kg × \(w[i].reps)").monospacedDigit().bold() }
                    }
                    Text("Descanse 30–60 s entre elas. Depois, suas séries de trabalho.").font(.caption).foregroundStyle(muted)
                }
                Section("Anilhas em cada lado") {
                    let p = GymCalc.plates(total: work, bar: bar)
                    Text(p.perSide.isEmpty ? "Só a barra" : p.perSide.map { String(format: "%g", $0) }.joined(separator: " + ") + " kg").font(.title3.bold())
                    if p.leftover > 0 { Text("Faltam \(String(format: "%g", p.leftover)) kg para fechar com anilhas comuns.").font(.caption).foregroundStyle(.orange) }
                }
            }
            .navigationTitle("Calculadoras").navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Fechar") { dismiss() } }
        }
    }
}

// MARK: - Jejum intermitente (estilo MyFitnessPal)

struct FastingCard: View {
    @EnvironmentObject var store: Store
    @State private var goal = 16
    var current: FastingSession? { store.db.fasts?.last.flatMap { $0.end == nil ? $0 : nil } }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Jejum intermitente", systemImage: "timer").font(.headline).foregroundStyle(ink)
                Spacer()
                if let last = store.db.fasts?.last(where: { $0.end != nil }) {
                    Text("último: \(String(format: "%.1f", last.hours(at: .now)).replacingOccurrences(of: ".", with: ",")) h").font(.caption).foregroundStyle(muted)
                }
            }
            if let f = current {
                TimelineView(.periodic(from: .now, by: 30)) { ctx in
                    let h = f.hours(at: ctx.date)
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(alignment: .firstTextBaseline) {
                            Text(RunMath.clock(h * 3600)).font(.system(.title, design: .rounded).bold().monospacedDigit()).foregroundStyle(ink)
                            Text("de \(f.goalHours) h").foregroundStyle(muted)
                        }
                        ProgressView(value: min(1, h / Double(f.goalHours))).tint(f.reached(at: ctx.date) ? accent : .orange)
                        Text(f.reached(at: ctx.date) ? "Meta batida! Pode encerrar quando for comer." : "Termina às \(f.start.addingTimeInterval(Double(f.goalHours) * 3600).formatted(date: .omitted, time: .shortened)).")
                            .font(.caption).foregroundStyle(muted)
                    }
                }
                Button("Encerrar jejum") { store.save { db in if let i = db.fasts?.lastIndex(where: { $0.end == nil }) { db.fasts?[i].end = .now } } }
                    .buttonStyle(SoftButtonStyle())
            } else {
                HStack { ForEach([12, 14, 16, 18], id: \.self) { h in Chip(title: "\(h):\(24 - h)", selected: goal == h) { goal = h } } }
                Button("Começar jejum agora") {
                    store.save { $0.fasts = Array((($0.fasts ?? []) + [FastingSession(start: .now, goalHours: goal)]).suffix(200)) }
                    let at = Date.now.addingTimeInterval(Double(goal) * 3600)
                    let c = UNMutableNotificationContent(); c.title = "Jejum de \(goal) h concluído"; c.body = "Pode fazer sua próxima refeição."; c.sound = .default
                    UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "mdl.fast", content: c, trigger: UNTimeIntervalNotificationTrigger(timeInterval: at.timeIntervalSinceNow, repeats: false)))
                }.buttonStyle(SoftButtonStyle())
                Text("Jejum é opcional: o que manda no resultado são as calorias do dia. Se treina em jejum e sente fraqueza, prefira 12–14 h.").font(.caption2).foregroundStyle(muted)
            }
        }.panel()
    }
}

// MARK: - Exportar CSV

enum CSVExport {
    static func esc(_ s: String) -> String { s.contains(where: { [",", "\"", "\n", ";"].contains($0) }) ? "\"" + s.replacingOccurrences(of: "\"", with: "\"\"") + "\"" : s }
    static func num(_ d: Double) -> String { String(format: "%.2f", d) }
    static func files(_ db: Database) -> [URL] {
        let iso = ISO8601DateFormatter()
        var out: [URL] = []
        func write(_ name: String, _ header: String, _ rows: [String]) {
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("medellin-\(name).csv")
            try? ([header] + rows).joined(separator: "\n").write(to: url, atomically: true, encoding: .utf8)
            out.append(url)
        }
        write("refeicoes", "data,refeicao,alimento,gramas,kcal,proteina_g,carbo_g,gordura_g",
              db.meals.map { m in [iso.string(from: m.date), esc(m.group), esc(m.name), num(m.grams), num(m.kcal * m.grams / 100), num(m.protein * m.grams / 100), num(m.carbs * m.grams / 100), num(m.fat * m.grams / 100)].joined(separator: ",") })
        write("treinos", "data,rotina,exercicio,serie,carga_kg,reps,feita",
              (db.training?.workouts ?? []).flatMap { w in w.exercises.flatMap { e in e.sets.enumerated().map { i, s in
                  [iso.string(from: w.start), esc(w.routine), esc(e.name), "\(i + 1)", s.weight.map(num) ?? "", "\(s.reps)", s.done ? "sim" : "nao"].joined(separator: ",") } } })
        write("corridas", "inicio,distancia_km,tempo_s,ritmo_s_km,subida_m,kcal",
              (db.runs ?? []).map { r in [iso.string(from: r.start), num(r.distance / 1000), num(r.duration), r.paceSecondsPerKm.map(num) ?? "", num(r.elevationGain), r.kcal.map(String.init) ?? ""].joined(separator: ",") })
        return out
    }
}

struct CSVExportButton: View {
    @EnvironmentObject var store: Store
    @State private var files: [URL] = []
    @State private var sharing = false
    var body: some View {
        Button { files = CSVExport.files(store.db); sharing = !files.isEmpty } label: { Label("Exportar planilhas (CSV)", systemImage: "tablecells") }
            .sheet(isPresented: $sharing) { ShareSheet(items: files) }
    }
}
