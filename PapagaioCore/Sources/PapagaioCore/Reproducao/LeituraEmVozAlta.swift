import AVFoundation
import Observation

/// Usa apenas as vozes do sistema. O texto só é lido após uma ação explícita.
@MainActor @Observable
public final class LeituraEmVozAlta: NSObject, AVSpeechSynthesizerDelegate {
    public private(set) var lendo = false
    @ObservationIgnored private let sintetizador = AVSpeechSynthesizer()
    @ObservationIgnored private var ultima: ObjectIdentifier?

    public override init() {
        super.init()
        sintetizador.delegate = self
    }

    public func ler(_ trechos: [Trecho], idioma: String = AVSpeechSynthesisVoice.currentLanguageCode()) {
        parar()
        let voz = AVSpeechSynthesisVoice(language: idioma)
        for trecho in trechos {
            let texto = trecho.texto.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !texto.isEmpty else { continue }
            let fala = AVSpeechUtterance(string: texto)
            fala.voice = voz
            ultima = ObjectIdentifier(fala)
            lendo = true
            sintetizador.speak(fala)
        }
    }

    public func parar() {
        ultima = nil
        lendo = false
        sintetizador.stopSpeaking(at: .immediate)
    }

    nonisolated public func speechSynthesizer(
        _ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance
    ) {
        finalizar(ObjectIdentifier(utterance))
    }

    nonisolated public func speechSynthesizer(
        _ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance
    ) {
        finalizar(ObjectIdentifier(utterance))
    }

    nonisolated private func finalizar(_ id: ObjectIdentifier) {
        Task { @MainActor [weak self] in
            guard let self, ultima == id else { return }
            ultima = nil
            lendo = false
        }
    }
}
