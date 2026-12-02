import Foundation
import ActivityKit

/// Card ao vivo (tela de bloqueio e Ilha Dinâmica) do treino e da corrida.
struct LiveSessionAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        /// Início ajustado: `Date.now - tempo ativo`. Com isso o cronômetro do sistema conta sozinho.
        var clockStart: Date
        /// Tempo parado quando pausado (o cronômetro fica congelado).
        var pausedElapsed: Double?
        /// Fim do descanso, quando estiver descansando.
        var restEnd: Date?
        var restTotal: Double?
        /// Linha principal (ex.: "Supino inclinado · série 2 de 3" ou "3,42 km").
        var headline: String
        /// Linha secundária (ex.: "8 séries feitas" ou "5:41 /km").
        var detail: String
    }
    /// "treino" ou "corrida".
    var kind: String
    var title: String
}
