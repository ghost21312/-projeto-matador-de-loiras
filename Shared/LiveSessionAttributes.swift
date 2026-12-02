import Foundation
import ActivityKit
import AppIntents

// MARK: - Live Activities (tela de bloqueio e Dynamic Island) de corrida e academia.
// O estado é pequeno (limite do ActivityKit ≈ 4 KB): o percurso vai reduzido em coordenadas normalizadas.

struct RunActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        /// Início ajustado (agora − tempo ativo): o cronômetro do sistema conta sozinho.
        var clockStart: Date
        /// Tempo congelado quando pausado.
        var pausedElapsed: Double?
        var distance: Double
        /// Ritmo médio (s/km).
        var pace: Double?
        var kcal: Int?
        /// Percurso reduzido: pares x,y de 0 a 1000 (y para baixo), já enquadrados.
        var route: [Int]
        /// Proporção largura/altura do percurso (para manter o formato).
        var routeAspect: Double
        /// Imagem do mapa no contêiner compartilhado (quando o App Group existe).
        var mapFile: String?
        var mapThumbnail: Data? = nil
        var showRoute: Bool
        var showKcal: Bool
    }
    var startedAt: Date
}

struct WorkoutActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var clockStart: Date
        var exercise: String
        var muscle: String
        var exerciseID: String
        var imageFile: String?
        /// Série atual (base 0) e total do exercício.
        var setIndex: Int
        var setCount: Int
        var exerciseNumber: Int
        var exerciseCount: Int
        var restEnd: Date?
        var restTotal: Double
        /// Descanso pausado: segundos restantes.
        var restPaused: Double?
        var finished: Bool
        var doneSets: Int
    }
    var routine: String
}

/// Ponte entre os botões da Live Activity e o app (as ações rodam no processo do app).
enum LiveBridge {
    nonisolated(unsafe) static var handler: ((String) async -> Void)?
}

/// Botão da tela de bloqueio/Dynamic Island: executa a ação sem abrir o app.
struct LiveActionIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Ação da atividade ao vivo"
    static var openAppWhenRun: Bool = false
    @Parameter(title: "Ação") var action: String
    init() { action = "" }
    init(_ action: String) { self.action = action }
    func perform() async throws -> some IntentResult {
        await LiveBridge.handler?(action)
        return .result()
    }
}

enum LiveFiles {
    static var group: String { Bundle.main.object(forInfoDictionaryKey: "MDLAppGroup") as? String ?? "group.br.personal.mdl" }
    /// Pasta compartilhada app ↔ extensão (nil se a assinatura não trouxe o App Group).
    static var folder: URL? {
        guard let url = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) else { return nil }
        let dir = url.appending(path: "live", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return FileManager.default.isWritableFile(atPath: dir.path) ? dir : nil
    }
}
