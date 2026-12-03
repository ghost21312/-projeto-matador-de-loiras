import SwiftUI

/// O que o assistente enxerga do passado: dias, corridas, treinos, comida e check-ins.
enum AssistantHistory {
    static func history(_ db: Database, days n: Int = 14, now: Date = .now, calendar cal: Calendar = .current) -> String {
        let today = cal.startOfDay(for: now)
        let f = DateFormatter(); f.locale = Locale(identifier: "pt_BR"); f.dateFormat = "EEE dd/MM"
        let hm = DateFormatter(); hm.dateFormat = "HH:mm"
        func km(_ m: Double) -> String { String(format: "%.2f km", m / 1000).replacingOccurrences(of: ".", with: ",") }
        var lines: [String] = []
        for offset in 0..<n {
            guard let d = cal.date(byAdding: .day, value: -offset, to: today) else { continue }
            if let first = db.first, d < cal.startOfDay(for: first) { break }
            let day = db.day(d, calendar: cal)
            var parts: [String] = []
            if !day.scored.isEmpty {
                let score = DailyScore.score(day: day, date: d, slots: db.slots, calendar: cal)
                parts.append("\(score.points)/\(score.possible) pts")
                let done = day.scored.filter { day.count($0) >= day.target($0) }.map { h -> String in
                    let first = day.entries.filter { $0.habit == h.id }.map(\.time).min()
                    return h.name + (first.map { " às " + hm.string(from: $0) } ?? "")
                }
                let missing = day.scored.filter { day.count($0) < day.target($0) }.map { "\($0.name) \(day.count($0))/\(day.target($0))" }
                if !done.isEmpty { parts.append("feito: " + done.joined(separator: ", ")) }
                if !missing.isEmpty { parts.append((offset == 0 ? "ainda falta: " : "faltou: ") + missing.joined(separator: ", ")) }
            }
            for r in (db.runs ?? []).filter({ cal.isDate($0.start, inSameDayAs: d) }) {
                let b = RunMath.breakdown(r.points)
                let split = b.segments.isEmpty ? "" : "; correndo \(km(b.total(.run).distance)) a \(RunMath.pace(b.runPace))/km, caminhando \(km(b.total(.walk).distance)), \(b.breaks) pausas, \(Int((b.runShare * 100).rounded()))% do tempo correndo"
                parts.append("corrida às \(hm.string(from: r.start)): \(km(r.distance)) em \(RunMath.clock(r.duration)) (ritmo médio \(RunMath.pace(r.paceSecondsPerKm))/km" + (r.kcal.map { ", \($0) kcal" } ?? "") + split + ")")
            }
            for w in (db.training?.workouts ?? []).filter({ cal.isDate($0.start, inSameDayAs: d) }) {
                let minutes = w.end.map { Int($0.timeIntervalSince(w.start) / 60) }
                var t = "academia \(w.routine) às \(hm.string(from: w.start)): \(w.doneSets) séries"
                if let minutes { t += ", \(minutes) min" }
                if w.volume > 0 { t += ", volume \(Int(w.volume)) kg" }
                if w.cardioMinutes > 0 { t += ", cardio \(w.cardioMinutes) min" }
                parts.append(t)
            }
            let meals = db.meals.filter { cal.isDate($0.date, inSameDayAs: d) }
            if !meals.isEmpty {
                let kcal = Int(meals.reduce(0) { $0 + $1.kcal * $1.grams / 100 })
                let goal = ExerciseEnergy.goal(db, on: d)?.kcal
                parts.append("comeu \(kcal) kcal" + (goal.map { " (meta \($0))" } ?? ""))
            }
            for w in (db.watchWorkouts ?? []).filter({ cal.isDate($0.start, inSameDayAs: d) }) {
                var t: String = "relógio: " + w.kind + " às " + hm.string(from: w.start) + ", \(w.minutes) min"
                if let k = w.kcal { t += ", \(k) kcal" }
                if let hr = w.avgHeartRate { t += ", FC média \(hr)" }
                parts.append(t)
            }
            let keyFormat = DateFormatter(); keyFormat.locale = Locale(identifier: "en_US_POSIX"); keyFormat.dateFormat = "yyyy-MM-dd"
            let dayKey: String = keyFormat.string(from: d)
            if let n = db.sleepNights?.first(where: { $0.day == dayKey }) {
                var t: String = "sono (relógio): dormiu " + hm.string(from: n.bed) + ", acordou " + hm.string(from: n.wake)
                t += ", " + HealthCard.hours(n.asleep) + " dormindo"
                if let deep = n.deep { t += ", profundo \(deep) min" }
                if let rem = n.rem { t += ", REM \(rem) min" }
                parts.append(t)
            }
            let extras = (db.extras ?? []).filter { cal.isDate($0.date, inSameDayAs: d) }.map { "\($0.title) \($0.minutes) min" }
            if !extras.isEmpty { parts.append("extras: " + extras.joined(separator: ", ")) }
            guard !parts.isEmpty else { continue }
            lines.append("- \(f.string(from: d))\(offset == 0 ? " (hoje, até agora)" : offset == 1 ? " (ontem)" : ""): " + parts.joined(separator: "; "))
        }
        var text = "Histórico dos últimos dias (mais recente primeiro):\n" + (lines.isEmpty ? "sem registros ainda" : lines.joined(separator: "\n"))
        let checks = (db.checkins ?? []).suffix(6).reversed().map { c in
            "- \(f.string(from: c.date)): humor \(c.mood)/5" + (c.energy.map { ", energia \($0)/5" } ?? "") + (c.motivation.map { ", motivação \($0)/5" } ?? "")
                + " — \(c.summary)" + (c.struggle.map { " (difícil: \($0))" } ?? "")
        }
        if !checks.isEmpty { text += "\nCheck-ins anteriores:\n" + checks.joined(separator: "\n") }
        return text
    }

    /// Precisa de check-in? A cada 2 dias, se não houve um nas últimas 40 h.
    static func due(_ db: Database, at date: Date) -> Bool {
        guard let last = db.checkins?.last?.date else { return true }
        return date.timeIntervalSince(last) > 40 * 3600
    }

    /// "O assistente de IA está te chamando": dia sim, dia não, 1 h antes de dormir (entre 19h e 22h).
    static func reminders(_ db: Database, now: Date, calendar cal: Calendar) -> [NotificationPlanner.Pending] {
        guard db.first != nil, Gemini.available || UserDefaults.standard.bool(forKey: "mdl.checkin.always") else { return [] }
        let sleep = db.lifePlan?.sleep ?? 23 * 60
        let minute = max(19 * 60, min(22 * 60, sleep - 60))
        let name = db.profile.name.split(separator: " ").first.map(String.init) ?? ""
        var rows: [NotificationPlanner.Pending] = []
        let start = cal.startOfDay(for: now)
        let anchor = cal.startOfDay(for: db.checkins?.last?.date ?? db.first ?? now)
        for offset in 0..<10 {
            guard let day = cal.date(byAdding: .day, value: offset, to: start),
                  let at = cal.date(byAdding: .minute, value: minute, to: day), at > now, due(db, at: at) else { continue }
            let gap = cal.dateComponents([.day], from: anchor, to: day).day ?? 0
            guard gap % 2 == 0 || offset == 0 && gap >= 2 else { continue }
            let leo = LionName.current
            let titles = ["🦁 O \(leo) está te chamando", "🦁 \(leo), seu assistente, quer falar com você", "🦁 Chamada do \(leo)"]
            let bodies = ["O assistente de IA do Medellin quer saber como tá sua rotina. 1 minutinho?",
                          name.isEmpty ? "Bora um papo rápido sobre como você tá?" : "E aí, \(name)? Bora um papo rápido sobre como foi o dia?",
                          "Tá apertado, sobrando tempo ou tá voando? Me conta que eu ajusto.",
                          "Dei uma olhada nos seus números… vem ver o que eu achei."]
            let pick = abs(Database.key(day, cal).hashValue)
            rows.append(.init(id: NotificationPlanner.prefix + "checkin." + Database.key(day, cal), date: at, title: titles[pick % titles.count],
                              body: bodies[(pick / 3) % bodies.count], slot: nil, route: "checkin"))
            if rows.count >= 3 { break }
        }
        return rows
    }
}
