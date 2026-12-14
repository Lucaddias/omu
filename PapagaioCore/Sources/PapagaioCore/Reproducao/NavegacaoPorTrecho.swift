import Foundation

/// Onde a reprodução está, em termos de trecho. `Trecho.start` liga o salto do player ao destaque na
/// lista.
public enum NavegacaoPorTrecho {
    /// Mantém o último trecho destacado nas pausas e retorna nil antes do primeiro. Exige trechos ordenados
    /// por start para a busca binária.
    public static func indiceAtivo(em tempo: TimeInterval, trechos: [Trecho]) -> Int? {
        guard let primeiro = trechos.first, tempo >= primeiro.start else { return nil }

        var baixo = 0
        var alto = trechos.count - 1
        var achado = 0
        while baixo <= alto {
            let meio = (baixo + alto) / 2
            if trechos[meio].start <= tempo {
                achado = meio
                baixo = meio + 1
            } else {
                alto = meio - 1
            }
        }
        return achado
    }

    /// Conveniência sobre `indiceAtivo`.
    public static func trechoAtivo(em tempo: TimeInterval, trechos: [Trecho]) -> Trecho? {
        indiceAtivo(em: tempo, trechos: trechos).map { trechos[$0] }
    }
}
