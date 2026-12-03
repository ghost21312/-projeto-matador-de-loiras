import AVFoundation

/// Voz do treinador na corrida guiada: abaixa a música, fala e devolve o volume.
/// Funciona com a tela bloqueada (a corrida já mantém o app ativo pelo GPS; o modo "audio" deixa falar).
@MainActor final class CoachVoice: NSObject, AVSpeechSynthesizerDelegate {
    static let shared = CoachVoice()
    private let synth = AVSpeechSynthesizer()
    static var enabled: Bool {
        get { UserDefaults.standard.object(forKey: "mdl.coach.voice") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "mdl.coach.voice") }
    }
    override init() { super.init(); synth.delegate = self }

    func say(_ text: String) {
        guard Self.enabled, !text.isEmpty else { return }
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .voicePrompt, options: [.duckOthers, .interruptSpokenAudioAndMixWithOthers])
        try? session.setActive(true)
        let u = AVSpeechUtterance(string: text)
        u.voice = AVSpeechSynthesisVoice(language: "pt-BR")
        u.rate = AVSpeechUtteranceDefaultSpeechRate * 1.02
        synth.speak(u)
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in
            guard !self.synth.isSpeaking else { return }
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
    }
}
