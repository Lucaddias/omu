import Accelerate
import Foundation

/// O desenho do áudio na barra do player.
public enum OndaDoAudio {
    /// Janela de 10 ms a 16 kHz. Guardar só a energia de cada uma cabe em 1,4 MB por hora de áudio.
    private static let janela = 160
    /// Abaixo disto (−46 dBFS) é chiado: uma gravação só de silêncio não pode ser esticada até parecer fala.
    private static let referenciaMinima: Float = 0.005

    /// Picos normalizados (0…1), lidos em blocos fora da main, sem carregar o áudio inteiro na memória.
    /// Cancelável.
    public static func picos(de url: URL, quantidade: Int = 120) async throws -> [Float] {
        guard quantidade > 0 else { return [] }
        var energias: [Float] = []
        try await DecodificadorDeAudio.processarEmBlocos(de: url, amostrasPorBloco: janela * 2_000) { bloco in
            try Task.checkCancellation()
            bloco.amostras.withUnsafeBufferPointer { amostras in
                guard let base = amostras.baseAddress else { return }
                for inicio in stride(from: 0, to: amostras.count, by: janela) {
                    var energia: Float = 0
                    vDSP_measqv(base + inicio, 1, &energia, vDSP_Length(min(janela, amostras.count - inicio)))
                    energias.append(energia.isFinite ? energia : 0)
                }
            }
        }
        return normalizar(agrupar(energias, em: quantidade))
    }

    /// Volume médio de cada fatia. O pico bruto não serve: em fatias de meio minuto ele é sempre o mesmo, e a
    /// onda viraria um bloco.
    static func agrupar(_ energias: [Float], em quantidade: Int) -> [Float] {
        guard !energias.isEmpty else { return [Float](repeating: 0, count: quantidade) }
        return (0..<quantidade).map { fatia in
            let inicio = min(fatia * energias.count / quantidade, energias.count - 1)
            let fim = max(inicio + 1, (fatia + 1) * energias.count / quantidade)
            return (energias[inicio..<fim].reduce(0, +) / Float(fim - inicio)).squareRoot()
        }
    }

    /// A referência é o volume que só 5% das fatias passam, e não o maior: um estalo não achata a fala.
    static func normalizar(_ volumes: [Float]) -> [Float] {
        let ordenados = volumes.sorted()
        guard let maior = ordenados.last, maior > 0 else { return volumes }
        let alto = max(ordenados[(ordenados.count - 1) * 95 / 100], referenciaMinima)
        // Desconta o ruído de fundo, com teto: numa fala sem pausas, a fatia mais baixa ainda é fala.
        let fundo = min(ordenados[(ordenados.count - 1) / 10], alto * 0.2)
        return volumes.map { volume in
            // A raiz abre as falas baixas, como o ouvido faz.
            max(0, min(1, (volume - fundo) / (alto - fundo))).squareRoot()
        }
    }
}
