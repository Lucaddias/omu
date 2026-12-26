import Observation

/// Nível da voz, publicado ~20 vezes por segundo. Fica num objeto só dele
/// para que apenas o orbe seja redesenhado nesse ritmo, e não o app inteiro.
@MainActor
@Observable
final class MedidorDeVoz {
    private(set) var nivel: Float = 0

    func registrar(_ alvo: Float) {
        // Sobe rápido e desce devagar, como um medidor de verdade.
        let fator: Float = alvo >= nivel ? 0.62 : 0.24
        nivel += (alvo - nivel) * fator
    }

    func zerar() {
        nivel = 0
    }
}
