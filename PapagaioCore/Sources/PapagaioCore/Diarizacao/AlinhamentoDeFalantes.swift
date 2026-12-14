import Foundation

/// Atribui pelo overlap e preserva dúvidas para o resolvedor contextual. Cobertura abaixo de 50% ou segundo overlap ≥80% deixa dúvida, salvo empate da mesma voz.
/// Sem duração, usa o instante. Nas lacunas, aplica a ponte por voz e, entre vozes distintas, mantém dúvida se a segunda distância for ≤125% da primeira.
public enum AlinhamentoDeFalantes {
    /// Maior buraco entre segmentos que a palavra atravessa por proximidade, quando todos os segmentos por perto são do **mesmo falante**. Abaixo disso a fala
    /// é continuação; acima é pausa real. Medido nos áudios reais: a mediana dos buracos que o Whisper transcreve está em ~1,3s, e 91% deles ficam em ≤ 2s.
    static let ponteMaxima: TimeInterval = 2.0

    /// Use uma ponte curta nas fronteiras porque a diarização pode começar a resposta com atraso. Dúvidas seguem à resolução contextual.
    static let ponteCrossFalante: TimeInterval = 0.5

    /// Segundos de sobreposição entre a palavra e o segmento. Não negativo.
    static func overlap(_ palavra: Palavra, _ segmento: SegmentoDeFalante) -> TimeInterval {
        max(0, min(palavra.end, segmento.fim) - max(palavra.start, segmento.inicio))
    }

    /// Segundos entre a palavra e o segmento: 0 quando tocam, positivo quando há buraco entre eles, desprezado o restante.
    static func distancia(_ palavra: Palavra, _ segmento: SegmentoDeFalante) -> TimeInterval {
        max(0, segmento.inicio - palavra.end, palavra.start - segmento.fim)
    }

    /// Atribui `falanteAcustico` a cada palavra, sem ordem de segmentos. Linha do tempo em segundos desde o início do áudio —
    /// mesma base das palavras e dos segmentos.
    public static func atribuir(
        palavras: [Palavra],
        a segmentos: [SegmentoDeFalante]
    ) -> [Palavra] {
        guard !segmentos.isEmpty else { return palavras }

        return palavras.map { atribuir(palavra: $0, a: segmentos) }
    }

    private static func atribuir(
        palavra: Palavra,
        a segmentos: [SegmentoDeFalante]
    ) -> Palavra {
        var melhorOverlap: (segmento: SegmentoDeFalante, valor: TimeInterval)?
        var segundoOverlap: (segmento: SegmentoDeFalante, valor: TimeInterval)?

        let ponto = palavra.start
        var contidoUnico: SegmentoDeFalante?
        var contagemContidos = 0

        var menorDistancia: (segmento: SegmentoDeFalante, valor: TimeInterval)?
        var segundaDistancia: (segmento: SegmentoDeFalante, valor: TimeInterval)?

        for segmento in segmentos {
            let ov = overlap(palavra, segmento)
            if ov > 0 {
                if let atual = melhorOverlap {
                    if ov > atual.valor {
                        segundoOverlap = atual
                        melhorOverlap = (segmento, ov)
                    } else if segundoOverlap == nil || ov > segundoOverlap!.valor {
                        segundoOverlap = (segmento, ov)
                    }
                } else {
                    melhorOverlap = (segmento, ov)
                }
            }

            if melhorOverlap == nil {
                if segmento.inicio <= ponto && ponto <= segmento.fim {
                    contagemContidos += 1
                    if contagemContidos == 1 {
                        contidoUnico = segmento
                    }
                }
                if contagemContidos == 0 {
                    let dist = distancia(palavra, segmento)
                    if let atual = menorDistancia {
                        if dist < atual.valor {
                            segundaDistancia = atual
                            menorDistancia = (segmento, dist)
                        } else if segundaDistancia == nil || dist < segundaDistancia!.valor {
                            segundaDistancia = (segmento, dist)
                        }
                    } else {
                        menorDistancia = (segmento, dist)
                    }
                }
            }
        }

        if let primeiro = melhorOverlap {
            // Empate técnico: o segundo colocado cobre quase tanto quanto o primeiro — a fronteira entre os segmentos cortou a palavra.
            // Dois segmentos do MESMO falante não são ambiguidade: o turno foi só dividido na fronteira, e a costura é segura.
            if let segundo = segundoOverlap,
               segundo.valor >= primeiro.valor * 0.8,
               segundo.segmento.falanteId != primeiro.segmento.falanteId {
                return palavra
            }
            // Overlap germinal: o vencedor cobre menos da metade da palavra — a franja é imprecisão de fronteira, não
            // evidência. Fica sem falante para a resolução contextual decidir.
            let duracao = palavra.end - palavra.start
            if duracao > 0, primeiro.valor < duracao / 2 {
                return palavra
            }
            return comFalante(palavra, primeiro.segmento.falanteId)
        }

        // Nenhum segmento toca o intervalo da palavra. O instante da palavra
        // (um ponto, não o intervalo) resolve as de duração zero do Whisper.
        if contagemContidos == 1, let unico = contidoUnico {
            return comFalante(palavra, unico.falanteId)
        }
        if contagemContidos > 1 {
            // O instante cai na fronteira entre segmentos: vago, sem falante.
            return palavra
        }

        // A mesma voz aceita ponteMaxima. Entre vozes distintas use ponteCrossFalante e mantenha dúvida se a segunda distância for até 125% da primeira.
        guard let maisProximo = menorDistancia,
              maisProximo.valor <= ponteMaxima else {
            return palavra
        }
        if let segundo = segundaDistancia,
           segundo.segmento.falanteId != maisProximo.segmento.falanteId {
            guard maisProximo.valor <= ponteCrossFalante else {
                return palavra
            }
            if segundo.valor <= maisProximo.valor * 1.25 {
                return palavra
            }
        }
        return comFalante(palavra, maisProximo.segmento.falanteId)
    }

    private static func comFalante(_ palavra: Palavra, _ falante: String) -> Palavra {
        Palavra(
            id: palavra.id,
            start: palavra.start,
            end: palavra.end,
            texto: palavra.texto,
            confianca: palavra.confianca,
            noSpeechProb: palavra.noSpeechProb,
            falanteAcustico: falante
        )
    }
}
