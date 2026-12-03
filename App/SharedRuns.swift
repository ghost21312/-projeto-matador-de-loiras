import SwiftUI

/// Corrida que um amigo registrou por mim (correu junto, mas eu estava sem o celular).
struct SharedRun: Codable {
    var id: String
    var from_user: String
    var started_at: String
    var ended_at: String
    var duration: Double
    var distance: Double
    var points: [[Double]]
}

extension SocialStore {
    /// Traz para o meu histórico as corridas que amigos enviaram e marca como recebidas.
    func importSharedRuns(into store: Store) async {
        // Também revisa as dos últimos 7 dias: uma versão mais completa da mesma corrida substitui a curta.
        let since = ISO8601DateFormatter().string(from: Date.now.addingTimeInterval(-7 * 86400))
        guard let me = service.userID,
              let rows = try? await service.rest("shared_runs?select=id,from_user,started_at,ended_at,duration,distance,points&to_user=eq.\(me)&or=(imported_at.is.null,started_at.gte.\(since))&order=distance.desc", [SharedRun].self),
              !rows.isEmpty else { return }
        let weight = ExerciseEnergy.weight(store.db)
        for r in rows {
            guard let start = ISO8601DateFormatter.flexible(r.started_at) else { continue }
            let end = start.addingTimeInterval(r.duration)
            // Mesma corrida (começou até 10 min de diferença): fica a mais completa.
            let same = (store.db.runs ?? []).filter { abs($0.start.timeIntervalSince(start)) < 600 }
            let longest = same.map(\.distance).max() ?? 0
            let replace = !same.isEmpty && r.distance > longest + 100
            if same.isEmpty || replace {
                if replace { let ids = Set(same.map(\.id)); store.save { $0.runs?.removeAll { ids.contains($0.id) } } }
                let n = max(1, r.points.count - 1)
                let points = r.points.enumerated().compactMap { i, p -> RunPoint? in
                    guard p.count >= 2 else { return nil }
                    return RunPoint(lat: p[0], lon: p[1], alt: p.count > 2 ? p[2] : 0, t: r.duration * Double(i) / Double(n))
                }
                var run = RunMath.build(start: start, end: end, duration: r.duration, points: points, weightKg: weight)
                if r.distance > 0 {
                    run.distance = r.distance
                    run.kcal = RunMath.calories(distance: r.distance, duration: r.duration, elevationGain: run.elevationGain, weightKg: weight)
                }
                store.saveRun(run)
                let who = profile(r.from_user)?.name.split(separator: " ").first.map(String.init) ?? "Um amigo"
                Inbox.shared.add(id: "sharedrun." + r.id, title: "\(who) registrou sua corrida",
                                 body: String(format: "%.2f km", r.distance / 1000).replacingOccurrences(of: ".", with: ",") + " · já está no seu histórico.", route: "run")
            }
            _ = try? await service.raw("rest/v1/shared_runs?id=eq.\(r.id)", method: "PATCH", json: ["imported_at": ISO8601DateFormatter().string(from: .now)], headers: ["Prefer": "return=minimal"])
        }
        GroupService.shared.scheduleSync(store.db)
    }

    /// Envia a minha corrida para um amigo que correu junto e estava sem celular.
    func sendRun(_ run: RunRecord, to friend: String) async throws {
        guard let me = service.userID else { throw URLError(.userAuthenticationRequired) }
        let step = max(1, run.points.count / 400)
        let slim = stride(from: 0, to: run.points.count, by: step).map { [run.points[$0].lat, run.points[$0].lon, run.points[$0].alt] }
        let f = ISO8601DateFormatter()
        let body: [String: Any] = ["from_user": me, "to_user": friend, "started_at": f.string(from: run.start), "ended_at": f.string(from: run.end),
                                   "duration": run.duration, "distance": run.distance, "points": slim]
        _ = try await service.raw("rest/v1/shared_runs", method: "POST", json: body, headers: ["Prefer": "return=minimal"])
    }
}

/// "Correu junto?" no resumo da corrida: manda a mesma corrida para um amigo.
struct SendRunToFriend: View {
    @ObservedObject var social = SocialStore.shared
    var run: RunRecord
    @State private var sent: Set<String> = []
    @State private var error: String?
    var body: some View {
        if !social.friends.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Menu {
                    ForEach(social.friends) { f in
                        Button(f.name) {
                            Task {
                                do { try await social.sendRun(run, to: f.id); sent.insert(f.name); error = nil }
                                catch { self.error = "Não deu para enviar. Tente de novo." }
                            }
                        }
                    }
                } label: {
                    Label("Correu junto? Contar para um amigo", systemImage: "figure.run.circle").frame(maxWidth: .infinity)
                }.buttonStyle(SoftButtonStyle(prominent: false))
                if !sent.isEmpty { Text("Enviada para " + sent.sorted().joined(separator: ", ") + ". Entra no app dele quando abrir.").font(.caption).foregroundStyle(accentInk) }
                if let error { Text(error).font(.caption).foregroundStyle(.red) }
            }
        }
    }
}
