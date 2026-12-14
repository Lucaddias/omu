import Foundation

/// Uma palavra dentro de uma fala, com a âncora no trecho de origem. A fala atravessa trechos (a voz não respeita a janela de
/// 40 s da `Segmentacao`) — para o player continuar navegando, cada palavra guarda o trecho e o índice de onde veio.
public struct PalavraDeFala: Sendable, Equatable {
    public let palavra: Palavra
    public let trechoId: UUID
    public let indiceNoTrecho: Int

    public init(palavra: Palavra, trechoId: UUID, indiceNoTrecho: Int) {
        self.palavra = palavra
        self.trechoId = trechoId
        self.indiceNoTrecho = indiceNoTrecho
    }
}

/// Uma fala: o maior encadeamento contínuo de palavras do mesmo falante acústico, na ordem cronológica da conversa. Regra dos
/// dois rótulos: `speaker` (canal de origem) continua separado de `falanteAcustico` (voz). `speaker` só é preenchido quando a
/// fala inteira veio de um único canal — misturou microfone e sistema, fica `nil`.
public struct FalaDeFalante: Sendable, Identifiable, Equatable {
    public let id: UUID
    public let falanteAcustico: String?
    public let inicio: TimeInterval
    public let fim: TimeInterval
    public let palavras: [PalavraDeFala]
    /// Texto corrido: palavras unidas, ou o texto do trecho sem palavras (editado à mão ou gravado antes da diarização) — sem
    /// isto a fala desapareceria da interface.
    public let texto: String
    public let speaker: String?
    /// Trechos de origem, únicos e na ordem em que aparecem na fala.
    public let trechoIds: [UUID]
    public let confianca: Float?

    public init(
        id: UUID,
        falanteAcustico: String?,
        inicio: TimeInterval,
        fim: TimeInterval,
        palavras: [PalavraDeFala],
        texto: String,
        speaker: String?,
        trechoIds: [UUID],
        confianca: Float? = nil
    ) {
        self.id = id
        self.falanteAcustico = falanteAcustico
        self.inicio = inicio
        self.fim = fim
        self.palavras = palavras
        self.texto = texto
        self.speaker = speaker
        self.trechoIds = trechoIds
        self.confianca = confianca
    }
}

/// Agrupe palavras consecutivas da mesma voz por ordem de start, inclusive entre trechos. Voz desconhecida forma fala própria.
/// Retorne nil quando nenhuma palavra tiver atribuição, para a interface usar os trechos.
public enum FalasDaConversa {
    public static func agrupar(_ trechos: [Trecho]) -> [FalaDeFalante]? {
        let temDiarizacao = trechos.contains { trecho in
            trecho.palavras.contains { $0.falanteAcustico != nil }
        }
        guard temDiarizacao else { return nil }

        var falas: [FalaDeFalante] = []
        var atuais: [PalavraDeFala] = []
        var falanteAtual: String?
        var trechosDaFala: [UUID] = []

        func fechar() {
            guard let primeira = atuais.first, let ultima = atuais.last else { return }
            let confianca: Float? = {
                let vals = atuais.compactMap { p -> (Float, TimeInterval)? in
                    guard let c = p.palavra.confianca else { return nil }
                    return (c, max(0, p.palavra.end - p.palavra.start))
                }
                guard !vals.isEmpty else { return nil }
                let totalDur = vals.map(\.1).reduce(0, +)
                if totalDur > 0 {
                    return vals.reduce(Float(0)) { $0 + $1.0 * Float($1.1) } / Float(totalDur)
                }
                return vals.map(\.0).reduce(0, +) / Float(vals.count)
            }()
            falas.append(FalaDeFalante(
                id: primeira.palavra.id,
                falanteAcustico: falanteAtual,
                inicio: primeira.palavra.start,
                fim: ultima.palavra.end,
                palavras: atuais,
                texto: atuais.map { $0.palavra.texto }.joined(separator: " "),
                speaker: canalUniforme(dos: trechosDaFala, em: trechos),
                trechoIds: trechosDaFala,
                confianca: confianca
            ))
            atuais = []
            falanteAtual = nil
            trechosDaFala = []
        }

        for trecho in trechos {
            // Trecho sem palavras (legado ou editado à mão): vira fala própria.
            // Não pode sumir da conversa nem se fundir com uma voz.
            if trecho.palavras.isEmpty {
                fechar()
                falas.append(FalaDeFalante(
                    id: trecho.id,
                    falanteAcustico: nil,
                    inicio: trecho.start,
                    fim: trecho.end,
                    palavras: [],
                    texto: trecho.texto,
                    speaker: trecho.speaker,
                    trechoIds: [trecho.id],
                    confianca: trecho.confianca
                ))
                continue
            }

            for (indice, palavra) in trecho.palavras.enumerated() {
                if falanteAtual != palavra.falanteAcustico {
                    fechar()
                    falanteAtual = palavra.falanteAcustico
                }
                atuais.append(PalavraDeFala(
                    palavra: palavra,
                    trechoId: trecho.id,
                    indiceNoTrecho: indice
                ))
                if trechosDaFala.last != trecho.id {
                    trechosDaFala.append(trecho.id)
                }
            }
        }
        fechar()
        return falas
    }

    /// O canal de origem quando todos os trechos da fala vieram do mesmo
    /// canal; `nil` quando a fala mistura microfone e sistema.
    private static func canalUniforme(dos ids: [UUID], em trechos: [Trecho]) -> String? {
        let canais = ids.compactMap { id in
            trechos.first { $0.id == id }?.speaker
        }
        guard !canais.isEmpty, Set(canais).count == 1 else { return nil }
        return canais[0]
    }
}
