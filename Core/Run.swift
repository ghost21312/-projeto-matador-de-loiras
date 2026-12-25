import Foundation

// MARK: - Corrida (GPS): percurso, distância, ritmo, parciais, subida e calorias

struct RunPoint: Codable, Equatable {
    var lat: Double
    var lon: Double
    var alt: Double
    /// Segundos de corrida ativa (sem pausas) quando o ponto foi registrado.
    var t: Double
}

struct RunRecord: Codable, Identifiable, Equatable {
    var id = UUID()
    var start: Date
    var end: Date
    /// Tempo em movimento, sem as pausas (s).
    var duration: Double
    var distance: Double
    var points: [RunPoint]
    var splits: [Double]
    var elevationGain: Double
    var kcal: Int?
    /// Músicas tocadas durante a corrida (Spotify).
    var tracks: [MusicTrack]? = nil
    var paceSecondsPerKm: Double? { distance >= 50 ? duration / (distance / 1000) : nil }
}

enum RunMath {
    /// Distância entre dois pontos (haversine, raio médio da Terra 6.371.008,8 m).
    static func meters(_ a: RunPoint, _ b: RunPoint) -> Double {
        let r = 6_371_008.8, rad = Double.pi / 180
        let dLat = (b.lat - a.lat) * rad, dLon = (b.lon - a.lon) * rad
        let h = sin(dLat / 2) * sin(dLat / 2) + cos(a.lat * rad) * cos(b.lat * rad) * sin(dLon / 2) * sin(dLon / 2)
        return 2 * r * asin(min(1, sqrt(h)))
    }
    static func distance(_ points: [RunPoint]) -> Double {
        zip(points, points.dropFirst()).reduce(0) { $0 + meters($1.0, $1.1) }
    }
    /// Tempo de cada km completo (s), interpolando o instante exato em que cada km foi atingido.
    static func splits(_ points: [RunPoint]) -> [Double] {
        var result: [Double] = []
        var total = 0.0, lastMark = 0.0, nextKm = 1000.0
        for (a, b) in zip(points, points.dropFirst()) {
            let d = meters(a, b)
            guard d > 0 else { continue }
            while total + d >= nextKm {
                let fraction = (nextKm - total) / d
                let at = a.t + (b.t - a.t) * fraction
                result.append(at - lastMark)
                lastMark = at
                nextKm += 1000
            }
            total += d
        }
        return result
    }
    /// Subida acumulada, ignorando oscilações menores que `threshold` metros (ruído do GPS).
    static func elevationGain(_ points: [RunPoint], threshold: Double = 3) -> Double {
        guard var base = points.first?.alt else { return 0 }
        var gain = 0.0
        for p in points.dropFirst() {
            if p.alt - base >= threshold { gain += p.alt - base; base = p.alt }
            else if base - p.alt >= threshold { base = p.alt }
        }
        return gain
    }
    /// Gasto pela equação de corrida do ACSM: VO₂ = 3,5 + 0,2·v + 0,9·v·inclinação (mL/kg/min, v em m/min);
    /// ≈ 5 kcal por litro de O₂. Gasto LÍQUIDO: sem os 3,5 de repouso, que a TMB × 1,2 da meta já conta.
    static func calories(distance: Double, duration: Double, elevationGain: Double, weightKg: Double?) -> Int? {
        guard let kg = weightKg, (25...350).contains(kg), duration > 0, distance > 0 else { return nil }
        let minutes = duration / 60
        let speed = distance / minutes
        let grade = min(0.15, max(0, elevationGain / distance))
        let vo2 = 0.2 * speed + 0.9 * speed * grade
        return Int((vo2 * kg / 1000 * 5 * minutes).rounded())
    }
    static func pace(_ secondsPerKm: Double?) -> String {
        guard let s = secondsPerKm, s.isFinite, s > 0, s < 3600 else { return "–:––" }
        let v = Int(s.rounded())
        return String(format: "%d:%02d", v / 60, v % 60)
    }
    static func clock(_ seconds: Double) -> String {
        let v = Int(max(0, seconds))
        return v >= 3600 ? String(format: "%d:%02d:%02d", v / 3600, v % 3600 / 60, v % 60) : String(format: "%d:%02d", v / 60, v % 60)
    }
    static func build(start: Date, end: Date, duration: Double, points: [RunPoint], weightKg: Double?) -> RunRecord {
        let d = distance(points), gain = elevationGain(points)
        return RunRecord(start: start, end: end, duration: duration, distance: d, points: points, splits: splits(points),
                         elevationGain: gain, kcal: calories(distance: d, duration: duration, elevationGain: gain, weightKg: weightKg))
    }
}

/// Música tocada durante uma corrida ou treino.
struct MusicTrack: Codable, Equatable, Hashable {
    var title: String
    var artist: String
    var artistID: String?
    var image: String?
    var url: String?
    var playedAt: Date
    var genres: [String]?
}
enum MusicStats {
    /// Mais tocada (repetições), artista mais ouvido e estilo mais ouvido.
    static func top(_ tracks: [MusicTrack]) -> (track: MusicTrack?, artist: String?, genre: String?) {
        func most<T: Hashable>(_ items: [T]) -> T? { Dictionary(items.map { ($0, 1) }, uniquingKeysWith: +).max { $0.value < $1.value }?.key }
        let key = most(tracks.map { "\($0.title)|\($0.artist)" })
        return (tracks.first { "\($0.title)|\($0.artist)" == key }, most(tracks.map(\.artist)), most(tracks.flatMap { $0.genres ?? [] }))
    }
}

/// Trecho da corrida: correndo, caminhando ou parado.
struct RunSegment: Equatable {
    enum Kind: String { case run, walk, stop }
    var kind: Kind
    var start: Double
    var end: Double
    var distance: Double
    var duration: Double { end - start }
    var pace: Double? { distance >= 30 ? duration / (distance / 1000) : nil }
}

/// Resumo do que foi corrida de verdade e do que foi caminhada.
struct RunBreakdown: Equatable {
    var segments: [RunSegment]
    func total(_ k: RunSegment.Kind) -> (distance: Double, duration: Double) {
        segments.filter { $0.kind == k }.reduce((0, 0)) { ($0.0 + $1.distance, $0.1 + $1.duration) }
    }
    var runPace: Double? { let r = total(.run); return r.distance >= 50 ? r.duration / (r.distance / 1000) : nil }
    /// Quantas vezes parou de correr (para caminhar ou parar) depois de começar a correr.
    var breaks: Int {
        guard let first = segments.firstIndex(where: { $0.kind == .run }) else { return 0 }
        return segments[first...].indices.filter { i in i > first && segments[i].kind != .run && segments[(i + 1)...].contains { $0.kind == .run } }.count
    }
    /// % do tempo correndo.
    var runShare: Double {
        let all = segments.reduce(0) { $0 + $1.duration }
        return all > 0 ? total(.run).duration / all : 0
    }
}

extension RunMath {
    /// Correndo ≥ 2,1 m/s (≈ 7:56/km) para entrar e < 1,85 m/s para sair; parado < 0,5 m/s.
    /// Velocidade média em janela de 15 s (suaviza o GPS); trechos com menos de 20 s viram parte do vizinho.
    static func breakdown(_ points: [RunPoint], window: Double = 15, minSegment: Double = 20,
                          runEnter: Double = 2.1, runExit: Double = 1.85, stopBelow: Double = 0.5) -> RunBreakdown {
        let pts = points.sorted { $0.t < $1.t }
        guard pts.count >= 3, let last = pts.last, let firstPt = pts.first, last.t - firstPt.t >= 20 else { return RunBreakdown(segments: []) }
        var cum = [0.0]
        for (a, b) in zip(pts, pts.dropFirst()) { cum.append(cum[cum.count - 1] + meters(a, b)) }
        var kinds: [RunSegment.Kind] = Array(repeating: .walk, count: pts.count)
        var j = 0
        var running = false
        for i in 1..<pts.count {
            while j < i - 1 && pts[i].t - pts[j + 1].t >= window { j += 1 }
            let dt = pts[i].t - pts[j].t
            let speed = dt > 0 ? (cum[i] - cum[j]) / dt : 0
            if speed < stopBelow { running = false; kinds[i] = .stop; continue }
            running = running ? speed >= runExit : speed >= runEnter
            kinds[i] = running ? .run : .walk
        }
        kinds[0] = kinds[1]
        // Trechos brutos.
        var segs: [RunSegment] = []
        var s = 0
        for i in 1...pts.count {
            if i == pts.count || kinds[i] != kinds[s] {
                let e = min(i, pts.count - 1)
                segs.append(RunSegment(kind: kinds[s], start: pts[s].t, end: pts[e].t, distance: cum[e] - cum[s]))
                s = i
            }
        }
        // Junta trechos curtos ao vizinho anterior (ou ao seguinte, se for o primeiro).
        var merged: [RunSegment] = []
        for seg in segs {
            if let prev = merged.last, seg.duration < minSegment || prev.kind == seg.kind {
                merged[merged.count - 1].end = seg.end
                merged[merged.count - 1].distance += seg.distance
            } else if merged.isEmpty || seg.duration >= minSegment {
                merged.append(seg)
            }
        }
        if merged.count > 1, merged[0].duration < minSegment {
            let first = merged.removeFirst()
            merged[0].start = first.start; merged[0].distance += first.distance
        }
        // Depois de juntar, vizinhos iguais viram um só.
        var final: [RunSegment] = []
        for seg in merged {
            if let p = final.last, p.kind == seg.kind { final[final.count - 1].end = seg.end; final[final.count - 1].distance += seg.distance }
            else { final.append(seg) }
        }
        return RunBreakdown(segments: final)
    }
}
